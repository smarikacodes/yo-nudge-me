#!/usr/bin/env bash
# The /yo command: yo.sh [--data <plugin data dir>] <subcommand> [args]

if [ "${1:-}" = --data ]; then
  CLAUDE_PLUGIN_DATA="${2:-}"
  shift 2
fi

# shellcheck source=lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh" || { echo "yo-nudge-me: could not load lib.sh"; exit 1; }

yo_load_config

usage() {
  cat <<USAGE
yo-nudge-me commands
  /yo list                       show sounds and what each event plays
  /yo set approval <sound>       sound for "Claude needs your approval"
  /yo set task_complete <sound>  sound for "Claude finished"
  /yo preview <sound>            play a sound now
  /yo say <name> <voice> <text>  make a spoken sound (macOS)
  /yo test                       real test: switch windows within 5 seconds
  /yo on | off                   unmute / mute
  /yo volume <0-100>             set volume (default 50)

Add your own: drop a short .wav into
  $YO_DATA/sounds/
and it shows up in /yo list under its filename.
USAGE
}

save_config_or_explain() {
  yo_save_config || { echo "Could not write $YO_CONFIG. If the Bash sandbox is on, see Troubleshooting in the README."; return 1; }
}

explain_play_failure() {
  echo "Could not play the sound. See Troubleshooting in the README."
  return 1
}

play_or_explain() {
  yo_play "$1" "$YO_VOLUME" || explain_play_failure
}

describe_choice() {
  yo_sound_path "$1" >/dev/null && echo "$1" || echo "$1 (file missing, the default plays instead)"
}

cmd_list() {
  local status="on" name source unusable_sounds
  [ "$YO_MUTED" = true ] && status="OFF (muted, run /yo on)"
  mkdir -p "$YO_USER_SOUNDS" 2>/dev/null
  echo "yo-nudge-me  |  sounds: $status  |  volume: $YO_VOLUME"
  echo
  echo "  approval       -> $(describe_choice "$YO_APPROVAL")"
  echo "  task_complete  -> $(describe_choice "$YO_TASK_COMPLETE")"
  echo
  echo "Available sounds:"
  yo_list_sounds | while IFS=$'\t' read -r name source; do
    printf '  %-16s %s\n' "$name" "$source"
  done
  unusable_sounds=$(yo_list_unusable_sounds)
  if [ -n "$unusable_sounds" ]; then
    echo
    echo "Skipped (names must use letters, digits, - and _ and end in lowercase .wav):"
    printf '%s\n' "$unusable_sounds" | sed 's/^/  /'
  fi
  echo
  echo "Your own sounds go in: $YO_DATA/sounds/  (short .wav files)"
}

cmd_set() {
  local event="$1" name="$2" sound_file
  case "$event" in
    approval|task_complete) ;;
    *) echo "Usage: /yo set approval <sound>  or  /yo set task_complete <sound>"; return 1 ;;
  esac
  if ! yo_valid_name "$name"; then
    echo "Sound names use letters, digits, - and _ only."; return 1
  fi
  sound_file=$(yo_sound_path "$name") || {
    echo "No sound named '$name'. Run /yo list to see what's available."; return 1
  }
  play_or_explain "$sound_file" || { echo "$event was not changed."; return 1; }
  if [ "$event" = approval ]; then YO_APPROVAL=$name; else YO_TASK_COMPLETE=$name; fi
  save_config_or_explain || return 1
  echo "$event -> $name"
}

cmd_preview() {
  local name="$1" sound_file
  [ -z "$name" ] && { echo "Usage: /yo preview <sound>"; return 1; }
  sound_file=$(yo_sound_path "$name") || { echo "No sound named '$name'. Run /yo list."; return 1; }
  [ "$YO_VOLUME" -eq 0 ] && { echo "The volume is 0, so nothing is audible. Run /yo volume 50."; return 0; }
  play_or_explain "$sound_file" || return 1
  echo "Played $name at volume $YO_VOLUME."
}

cmd_say() {
  local name="$1" voice_and_phrase voice phrase suggestions
  [ "$YO_OS" = mac ] || { echo "/yo say only works on macOS."; return 1; }
  shift
  if [ -z "$name" ] || [ -z "$*" ]; then
    echo "Usage: /yo say <name> <voice> <text>"
    echo "Example: /yo say my-alert Samantha \"Claude needs your approval\""
    echo "To see your voices, run this in a terminal: say -v '?'"
    return 1
  fi
  if ! yo_valid_name "$name"; then
    echo "Sound names use letters, digits, - and _ only."; return 1
  fi
  if yo_sound_path "$name" >/dev/null; then
    echo "A sound named '$name' already exists. Pick another name, or delete your file from $YO_DATA/sounds/ first."; return 1
  fi
  voice_and_phrase=$(yo_split_voice_and_phrase "$*") || {
    echo "No single installed voice matches the start of '$*'."
    suggestions=$(yo_suggest_voices "${1%% *}")
    [ -n "$suggestions" ] && { echo "Did you mean one of these? Use the full name:"; printf '%s\n' "$suggestions" | sed 's/^/  /'; }
    echo "To see your voices, run this in a terminal: say -v '?'"
    return 1
  }
  voice=${voice_and_phrase%%$'\n'*}
  phrase=${voice_and_phrase#"$voice"}
  phrase=${phrase#$'\n'}
  [ -n "$phrase" ] || { echo "Add the text for $voice to say."; return 1; }
  yo_save_speech "$name" "$voice" "$phrase" || {
    echo "Could not create the sound. $voice may not be able to speak that text, or $YO_DATA/sounds/ is not writable."; return 1
  }
  echo "Saved $name: $voice says \"$phrase\""
  echo "Use it with: /yo set approval $name  or  /yo set task_complete $name"
  yo_play "$YO_USER_SOUNDS/$name.wav" "$YO_VOLUME" || explain_play_failure
}

cmd_test() {
  local session_state approval_sound task_complete_sound
  sleep 5
  session_state=$(yo_session_state)
  case "$session_state" in
    focused)
      echo "Test result: this app was FOCUSED, so the hooks stay quiet (that's the point)."
      echo "Run /yo test again and switch to another app within 5 seconds to hear both sounds."
      return 0
      ;;
    headless)
      echo "Test result: no terminal or editor window was found above this session, so the hooks stay quiet."
      return 0
      ;;
  esac

  if [ "$YO_MUTED" = true ]; then
    echo "Test result: sounds are muted. Run /yo on."
    return 0
  fi
  if [ "$YO_VOLUME" -eq 0 ]; then
    echo "Test result: the volume is 0, so nothing is audible. Run /yo volume 50."
    return 0
  fi
  yo_play_event approval || { explain_play_failure; return 1; }
  approval_sound=$YO_PLAYED_SOUND
  sleep 0.4
  yo_play_event task_complete || { explain_play_failure; return 1; }
  task_complete_sound=$YO_PLAYED_SOUND

  if [ "$session_state" = unfocused ]; then
    echo "Test result: you were in another app, so both sounds played: $approval_sound (approval), then $task_complete_sound (task complete)."
  else
    echo "Test result: focus could not be determined, so yo-nudge-me plays every time. Both sounds played: $approval_sound, then $task_complete_sound."
    echo "See Troubleshooting in the README to enable focus detection."
  fi
}

cmd_mute() {
  YO_MUTED=$1
  save_config_or_explain || return 1
  if [ "$YO_MUTED" = true ]; then echo "Sounds off. Run /yo on to bring Mario back."; else echo "Sounds on."; fi
}

cmd_volume() {
  local volume="$1"
  [ -z "$volume" ] && { echo "Volume is $YO_VOLUME. Usage: /yo volume <0-100>"; return 0; }
  yo_valid_volume "$volume" || { echo "Volume must be a whole number from 0 to 100, without leading zeros."; return 1; }
  YO_VOLUME=$volume
  save_config_or_explain || return 1
  echo "Volume -> $volume"
  yo_play_event task_complete || explain_play_failure
}

case "${1:-}" in
  ""|list|status) cmd_list ;;
  set)            cmd_set "${2:-}" "${3:-}" ;;
  preview|play)   cmd_preview "${2:-}" ;;
  say)            shift; cmd_say "$@" ;;
  test)           cmd_test ;;
  on|unmute)      cmd_mute false ;;
  off|mute)       cmd_mute true ;;
  volume|vol)     cmd_volume "${2:-}" ;;
  help|-h|--help) usage ;;
  *)              echo "Unknown command: $1"; echo; usage; exit 1 ;;
esac
