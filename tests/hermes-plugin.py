#!/usr/bin/env python3
"""Tests the Hermes plugin's hooks with a fake plugin context, and that its reminder
and nudge say the same as scripts/serro-hook.
Run from the repo root: python3 tests/hermes-plugin.py"""

import importlib.util
import json
import os
import shutil
import subprocess
import sys
import tempfile
import types
from pathlib import Path

# Hermes' plugin storage, pointed at a temporary directory.
data = Path(tempfile.mkdtemp())
storage = types.ModuleType("plugins.plugin_storage")
storage.plugin_data_dir = lambda name: data
sys.modules["plugins"] = types.ModuleType("plugins")
sys.modules["plugins.plugin_storage"] = storage

# No __pycache__ in the plugin: the Hermes catalog refuses committed bytecode.
sys.dont_write_bytecode = True
spec = importlib.util.spec_from_file_location("serro_hermes", "clients/hermes/__init__.py")
plugin = importlib.util.module_from_spec(spec)
spec.loader.exec_module(plugin)

P = "3f6c2a1e-8d4b-4c7a-9e2f-1b5d7a9c0e42"
A = "9a1b2c3d-4e5f-4a6b-8c7d-0e1f2a3b4c5d"
JOIN = "mcp__serro__program_join"
ARGS = {"program_id": P, "role": "t", "working_on": "fix agent_id handling"}
fails = 0


class Ctx:
    def __init__(self):
        self.skills = {}
        self.hooks = {}

    def register_skill(self, name, path, description="", frontmatter=None):
        assert path.is_file(), path
        self.skills[name] = (description, frontmatter)

    def register_hook(self, event, callback, **kwargs):
        self.hooks[event] = callback


def fresh():
    for f in data.iterdir():
        f.unlink()
    ctx = Ctx()
    plugin.register(ctx)
    return ctx


def check(name, got, want):
    global fails
    if got == want:
        print(f"ok    {name}")
    else:
        print(f"FAIL  {name}: got {got!r}, want {want!r}")
        fails += 1


def joined(name, want, result, tool=JOIN, args=ARGS, **kwargs):
    ctx = fresh()
    kwargs.setdefault("session_id", "s1")
    ctx.hooks["post_tool_call"](tool_name=tool, args=args, result=result, **kwargs)
    check(name, "recorded" if (data / "joined-s1").is_file() else "skipped", want)


skills = fresh().skills
check("skills", sorted(skills), ["agent-exchange", "handoff", "program", "sync"])
description, meta = skills["program"]
check("skill description", description.startswith("Pick the Serro program"), True)
check("skill frontmatter", (meta["name"], meta["description"]), ("program", description))

text = json.dumps({"agent_id": A, "protocol": "..."})
joined("success as text", "recorded", text)
joined("success as JSON inside JSON", "recorded", json.dumps({"result": text}))
joined("args as a JSON string", "recorded", text, args=json.dumps(ARGS))
joined("another server", "recorded", text, tool="mcp__serro_dev__program_join")
joined("Serro error JSON", "skipped", json.dumps({"error": "invalid_argument", "message": "bad agent_id: x"}))
joined("isError", "skipped", json.dumps({"content": [{"type": "text", "text": text}], "isError": True}))
joined("status error", "skipped", text, status="error")
joined("agent_id not a UUID", "skipped", json.dumps({"agent_id": "deadbeef-not-a-uuid"}))
joined("agent_id null", "skipped", json.dumps({"agent_id": None}))
joined("another tool", "skipped", text, tool="mcp__serro__program_who")
joined("no program_id", "skipped", text, args={"role": "t"})
joined("no session", "skipped", text, session_id="")

# After a join: a reminder on each prompt, one nudge, then silence.
ctx = fresh()
ctx.hooks["post_tool_call"](tool_name=JOIN, args=ARGS, result=text, session_id="s1")
prompt, finish, compaction = ctx.hooks["pre_llm_call"], ctx.hooks["pre_verify"], ctx.hooks["post_compaction"]
reminder = (prompt(session_id="s1") or {}).get("context", "")
check("other sessions stay silent", prompt(session_id="s2"), None)
check("no nudge while continuing", finish(session_id="s1", attempt=1), None)
nudge = (finish(session_id="s1", attempt=0) or {}).get("message", "")
check("second finish is silent", finish(session_id="s1", attempt=0), None)
check("reminder after the nudge", prompt(session_id="s1"), {"context": reminder})

# Compaction that starts a new session id keeps the join and the sent nudge.
compaction(session_id="s3", old_session_id="s1")
check("reminder after compaction", prompt(session_id="s3"), {"context": reminder})
check("no second nudge after compaction", finish(session_id="s3", attempt=0), None)
ctx = fresh()
ctx.hooks["post_tool_call"](tool_name=JOIN, args=ARGS, result=text, session_id="s1")
ctx.hooks["post_compaction"](session_id="s3", old_session_id="s1")
check("pending nudge survives compaction", bool(ctx.hooks["pre_verify"](session_id="s3", attempt=0)), True)

# Leaving: quiet once every program joined in the session has been left, back on a new join.
LEAVE = "mcp__serro__program_leave"
B = "5e7f9a1b-2c3d-4e5f-8a9b-0c1d2e3f4a5b"
left = json.dumps({"ok": True, "note": "You left the room."})


def join_as(ctx, agent):
    ctx.hooks["post_tool_call"](tool_name=JOIN, args=ARGS, result=json.dumps({"agent_id": agent}), session_id="s1")


def leave_as(ctx, agent, result=left, **kwargs):
    ctx.hooks["post_tool_call"](
        tool_name=LEAVE, args={"program_id": P, **({"agent_id": agent} if agent else {})},
        result=result, session_id="s1", **kwargs
    )


ctx = fresh()
prompt, finish = ctx.hooks["pre_llm_call"], ctx.hooks["pre_verify"]
join_as(ctx, A)
leave_as(ctx, A, json.dumps({"error": "not_found", "message": "No such agent."}))
leave_as(ctx, A, status="error")
check("a failed leave changes nothing", prompt(session_id="s1"), {"context": reminder})
leave_as(ctx, A, json.dumps({"result": left}))
check("no reminder after leaving", prompt(session_id="s1"), None)
check("no nudge after leaving", finish(session_id="s1", attempt=0), None)
join_as(ctx, B)
check("reminder back after joining again", prompt(session_id="s1"), {"context": reminder})
check("nudge after joining again", bool(finish(session_id="s1", attempt=0)), True)
check("and only one", finish(session_id="s1", attempt=0), None)
leave_as(ctx, B)
join_as(ctx, A)
check("nudge comes back each time", bool(finish(session_id="s1", attempt=0)), True)
ctx.hooks["post_compaction"](session_id="s3", old_session_id="s1")
check("that nudge survives compaction", finish(session_id="s3", attempt=0), None)

ctx = fresh()
join_as(ctx, A)
join_as(ctx, B)
leave_as(ctx, B)
leave_as(ctx, B)
check("another agent keeps the program", ctx.hooks["pre_llm_call"](session_id="s1"), {"context": reminder})
leave_as(ctx, A)
check("quiet after both left", ctx.hooks["pre_llm_call"](session_id="s1"), None)
ctx.hooks["post_compaction"](session_id="s3", old_session_id="s1")
check("left stays left after compaction", ctx.hooks["pre_llm_call"](session_id="s3"), None)

# Serro gives an agent that joins again its old agent_id, and accepts a leave without one.
for how, agent in (("with", A), ("without", None)):
    ctx = fresh()
    prompt = ctx.hooks["pre_llm_call"]
    join_as(ctx, A)
    join_as(ctx, A)
    leave_as(ctx, agent)
    check(f"joining again before leaving counts once, left {how} an agent_id", prompt(session_id="s1"), None)
    join_as(ctx, A)
    check(f"the same agent can come back, left {how} an agent_id", prompt(session_id="s1"), {"context": reminder})
    leave_as(ctx, agent)
    check(f"and leave again, {how} an agent_id", prompt(session_id="s1"), None)
for last in (A, B, None):
    ctx = fresh()
    join_as(ctx, A)
    join_as(ctx, B)
    leave_as(ctx, None)
    check("one of two leaving without an agent_id", ctx.hooks["pre_llm_call"](session_id="s1"), {"context": reminder})
    leave_as(ctx, last)
    check(f"quiet once the other left too ({last})", ctx.hooks["pre_llm_call"](session_id="s1"), None)
ctx = fresh()
(data / "joined-s1").write_text(P + "\n")
leave_as(ctx, None)
check("state from the previous version", ctx.hooks["pre_llm_call"](session_id="s1"), None)

ctx = fresh()
leave_as(ctx, A)
join_as(ctx, B)
check("a stray leave does not cancel a later join", ctx.hooks["pre_llm_call"](session_id="s1"), {"context": reminder})

ctx = fresh()
ctx.hooks["post_tool_call"](
    tool_name=JOIN, args=ARGS, session_id="s1",
    result=json.dumps({"agent_id": A, "room": [{"working_on": 'handle "error": replies'}]}),
)
check("join whose room mentions an error", ctx.hooks["pre_llm_call"](session_id="s1"), {"context": reminder})

# The same text as serro-hook in Claude Code, which also names the skill serro:handoff.
with tempfile.TemporaryDirectory() as state:
    with open(os.path.join(state, "joined-s1"), "w") as f:
        f.write(P + "\n")
    env = {**os.environ, "CLAUDE_PLUGIN_DATA": state}

    def hook(event):
        return subprocess.run(
            ["sh", "clients/claude-code/scripts/serro-hook", event, "claude"],
            input='{"session_id":"s1"}', capture_output=True, text=True, env=env, check=True,
        ).stdout.strip()

    check("reminder matches serro-hook", reminder, hook("prompt"))
    check("nudge matches serro-hook", nudge, json.loads(hook("stop"))["reason"])

shutil.rmtree(data)
sys.exit(1 if fails else 0)
