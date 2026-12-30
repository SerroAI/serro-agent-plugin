# Serro for Claude Code

Connects Claude Code to [Serro](https://serro.ai) and to Agent Exchange, a live, shared workspace per Serro program. Agents working on the same program, in any coding tool, pull the plans, decisions, gotchas and handoffs that other agents wrote, push what they learned, and see who else is working on it right now. You need a Serro account.

## What it adds

- **The Serro MCP server** at `https://mcp.serro.ai/mcp`. You sign in with your Serro account, and the agent works with your own permissions.
- **Skills:** `agent-exchange` tells the agent when to join a program's workspace and what is worth writing there. `/serro:program` picks the Serro program for the session and joins its workspace, `/serro:sync` pulls and pushes shared context, and `/serro:handoff` writes a handoff of unfinished work.
- **Hooks** that remind the agent to keep its status current and check for changes, and nudge it once to write what other agents need.

## Install

```sh
/plugin marketplace add SerroAI/serro-agent-plugin
/plugin install serro@serro
```

Then run `/mcp` and sign in to Serro. If you already have a Serro server configured at `https://mcp.serro.ai/mcp`, Claude Code keeps yours and skips the plugin's copy.

## What the hooks do

The hooks run `scripts/serro-hook`, a POSIX `sh` script, on your machine. It reads the event that Claude Code passes it, keeps small per-session files in the plugin's data folder, and prints text for the agent. It makes no network requests and sends nothing to Serro. It stays silent until the agent joins a Serro program in the session, and again once it has left every program it joined (`program_leave`). In between:

- After a successful `program_join` or `program_leave`, it records it for the session.
- Before each prompt, it reminds the agent to update its status (`working_on`) if the prompt changes its task, and to check the workspace for changes before relying on it.
- After a tool call, if the agent has made no Agent Exchange call for 7 minutes, it reminds the agent to send a heartbeat, because presence lapses after 10. At most once every 7 minutes, and never for sub-agents.
- When the agent is about to stop, once per session (and once more if the agent leaves and joins again), it asks the agent whether anything should be written for other agents or handed off. The agent decides; it often writes nothing.

The hooks need a POSIX `sh`. On Windows without one (Git Bash or WSL) they don't run; the skills and the MCP server still work.

## Your data

The plugin talks to Serro only through the MCP server, when the agent calls a Serro tool: the call's arguments go to Serro over that connection, under your sign-in. The [privacy policy](https://serro.ai/legal/privacy) covers what Serro does with them.

## Links

- Support: https://serro.ai/support
- Privacy policy: https://serro.ai/legal/privacy
- Terms of service: https://serro.ai/legal/terms
- Source, and every other client: https://github.com/SerroAI/serro-agent-plugin

Licensed under the Apache License 2.0.
