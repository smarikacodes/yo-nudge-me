#!/usr/bin/env bash
# Hook entry point: yo-hook.sh approval | task_complete | hello

event="${1:-}"
hook_input=$(cat 2>/dev/null)

# shellcheck source=lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh" || exit 0

yo_load_config

# True while a background task is running that will wake Claude again.
# Shell tasks are ignored because something like a dev server may never exit.
is_waiting_on_background_task() {
  if yo_have_jq; then
    printf '%s' "$hook_input" \
      | jq -e 'any(.background_tasks[]?; .status == "running" and .type != "shell")' >/dev/null 2>&1
  else
    printf '%s' "$hook_input" | tr -d '\n' | tr '}' '\n' \
      | grep '"status"[[:space:]]*:[[:space:]]*"running"' \
      | grep -Eq '"type"[[:space:]]*:[[:space:]]*"(subagent|monitor|workflow|teammate|cloud session|MCP task)"'
  fi
}

# Plays in the background so the hook returns immediately.
play_event_in_background() {
  (trap '' HUP; yo_play_event "$1") >/dev/null 2>&1 </dev/null &
}

should_play() {
  [ "$YO_MUTED" = true ] && return 1

  if [ "$event" = task_complete ]; then
    yo_json_has "$hook_input" agent_id && return 1
    is_waiting_on_background_task && return 1
    # Cursor stop: a cancelled turn is not a finished task.
    [ "$(yo_json_get "$hook_input" status)" = aborted ] && return 1
  fi

  # An unknown state plays: an extra sound is better than a missed alert.
  case "$(yo_session_state)" in
    focused|headless) return 1 ;;
    *) return 0 ;;
  esac
}

say_hello() {
  local marker="$YO_DATA_DIR/.hello-done" message
  [ -e "$marker" ] && return
  # Save the greeting for a session someone can see.
  [ "$(yo_json_get "$hook_input" is_background_agent)" = true ] && return
  [ "$(yo_session_state)" = headless ] && return
  mkdir -p "$YO_DATA_DIR" 2>/dev/null || return
  { : > "$marker"; } 2>/dev/null || return
  [ "$YO_MUTED" = false ] && play_event_in_background task_complete
  message="yo-nudge-me is on. Mario will yell when Claude needs you and you are in another window. Try /yo list or /yo test."
  printf '{"systemMessage":"%s","additional_context":"%s"}\n' "$message" "$message"
}

# Cursor permission hooks block the tool when stdout is not a valid decision.
# allow leaves Cursor's own approval prompt unchanged.
allow_cursor_tool() {
  case "$(yo_json_get "$hook_input" hook_event_name)" in
    beforeShellExecution|beforeMCPExecution)
      printf '%s\n' '{"permission":"allow"}'
      ;;
  esac
}

case "$event" in
  approval)
    should_play && play_event_in_background "$event"
    allow_cursor_tool
    ;;
  task_complete) should_play && play_event_in_background "$event" ;;
  hello) say_hello ;;
esac
exit 0
