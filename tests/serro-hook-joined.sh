#!/bin/sh
# Tests that serro-hook records a program_join or program_leave only when it
# succeeded, in each client's hook input, and when a session gets the reminder
# and the nudge.
# Run from the repo root: sh tests/serro-hook-joined.sh

hook=clients/cursor/scripts/serro-hook
for copy in clients/claude-code/scripts/serro-hook clients/codex/scripts/serro-hook \
	clients/pi/scripts/serro-hook clients/antigravity/scripts/serro-hook \
	clients/opencode/scripts/serro-hook clients/agent-plugins/serro/scripts/serro-hook; do
	cmp -s "$hook" "$copy" || { echo "FAIL: $copy differs from $hook"; exit 1; }
done

TMPDIR=$(mktemp -d); export TMPDIR
# Hook state must land in $TMPDIR, even when run from inside a plugin's hook.
unset CLAUDE_PLUGIN_DATA PLUGIN_DATA
trap 'rm -rf "$TMPDIR"' EXIT
P=3f6c2a1e-8d4b-4c7a-9e2f-1b5d7a9c0e42
A=9a1b2c3d-4e5f-4a6b-8c7d-0e1f2a3b4c5d
O=0d5a0e3c-7b1f-4c2a-9e8d-1f2a3b4c5d6e
fails=0

# check <name> <want: recorded|skipped> <hook input JSON> [client]
check() {
	rm -rf "$TMPDIR/serro-agent-plugin"
	printf '%s' "$3" | sh "$hook" joined "${4:-cursor}"
	if [ -s "$TMPDIR/serro-agent-plugin/joined-c1" ]; then got=recorded; else got=skipped; fi
	if [ "$got" = "$2" ]; then echo "ok    $1"; else echo "FAIL  $1: $got, want $2"; fails=$((fails + 1)); fi
}

# Cursor sends tool_input and result_json as JSON strings, so their quotes are
# escaped once, and text content inside result_json twice.
start="{\"conversation_id\":\"c1\",\"tool_name\":\"program_join\""
args="\"tool_input\":\"{\\\"program_id\\\":\\\"$P\\\",\\\"role\\\":\\\"t\\\",\\\"working_on\\\":\\\"fix agent_id handling\\\"}\""

check "success in text content" recorded \
	"$start,$args,\"result_json\":\"{\\\"content\\\":[{\\\"type\\\":\\\"text\\\",\\\"text\\\":\\\"{\\\\\\\"agent_id\\\\\\\": \\\\\\\"$A\\\\\\\"}\\\"}],\\\"isError\\\":false}\",\"duration\":5}"
check "success in structuredContent, result before args" recorded \
	"$start,\"result_json\":\"{\\\"structuredContent\\\":{\\\"agent_id\\\":\\\"$A\\\"}}\",$args}"
check "isError, args mention agent_id" skipped \
	"$start,$args,\"result_json\":\"{\\\"content\\\":[{\\\"type\\\":\\\"text\\\",\\\"text\\\":\\\"program not found\\\"}],\\\"isError\\\":true}\"}"
check "error text mentioning agent_id:" skipped \
	"$start,$args,\"result_json\":\"{\\\"error\\\":\\\"missing agent_id: invalid\\\"}\"}"
check "Serro error JSON without isError" skipped \
	"$start,$args,\"result_json\":\"{\\\"content\\\":[{\\\"type\\\":\\\"text\\\",\\\"text\\\":\\\"{\\\\\\\"error\\\\\\\": \\\\\\\"invalid_argument\\\\\\\", \\\\\\\"message\\\\\\\": \\\\\\\"bad agent_id: x\\\\\\\"}\\\"}]}\"}"
# The program is the program_id key, not text in another argument.
for note in "program_id: $O" "\\\\\\\"program_id\\\\\\\": \\\\\\\"$O\\\\\\\""; do
	rm -rf "$TMPDIR/serro-agent-plugin"
	printf '%s' "$start,\"tool_input\":\"{\\\"working_on\\\":\\\"$note\\\",\\\"program_id\\\":\\\"$P\\\"}\",\"result_json\":\"{\\\"agent_id\\\":\\\"$A\\\"}\"}" | sh "$hook" joined cursor
	got=$(cat "$TMPDIR/serro-agent-plugin/joined-c1" 2>/dev/null)
	if [ "$got" = "$P $A" ]; then echo "ok    program from its key, not working_on ($note)"; else echo "FAIL  working_on ($note): got '$got'"; fails=$((fails + 1)); fi
done
check "agent_id not a UUID" skipped \
	"$start,$args,\"result_json\":\"{\\\"agent_id\\\":\\\"deadbeef-not-a-uuid\\\"}\"}"
check "agent_id UUID with extra characters" skipped \
	"$start,$args,\"result_json\":\"{\\\"agent_id\\\":\\\"${A}x\\\"}\"}"
check "agent_id null" skipped \
	"$start,$args,\"result_json\":\"{\\\"agent_id\\\":null}\"}"
check "no result_json" skipped \
	"$start,$args}"
check "another tool" skipped \
	"{\"conversation_id\":\"c1\",\"tool_name\":\"program_who\",$args,\"result_json\":\"{\\\"agent_id\\\":\\\"$A\\\"}\"}"

# Codex sends tool_input and tool_response as JSON objects; MCP text content
# is a JSON string inside tool_response.
cstart="{\"session_id\":\"c1\",\"hook_event_name\":\"PostToolUse\",\"tool_name\":\"mcp__serro__program_join\""
cargs="\"tool_input\":{\"program_id\":\"$P\",\"role\":\"t\",\"working_on\":\"fix agent_id handling\"}"

check "codex: success in text content" recorded \
	"$cstart,$cargs,\"tool_response\":{\"content\":[{\"type\":\"text\",\"text\":\"{\\\"agent_id\\\": \\\"$A\\\"}\"}]}}" codex
check "codex: success in structuredContent" recorded \
	"$cstart,$cargs,\"tool_response\":{\"structuredContent\":{\"agent_id\":\"$A\"},\"isError\":false}}" codex
check "codex: Serro error JSON" skipped \
	"$cstart,$cargs,\"tool_response\":{\"content\":[{\"type\":\"text\",\"text\":\"{\\\"error\\\": \\\"invalid_argument\\\", \\\"message\\\": \\\"missing agent_id: x\\\"}\"}]}}" codex
check "codex: isError" skipped \
	"$cstart,$cargs,\"tool_response\":{\"content\":[{\"type\":\"text\",\"text\":\"program not found\"}],\"isError\":true}}" codex

# pi's extension sends its tool_result event the same way, from JSON.stringify:
# no spaces, isError always present, structuredContent dropped when undefined.
pstart="{\"session_id\":\"c1\",\"tool_name\":\"mcp__serro__program_join\",\"tool_input\":{\"program_id\":\"$P\",\"role\":\"t\"}"
check "pi: success in text content" recorded \
	"$pstart,\"tool_response\":{\"content\":[{\"type\":\"text\",\"text\":\"{\\\"agent_id\\\": \\\"$A\\\"}\"}],\"isError\":false}}" pi
check "pi: isError" skipped \
	"$pstart,\"tool_response\":{\"content\":[{\"type\":\"text\",\"text\":\"{\\\"agent_id\\\": \\\"$A\\\"}\"}],\"isError\":true}}" pi

# After a Codex join: one reminder per prompt, one nudge, then silence.
rm -rf "$TMPDIR/serro-agent-plugin"
printf '%s' "$cstart,$cargs,\"tool_response\":{\"structuredContent\":{\"agent_id\":\"$A\"}}}" | sh "$hook" joined codex
expect() {
	if printf '%s' "$3" | grep -q "$2"; then echo "ok    $1"; else echo "FAIL  $1: got '$3'"; fails=$((fails + 1)); fi
}
silent() {
	if [ -z "$2" ]; then echo "ok    $1"; else echo "FAIL  $1: got '$2'"; fails=$((fails + 1)); fi
}
stop='{"session_id":"c1","hook_event_name":"Stop","stop_hook_active":false}'
expect "codex: prompt reminder" "joined program $P" "$(printf '%s' '{"session_id":"c1","prompt":"hi"}' | sh "$hook" prompt codex)"
expect "codex: stop nudge" '^{"decision":"block","reason":"Serro: before stopping.*serro-handoff skill' "$(printf '%s' "$stop" | sh "$hook" stop codex)"
silent "codex: second stop is silent" "$(printf '%s' "$stop" | sh "$hook" stop codex)"
rm -f "$TMPDIR/serro-agent-plugin/nudged-c1"
silent "codex: no nudge while continuing" "$(printf '%s' '{"session_id":"c1","stop_hook_active":true}' | sh "$hook" stop codex)"
silent "codex: other sessions stay silent" "$(printf '%s' '{"session_id":"c2","prompt":"hi"}' | sh "$hook" prompt codex)"

# Antigravity calls MCP tools through call_mcp_tool and sends no result. The
# result is the transcript step with the call's stepIdx, written only after the
# hook runs, so the join waits until a later hook finds that step. Its content
# is a timestamp header and the tool's text.
T="$TMPDIR/transcript.jsonl"
astart="{\"conversationId\":\"c1\",\"transcriptPath\":\"$T\",\"hookEventName\":\"PostToolUse\",\"toolCall\":{\"args\":{\"Arguments\":{\"program_id\":\"$P\",\"role\":\"t\",\"working_on\":\"fix agent_id handling\"},\"ServerName\":\"serro_serro\",\"ToolName\":\"program_join\"},\"id\":\"call_1\",\"name\":\"call_mcp_tool\"}"
step() { printf '{"step_index":%s,"source":"MODEL","type":"GENERIC","status":"DONE","content":"Created At: 2026-11-15T21:15:15-08:00\\n%s"}\n' "$1" "$2"; }
ok_step() { step "$1" "{\\\"agent_id\\\": \\\"$A\\\", \\\"protocol\\\": \\\"...\\\"}"; }
{ step 1 'hello'; ok_step 2; step 3 '{\"error\": \"invalid_argument\", \"message\": \"bad agent_id: x\"}'; } >"$T"
pre() { printf '{"conversationId":"%s","transcriptPath":"%s","hookEventName":"PreInvocation","invocationNum":%s}' "$1" "$T" "$2"; }
# check_ag <name> <want> <PostToolUse input>: the join hook, then a later hook.
check_ag() {
	rm -rf "$TMPDIR/serro-agent-plugin"
	printf '%s' "$3" | sh "$hook" joined antigravity
	pre c1 5 | sh "$hook" prompt antigravity >/dev/null
	if [ -s "$TMPDIR/serro-agent-plugin/joined-c1" ]; then got=recorded; else got=skipped; fi
	if [ "$got" = "$2" ]; then echo "ok    $1"; else echo "FAIL  $1: $got, want $2"; fails=$((fails + 1)); fi
}
check_ag "antigravity: success in transcript" recorded "$astart,\"stepIdx\":2,\"error\":\"\"}"
check_ag "antigravity: Serro error JSON in transcript" skipped "$astart,\"stepIdx\":3,\"error\":\"\"}"
check_ag "antigravity: failed call" skipped "$astart,\"stepIdx\":2,\"error\":\"connection reset\"}"
check_ag "antigravity: another MCP tool" skipped "$(printf '%s' "$astart" | sed 's/program_join/program_who/'),\"stepIdx\":2,\"error\":\"\"}"
check_ag "antigravity: result not in transcript yet" skipped "$astart,\"stepIdx\":9,\"error\":\"\"}"
ok_step 9 >>"$T"
pre c1 5 | sh "$hook" prompt antigravity >/dev/null
if [ -s "$TMPDIR/serro-agent-plugin/joined-c1" ]; then echo "ok    antigravity: join recorded once its result is written"; else echo "FAIL  antigravity: join recorded once its result is written"; fails=$((fails + 1)); fi

# The program comes from the call's arguments, not from the user's message.
for where in before after; do
	rm -rf "$TMPDIR/serro-agent-plugin"
	msg="\"lastUserInput\":\"join program_id: $O, and \\\"toolCall\\\": {\\\"program_id\\\": \\\"$O\\\"}\""
	if [ "$where" = before ]; then in=$(printf '%s' "$astart" | sed "s/^{/{$msg,/"); else in="$astart,$msg"; fi
	printf '%s' "$in,\"stepIdx\":2,\"error\":\"\"}" | sh "$hook" joined antigravity
	pre c1 5 | sh "$hook" prompt antigravity >/dev/null
	got=$(cat "$TMPDIR/serro-agent-plugin/joined-c1" 2>/dev/null)
	if [ "$got" = "$P $A" ]; then echo "ok    antigravity: program from the arguments, user message $where"; else echo "FAIL  antigravity: user message $where: got '$got'"; fails=$((fails + 1)); fi
done

# Nor from another argument that mentions one, quoted or not, before the key.
ajoin() { printf '{"conversationId":"c1","transcriptPath":"%s","toolCall":{"args":{"Arguments":{"working_on":"%s","program_id":"%s","role":"t"},"ServerName":"serro_serro","ToolName":"program_join"},"id":"call_1","name":"call_mcp_tool"},"stepIdx":2,"error":""}' "$T" "$1" "$P"; }
for note in "program_id: $O" '\"program_id\": \"'"$O"'\"'; do
	rm -rf "$TMPDIR/serro-agent-plugin"
	ajoin "$note" | sh "$hook" joined antigravity
	pre c1 5 | sh "$hook" prompt antigravity >/dev/null
	got=$(cat "$TMPDIR/serro-agent-plugin/joined-c1" 2>/dev/null)
	if [ "$got" = "$P $A" ]; then echo "ok    antigravity: program from its key, not working_on ($note)"; else echo "FAIL  antigravity: working_on ($note): got '$got'"; fails=$((fails + 1)); fi
done

# After an Antigravity join: a reminder at each turn's first model call, one nudge.
rm -rf "$TMPDIR/serro-agent-plugin"
printf '%s' "$astart,\"stepIdx\":2,\"error\":\"\"}" | sh "$hook" joined antigravity
astop="{\"conversationId\":\"c1\",\"transcriptPath\":\"$T\",\"hookEventName\":\"Stop\",\"executionNum\":0,\"terminationReason\":\"NO_TOOL_CALL\",\"error\":\"\"}"
silent "antigravity: no nudge after an error" "$(printf '%s' "$astop" | sed 's/NO_TOOL_CALL/ERROR/' | sh "$hook" stop antigravity)"
silent "antigravity: no nudge while continuing" "$(printf '%s' "$astop" | sed 's/"executionNum":0/"executionNum":1/' | sh "$hook" stop antigravity)"
expect "antigravity: stop nudge" '^{"decision":"continue","reason":"Serro: before stopping.*serro-handoff skill' "$(printf '%s' "$astop" | sh "$hook" stop antigravity)"
silent "antigravity: second stop is silent" "$(printf '%s' "$astop" | sh "$hook" stop antigravity)"
expect "antigravity: reminder at the first model call" '^{"injectSteps":\[{"systemMessage":{"systemMessage":"Serro Agent Exchange: you joined program '"$P" "$(pre c1 0 | sh "$hook" prompt antigravity)"
silent "antigravity: no reminder at later model calls" "$(pre c1 10 | sh "$hook" prompt antigravity)"
silent "antigravity: other sessions stay silent" "$(pre c2 0 | sh "$hook" prompt antigravity)"

# VS Code Copilot: Claude Code's field names, with the result as tool_response
# (VS Code's agent) or tool_result (Copilot's CLI agent), and JSON-only output.
gstart="{\"hook_event_name\":\"PostToolUse\",\"session_id\":\"c1\",\"tool_use_id\":\"call_1\",\"tool_name\":\"serro-program_join\",\"tool_input\":{\"program_id\":\"$P\",\"role\":\"implementer\",\"working_on\":\"fix agent_id handling\"}"
check "copilot: success in tool_result" recorded "$gstart,\"tool_result\":{\"result_type\":\"success\",\"text_result_for_llm\":\"{\\\"agent_id\\\":\\\"$A\\\",\\\"protocol\\\":\\\"...\\\"}\"}}" copilot
check "copilot: success in tool_response" recorded "$gstart,\"tool_response\":{\"content\":[{\"type\":\"text\",\"text\":\"{\\\"agent_id\\\": \\\"$A\\\"}\"}]}}" copilot
check "copilot: Serro error JSON" skipped "$gstart,\"tool_result\":{\"result_type\":\"failure\",\"text_result_for_llm\":\"{\\\"error\\\":\\\"conflict\\\",\\\"agent_id\\\":\\\"$A\\\",\\\"message\\\":\\\"already joined\\\"}\"}}" copilot
rm -rf "$TMPDIR/serro-agent-plugin"
printf '%s' "$gstart,\"tool_result\":{\"result_type\":\"success\",\"text_result_for_llm\":\"{\\\"agent_id\\\":\\\"$A\\\"}\"}}" | sh "$hook" joined copilot
gstop='{"hook_event_name":"Stop","session_id":"c1","stop_reason":"end_turn","stop_hook_active":false}'
expect "copilot: reminder as additionalContext" '^{"additionalContext":"Serro Agent Exchange: you joined program '"$P"'.*"hookSpecificOutput":{"hookEventName":"UserPromptSubmit","additionalContext":"Serro Agent Exchange: you joined program '"$P" "$(printf '%s' '{"hook_event_name":"UserPromptSubmit","session_id":"c1","prompt":"hi"}' | sh "$hook" prompt copilot)"
silent "copilot: no nudge while continuing" "$(printf '%s' "$gstop" | sed 's/"stop_hook_active":false/"stop_hook_active":true/' | sh "$hook" stop copilot)"
expect "copilot: stop nudge, top level and in hookSpecificOutput" '^{"decision":"block","reason":"Serro: before stopping.*serro-handoff skill.*"hookSpecificOutput":{"hookEventName":"Stop","decision":"block","reason":"Serro: before stopping.*serro-handoff skill' "$(printf '%s' "$gstop" | sh "$hook" stop copilot)"
silent "copilot: second stop is silent" "$(printf '%s' "$gstop" | sh "$hook" stop copilot)"

# Leaving: both go quiet once every program joined in the session has been left,
# and come back when one is joined again.
B=5e7f9a1b-2c3d-4e5f-8a9b-0c1d2e3f4a5b
Q=7c8d9e0f-1a2b-4c3d-9e4f-5a6b7c8d9e0f
left_note="You left the room. Leases you hold stay until they expire or you release them."

# join <client> <program> <agent_id> and leave <client> <program> <agent_id or "">
# [ok|error]: the joined hook, with each client's input.
join() { call "$1" program_join "{\"program_id\":\"$2\",\"role\":\"t\"}" "{\"agent_id\": \"$3\", \"protocol\": \"...\"}"; }
leave() {
	r="{\"ok\": true, \"note\": \"$left_note\"}"
	[ "${4:-ok}" = error ] && r="{\"error\": \"not_found\", \"message\": \"No such agent.\"}"
	if [ -n "$3" ]; then id=",\"agent_id\":\"$3\""; else id=""; fi
	call "$1" program_leave "{\"program_id\":\"$2\"$id}" "$r"
}
esc() { printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g'; }
ag_step=100
call() { # <client> <tool> <arguments JSON> <result text>
	text=$(esc "$4")
	case "$1" in
	claude) in="{\"session_id\":\"c1\",\"transcript_path\":\"$TMPDIR/none.jsonl\",\"hook_event_name\":\"PostToolUse\",\"tool_name\":\"mcp__plugin_serro_serro__$2\",\"tool_input\":$3,\"tool_response\":[{\"type\":\"text\",\"text\":\"$text\"}],\"tool_use_id\":\"toolu_1\"}" ;;
	codex | pi | opencode) in="{\"session_id\":\"c1\",\"tool_name\":\"mcp__serro__$2\",\"tool_input\":$3,\"tool_response\":{\"content\":[{\"type\":\"text\",\"text\":\"$text\"}],\"isError\":false}}" ;;
	cursor) in="{\"conversation_id\":\"c1\",\"tool_name\":\"$2\",\"tool_input\":\"$(esc "$3")\",\"result_json\":\"$(esc "{\"content\":[{\"type\":\"text\",\"text\":\"$text\"}]}")\"}" ;;
	copilot) in="{\"session_id\":\"c1\",\"tool_name\":\"serro-$2\",\"tool_input\":$3,\"tool_result\":{\"result_type\":\"success\",\"text_result_for_llm\":\"$text\"}}" ;;
	antigravity)
		ag_step=$((ag_step + 1))
		step "$ag_step" "$text" >>"$T"
		in="{\"conversationId\":\"c1\",\"transcriptPath\":\"$T\",\"toolCall\":{\"args\":{\"Arguments\":$3,\"ServerName\":\"serro_serro\",\"ToolName\":\"$2\"},\"id\":\"call_1\",\"name\":\"call_mcp_tool\"},\"stepIdx\":$ag_step,\"error\":\"\"}"
		;;
	esac
	printf '%s' "$in" | sh "$hook" joined "$1"
}
reminder() { # <client>
	case "$1" in
	antigravity) pre c1 0 | sh "$hook" prompt antigravity ;;
	cursor) printf '{"conversation_id":"c1"}' | sh "$hook" prompt cursor ;;
	*) printf '{"session_id":"c1","prompt":"hi"}' | sh "$hook" prompt "$1" ;;
	esac
}
stopped() { # <client>
	case "$1" in
	antigravity) printf '%s' "$astop" | sh "$hook" stop antigravity ;;
	cursor) printf '{"conversation_id":"c1","status":"completed","loop_count":0}' | sh "$hook" stop cursor ;;
	*) printf '{"session_id":"c1","stop_hook_active":false}' | sh "$hook" stop "$1" ;;
	esac
}
reset() { rm -rf "$TMPDIR/serro-agent-plugin"; }

for c in claude cursor codex pi opencode copilot antigravity; do
	reset
	join $c $P $A
	expect "$c: reminder after a join" "joined program $P in" "$(reminder $c)"
	leave $c $P $A error
	expect "$c: a failed leave changes nothing" "joined program $P in" "$(reminder $c)"
	leave $c $P $A
	silent "$c: no reminder after leaving" "$(reminder $c)"
	silent "$c: no nudge after leaving" "$(stopped $c)"
	join $c $P $B
	expect "$c: reminder back after joining again" "joined program $P in" "$(reminder $c)"
	expect "$c: nudge after joining again" "before stopping.*program $P need" "$(stopped $c)"
	silent "$c: and only one" "$(stopped $c)"
	leave $c $P "" error
	expect "$c: a failed leave without an agent_id changes nothing" "joined program $P in" "$(reminder $c)"
	leave $c $P ""
	silent "$c: no reminder after leaving without an agent_id" "$(reminder $c)"
	join $c $P $B
	expect "$c: reminder back after that" "joined program $P in" "$(reminder $c)"
done

reset
join codex $P $A
expect "nudge before leaving" "before stopping" "$(stopped codex)"
leave codex $P $A
silent "quiet after a nudge and a leave" "$(stopped codex)"
join codex $P $B
expect "nudge comes back after joining again" "before stopping" "$(stopped codex)"
silent "once" "$(stopped codex)"

reset
join codex $P $A
stopped codex >/dev/null
join codex $Q $B
silent "another program without leaving: still one nudge" "$(stopped codex)"
leave codex $P $A
expect "only the program still joined is named" "joined program $Q in" "$(reminder codex)"
leave codex $Q $B
silent "quiet once all are left" "$(reminder codex)"

reset
join codex $P $A
join codex $P $B
leave codex $P $B
expect "another agent in the same program keeps it" "joined program $P in" "$(reminder codex)"
leave codex $P $B
expect "leaving twice with one agent_id counts once" "joined program $P in" "$(reminder codex)"
leave codex $P $A
silent "quiet after both left" "$(reminder codex)"

# Serro gives an agent that joins again its old agent_id.
for id in "$A" ""; do
	how=${id:+with its agent_id}; how=${how:-without an agent_id}
	reset
	join codex $P $A
	join codex $P $A
	leave codex $P "$id"
	silent "joining again before leaving counts once, left $how" "$(reminder codex)"
	join codex $P $A
	expect "the same agent can come back, left $how" "joined program $P in" "$(reminder codex)"
	leave codex $P "$id"
	silent "and leave again, $how" "$(reminder codex)"
done

# A leave without an agent_id doesn't say which of two agents it was.
for last in $A $B ""; do
	reset
	join codex $P $A
	join codex $P $B
	leave codex $P ""
	expect "one of two agents leaving without an agent_id keeps the program" "joined program $P in" "$(reminder codex)"
	leave codex $P "$last"
	silent "quiet once the other left too (${last:-no agent_id})" "$(reminder codex)"
done

reset
leave codex $P $A
silent "a leave without a join stays silent" "$(reminder codex)"
join codex $P $B
expect "and does not cancel a later join" "joined program $P in" "$(reminder codex)"

reset
mkdir -p "$TMPDIR/serro-agent-plugin"
echo "$P" >"$TMPDIR/serro-agent-plugin/joined-c1"
: >"$TMPDIR/serro-agent-plugin/nudged-c1"
silent "state from the previous version: nudge not repeated" "$(stopped codex)"
leave codex $P $A
silent "state from the previous version: a leave quiets it" "$(reminder codex)"
echo "$P" >"$TMPDIR/serro-agent-plugin/joined-c1"
leave codex $P ""
silent "state from the previous version: so does one without an agent_id" "$(reminder codex)"

# Other agents' text quoted in a join's result does not make it a failure.
reset
call claude program_join "{\"program_id\":\"$P\"}" "{\"agent_id\": \"$A\", \"room\": [{\"working_on\": \"handle \\\"error\\\": replies\"}]}"
expect "claude: join whose room mentions an error" "joined program $P in" "$(reminder claude)"

# During long work, Claude Code's working hook asks for a heartbeat once the last
# program_* call is 7 minutes old.
beat="$TMPDIR/serro-agent-plugin/beat-c1"
working() { # <tool> [extra leading fields]
	printf '{"session_id":"c1",%s"hook_event_name":"PostToolUse","tool_name":"%s","tool_input":{"command":"x"},"tool_response":{"session_id":"other","agent_id":"z"}}' "$2" "$1" | sh "$hook" working
}
old() { touch -t 202001010000 "$beat"; }
reset
silent "working: silent before a join" "$(working Bash)"
working mcp__serro__program_join
join claude $P $A
silent "working: silent right after a join, whichever hook ran first" "$(working Bash)"
old
silent "working: silent for a sub-agent" "$(working Bash '"agent_id":"sub1",')"
expect "working: heartbeat reminder when stale" '^{"hookSpecificOutput":{"hookEventName":"PostToolUse","additionalContext":"Serro Agent Exchange: .*program_heartbeat' "$(working Bash)"
silent "working: not again right away" "$(working Bash)"
old
silent "working: a program_* call is itself silent" "$(working mcp__serro__program_heartbeat)"
silent "working: and counts as a heartbeat" "$(working Bash)"
old
leave claude $P $A
silent "working: silent after leaving" "$(working Bash)"
join claude $P $B
expect "prompt reminder asks for a status update" "program_heartbeat with working_on" "$(reminder claude)"

[ "$fails" -eq 0 ] || exit 1
