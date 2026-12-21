---
name: yo
description: Manage yo-nudge-me notification sounds. Use when the user runs /yo with list, set, preview, test, on, off, or volume.
argument-hint: "[list | set <approval|task_complete> <sound> | preview <sound> | test | on | off | volume <0-100>]"
disable-model-invocation: true
allowed-tools: Bash(bash "${CLAUDE_PLUGIN_ROOT:-$CURSOR_PLUGIN_ROOT}/scripts/yo.sh" *)
---

Run exactly this one command with the Bash tool, then show the user its complete output verbatim inside a code block. Do not add commentary, do not run any other command, and do not edit any file.

```
bash "${CLAUDE_PLUGIN_ROOT:-$CURSOR_PLUGIN_ROOT}/scripts/yo.sh" --data "${CLAUDE_PLUGIN_DATA:-$CURSOR_PLUGIN_DATA}" $ARGUMENTS
```

If that path does not exist, run it from this plugin's root (the folder that contains `skills/` and `scripts/`) with the same arguments: `CURSOR_PLUGIN_ROOT="<plugin root>" bash "$CURSOR_PLUGIN_ROOT/scripts/yo.sh" $ARGUMENTS`. Still show the complete output verbatim.

If the command exits non-zero, still show its output verbatim; it already contains the explanation.
