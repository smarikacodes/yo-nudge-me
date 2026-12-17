#!/usr/bin/env bash
# Shared helpers, sourced by yo-hook.sh and yo.sh.

YO_ROOT="${CLAUDE_PLUGIN_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
YO_DATA="${CLAUDE_PLUGIN_DATA:-$HOME/.claude/plugins/data/yo-nudge-me-yo-nudge-me}"

yo_detect_os() {
  case "$(uname -s 2>/dev/null)" in
    Darwin) echo mac ;;
    MINGW*|MSYS*|CYGWIN*) echo windows ;;
    Linux) echo linux ;;
    *) echo other ;;
  esac
}
YO_OS=$(yo_detect_os)

# Git Bash receives C:\... paths but needs /c/... ones; Windows programs need the reverse.
yo_to_unix_path() {
  if [ "$YO_OS" = windows ] && command -v cygpath >/dev/null 2>&1; then cygpath -u "$1"; else printf '%s' "$1"; fi
}
yo_to_windows_path() {
  if [ "$YO_OS" = windows ] && command -v cygpath >/dev/null 2>&1; then cygpath -w "$1"; else printf '%s' "$1"; fi
}

YO_ROOT_DIR=$(yo_to_unix_path "$YO_ROOT")
YO_DATA_DIR=$(yo_to_unix_path "$YO_DATA")
YO_CONFIG="$YO_DATA_DIR/config.json"
YO_USER_SOUNDS="$YO_DATA_DIR/sounds"
YO_BUILTIN_SOUNDS="$YO_ROOT_DIR/sounds"

YO_DEFAULT_APPROVAL=letsgo
YO_DEFAULT_TASK_COMPLETE=yahoo
YO_DEFAULT_VOLUME=50

# ---------- JSON ----------

yo_have_jq() { command -v jq >/dev/null 2>&1; }

# Prints the value of a top-level key, or nothing.
yo_json_get() {
  local json="$1" key="$2"
  if yo_have_jq; then
    printf '%s' "$json" | jq -r --arg key "$key" '.[$key] // empty' 2>/dev/null | tr -d '\r'
  else
    printf '%s' "$json" | tr -d '\n' | sed -n \
      -e "s/.*\"$key\"[[:space:]]*:[[:space:]]*\"\([^\"]*\)\".*/\1/p" \
      -e "s/.*\"$key\"[[:space:]]*:[[:space:]]*\([a-z0-9.][a-z0-9.]*\).*/\1/p" | head -n 1
  fi
}

yo_json_has() {
  local json="$1" key="$2"
  if yo_have_jq; then
    printf '%s' "$json" | jq -e --arg key "$key" 'has($key)' >/dev/null 2>&1
  else
    printf '%s' "$json" | grep -q "\"$key\"[[:space:]]*:"
  fi
}

# ---------- config ----------

yo_valid_name() { [[ "$1" =~ ^[A-Za-z0-9][A-Za-z0-9_-]{0,63}$ ]]; }

# Leading zeros are rejected: "08" is invalid JSON and an octal error in shell arithmetic.
yo_valid_volume() { [[ "$1" =~ ^(100|[1-9]?[0-9])$ ]]; }

# Missing or invalid values fall back to defaults.
yo_load_config() {
  YO_APPROVAL=$YO_DEFAULT_APPROVAL
  YO_TASK_COMPLETE=$YO_DEFAULT_TASK_COMPLETE
  YO_VOLUME=$YO_DEFAULT_VOLUME
  YO_MUTED=false
  [ -r "$YO_CONFIG" ] || return 0
  local json value
  json=$(cat "$YO_CONFIG" 2>/dev/null) || return 0
  value=$(yo_json_get "$json" approval);      yo_valid_name "$value"   && YO_APPROVAL=$value
  value=$(yo_json_get "$json" task_complete); yo_valid_name "$value"   && YO_TASK_COMPLETE=$value
  value=$(yo_json_get "$json" volume);        yo_valid_volume "$value" && YO_VOLUME=$value
  value=$(yo_json_get "$json" muted);         [ "$value" = true ]      && YO_MUTED=true
  return 0
}

yo_save_config() {
  mkdir -p "$YO_DATA_DIR" 2>/dev/null || return 1
  local temp_file="$YO_CONFIG.tmp.$$"
  printf '{\n  "approval": "%s",\n  "task_complete": "%s",\n  "volume": %s,\n  "muted": %s\n}\n' \
    "$YO_APPROVAL" "$YO_TASK_COMPLETE" "$YO_VOLUME" "$YO_MUTED" 2>/dev/null > "$temp_file" && mv -f "$temp_file" "$YO_CONFIG"
}

# ---------- sounds ----------

# User sounds win over built-in ones with the same name.
yo_sound_path() {
  local name="$1" folder
  yo_valid_name "$name" || return 1
  for folder in "$YO_USER_SOUNDS" "$YO_BUILTIN_SOUNDS"; do
    if [ -r "$folder/$name.wav" ]; then printf '%s' "$folder/$name.wav"; return 0; fi
  done
  return 1
}

# Prints one "name<TAB>source" per line.
yo_list_sounds() {
  local file name
  for file in "$YO_USER_SOUNDS"/*.wav; do
    [ -r "$file" ] || continue
    name=$(basename "$file" .wav)
    yo_valid_name "$name" && printf '%s\tyours\n' "$name"
  done
  for file in "$YO_BUILTIN_SOUNDS"/*.wav; do
    [ -r "$file" ] || continue
    name=$(basename "$file" .wav)
    [ -r "$YO_USER_SOUNDS/$name.wav" ] || printf '%s\tbuilt-in\n' "$name"
  done
}

# Prints files in the user sounds folder that cannot be used under their current name.
yo_list_unusable_sounds() {
  local file filename
  for file in "$YO_USER_SOUNDS"/*; do
    [ -f "$file" ] || continue
    filename=$(basename "$file")
    case "$filename" in
      *.wav) yo_valid_name "${filename%.wav}" || printf '%s\n' "$filename" ;;
      *) printf '%s\n' "$filename" ;;
    esac
  done
}

# ---------- speech (macOS) ----------

# Prints one installed voice name per line.
yo_list_voices() {
  say -v '?' 2>/dev/null | sed -E 's/[[:space:]]+[a-z]{2,3}_[A-Za-z0-9_]+[[:space:]]+#.*$//'
}

# Splits "<voice> <phrase>" and prints the full voice name, then the phrase, on two lines.
# Voice names can contain spaces, so the longest installed name that matches wins.
# macOS may list "Samantha" as "Samantha (English (US))", so the short name also works
# when only one voice has it. Fails if nothing matches: `say` accepts unknown voices silently.
yo_split_voice_and_phrase() {
  yo_list_voices | YO_TEXT="$1" awk '
    function matches(name) { return index(lower_text, tolower(name) " ") == 1 }
    BEGIN { text = ENVIRON["YO_TEXT"]; lower_text = tolower(text) " " }
    {
      if (length($0) > length(voice) && matches($0)) voice = $0
      short = $0
      sub(/ \(.*$/, "", short)
      if (short != $0 && matches(short) && $0 != short_voice) {
        short_voice = $0; short_name = short; short_count++
      }
    }
    END {
      typed = voice
      if (voice == "" && short_count == 1) { voice = short_voice; typed = short_name }
      if (voice == "") exit 1
      phrase = substr(text, length(typed) + 1)
      sub(/^[ \t]+/, "", phrase)
      print voice
      print phrase
    }'
}

# Prints installed voices whose name starts with the given word.
yo_suggest_voices() {
  yo_list_voices | sort -u | YO_TEXT="$1" awk 'index(tolower($0), tolower(ENVIRON["YO_TEXT"])) == 1'
}

# Saves a spoken phrase as a user sound. A voice that cannot read the text gives a near-empty clip, which fails.
yo_save_speech() {
  local name="$1" voice="$2" phrase="$3" temp_file="$YO_DATA_DIR/.speech.$$.wav"
  mkdir -p "$YO_USER_SOUNDS" 2>/dev/null || return 1
  # The phrase goes through stdin so one starting with "-" is not read as an option.
  if printf '%s' "$phrase" | say -v "$voice" -o "$temp_file" --data-format=LEI16@44100 -f - 2>/dev/null \
    && afinfo "$temp_file" 2>/dev/null | awk '/estimated duration/ && $3 >= 0.1 { found = 1 } END { exit !found }' \
    && mv -f "$temp_file" "$YO_USER_SOUNDS/$name.wav" 2>/dev/null; then return 0; fi
  rm -f "$temp_file"
  return 1
}

# ---------- focus detection ----------

# Prints our ancestor PIDs, nearest first. Fails if the chain could not be followed to the top.
yo_ancestor_pids() {
  local pid=$$ depth=0
  while [ -n "$pid" ] && [ "$pid" -gt 1 ] 2>/dev/null && [ "$depth" -lt 40 ]; do
    printf '%s\n' "$pid"
    pid=$(ps -o ppid= -p "$pid" 2>/dev/null | tr -d ' ')
    depth=$((depth + 1))
  done
  [ -n "$pid" ]
}

# The first call can block on the macOS permission dialog; give up before the hook times out.
yo_ask_system_events() {
  perl -e 'alarm 3; exec @ARGV' osascript -e "tell application \"System Events\" to get $1" 2>/dev/null
}

# 0 = an ancestor is an app or terminal, 1 = none is (headless worker), 2 = unknown.
yo_has_ui_ancestor() {
  local pid ancestor_pids chain_complete=true
  ancestor_pids=$(yo_ancestor_pids) || chain_complete=false
  case "$YO_OS" in
    mac)
      local app_pids command_path
      app_pids=$(yo_ask_system_events 'unix id of every application process') || return 2
      [ -n "$app_pids" ] || return 2
      app_pids=",$(printf '%s' "$app_pids" | tr -d ' '),"
      for pid in $ancestor_pids; do
        case "$app_pids" in *",$pid,"*) return 0 ;; esac
        # These servers detach from the terminal app, but a person is still there.
        command_path=$(ps -o comm= -p "$pid" 2>/dev/null)
        # Sessions started with `claude --bg` run from this app bundle, outside any terminal.
        case "$command_path" in */ClaudeCode.app/*) return 0 ;; esac
        case "${command_path##*/}" in
          tmux*|tmate|screen|SCREEN|zellij|dtach|abduco|wezterm-mux-server|iTermServer*|[Ee]macs*) return 0 ;;
        esac
      done
      [ "$chain_complete" = true ] || return 2
      return 1
      ;;
    linux)
      local tty have_xdotool=false
      command -v xdotool >/dev/null 2>&1 && have_xdotool=true
      for pid in $ancestor_pids; do
        tty=$(ps -o tty= -p "$pid" 2>/dev/null | tr -d ' ')
        [ -n "$tty" ] && [ "$tty" != "?" ] && return 0
        [ "$have_xdotool" = true ] && [ -n "$(xdotool search --pid "$pid" 2>/dev/null)" ] && return 0
      done
      [ "$chain_complete" = true ] || return 2
      # xdotool cannot see native Wayland windows, so finding none proves nothing there.
      [ "$have_xdotool" = true ] && [ -z "${WAYLAND_DISPLAY:-}" ] || return 2
      [ -z "${DISPLAY:-}" ] || xdotool getdisplaygeometry >/dev/null 2>&1 || return 2
      return 1
      ;;
    *) return 2 ;;
  esac
}

yo_powershell() {
  if command -v pwsh.exe >/dev/null 2>&1; then echo pwsh.exe
  elif command -v powershell.exe >/dev/null 2>&1; then echo powershell.exe
  else return 1; fi
}

# Git Bash children often have no living Windows parent, so the Windows ancestor walk has to
# start from the outermost bash, the one Claude launched. Prints 0 if it cannot be found.
yo_outermost_bash_windows_pid() {
  local pid=$$ parent_pid
  while parent_pid=$(cat "/proc/$pid/ppid" 2>/dev/null) && [ "${parent_pid:-0}" -gt 1 ]; do
    pid=$parent_pid
  done
  cat "/proc/$pid/winpid" 2>/dev/null || echo 0
}

# Prints the PID that owns the focused window, or nothing if it cannot be determined.
yo_focused_pid() {
  case "$YO_OS" in
    mac)
      yo_ask_system_events 'unix id of first application process whose frontmost is true'
      ;;
    linux)
      [ -z "${WAYLAND_DISPLAY:-}" ] && xdotool getactivewindow getwindowpid 2>/dev/null
      ;;
  esac
}

# Prints focused | unfocused | headless | unknown.
yo_session_state() {
  if [ "$YO_OS" = windows ]; then
    local powershell_command state
    powershell_command=$(yo_powershell) || { echo unknown; return; }
    # Give up before the hook itself times out.
    state=$(/usr/bin/timeout 5 "$powershell_command" -NoProfile -NonInteractive -ExecutionPolicy Bypass \
      -File "$(yo_to_windows_path "$YO_ROOT_DIR/scripts/win/focus.ps1")" \
      -StartPid "$(yo_outermost_bash_windows_pid)" 2>/dev/null | tr -d '\r\n')
    case "$state" in
      focused|unfocused|headless) echo "$state" ;;
      *) echo unknown ;;
    esac
    return
  fi

  yo_has_ui_ancestor
  case $? in
    1) echo headless; return ;;
    2) echo unknown; return ;;
  esac

  local focused_pid
  focused_pid=$(yo_focused_pid)
  if ! [[ "$focused_pid" =~ ^[0-9]+$ ]]; then echo unknown
  elif yo_ancestor_pids | grep -qx "$focused_pid"; then echo focused
  else echo unfocused
  fi
}

# ---------- playback ----------

# 0-100 -> 0.00-1.00. The C locale keeps the decimal separator a dot.
yo_volume_fraction() { LC_ALL=C awk -v volume="$1" 'BEGIN { printf "%.2f", volume / 100 }'; }

# Tries each installed player until one works.
yo_play_linux() {
  local file="$1" volume="$2"
  paplay --volume="$((volume * 65536 / 100))" "$file" && return
  pw-play --volume="$(yo_volume_fraction "$volume")" "$file" && return
  ffplay -nodisp -autoexit -loglevel quiet -volume "$volume" "$file" && return
  aplay -q "$file"
}

# Blocks until the clip ends and reports whether a player succeeded.
yo_play() {
  local file="$1" volume="$2"
  [ -r "$file" ] || return 1
  [ "$volume" -eq 0 ] && return 0
  case "$YO_OS" in
    mac) afplay -v "$(yo_volume_fraction "$volume")" "$file" ;;
    linux) yo_play_linux "$file" "$volume" ;;
    windows)
      local powershell_command
      powershell_command=$(yo_powershell) || return 1
      "$powershell_command" -NoProfile -NonInteractive -ExecutionPolicy Bypass \
        -File "$(yo_to_windows_path "$YO_ROOT_DIR/scripts/win/play.ps1")" \
        -Path "$(yo_to_windows_path "$file")" -Volume "$(yo_volume_fraction "$volume")"
      ;;
    *) return 1 ;;
  esac >/dev/null 2>&1 </dev/null
}

# Plays an event's chosen sound, or its built-in default if that one is missing or broken.
# Sets YO_PLAYED_SOUND to the name that played.
yo_play_event() {
  local chosen_name default_name chosen_file
  case "$1" in
    approval)      chosen_name=$YO_APPROVAL;      default_name=$YO_DEFAULT_APPROVAL ;;
    task_complete) chosen_name=$YO_TASK_COMPLETE; default_name=$YO_DEFAULT_TASK_COMPLETE ;;
    *) return 1 ;;
  esac
  YO_PLAYED_SOUND=$chosen_name
  chosen_file=$(yo_sound_path "$chosen_name") && yo_play "$chosen_file" "$YO_VOLUME" && return 0
  YO_PLAYED_SOUND=$default_name
  yo_play "$YO_BUILTIN_SOUNDS/$default_name.wav" "$YO_VOLUME"
}
