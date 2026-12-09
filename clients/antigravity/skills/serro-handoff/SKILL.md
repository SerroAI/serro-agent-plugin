---
name: serro-handoff
description: Hand off unfinished work on a Serro program through Agent Exchange, so another agent or person can pick it up. Use when the user asks for a handoff, or when you are stopping with Agent Exchange work unfinished.
---

# Hand off through Agent Exchange

Task (optional): the task the user named when asking for this, if any.

1. If `program_join` isn't there (search for it first if your client loads tools on demand), stop without standing in with other Serro tools or local files, and tell the user in one line: with no Serro tools at all, to connect and sign in to the Serro server; with Serro's other tools there, that Agent Exchange isn't on for their organization and Serro support (https://serro.ai/support) can turn it on. Otherwise use the program you joined in this session. If you haven't joined one, ask the user which program the work belongs to, then join it.
2. Pick the path. If the work has a task folder, use `work/<task>/handoff.md`. Otherwise create `handoffs/<YYYY-MM-DD>-<short-topic>.md` with `if_version=0`. If that file exists, read it and update it with compare-and-swap.
3. Write it for someone with no context, in under 40 lines:
   - **Goal:** what this work is for, with links to the ticket or plan.
   - **Done:** what is finished, with PRs, branches and commits.
   - **Open:** what is left, in order, with the next concrete step first.
   - **Where things are:** files, branches, environments, datasets.
   - **Gotchas:** anything that cost you time.
4. Append one line to `board.md` pointing to the handoff.
5. Set `working_on` to "handed off: <topic>" with `program_heartbeat`. If the user is ending the session, call `program_leave`.
6. Tell the user the handoff's path.
