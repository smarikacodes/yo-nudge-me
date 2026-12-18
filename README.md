# yo-nudge-me

A Claude Code and Cursor plugin that plays a Mario sound when the agent needs you, but only if you're not already looking.

I kept giving Claude a task, switching to my browser, and coming back five minutes later to find it had been waiting for my approval the whole time. Now it yells at me instead.

You hear a sound when:

- Claude needs your approval
- Claude finishes a task, or stops because of an API error

## Install

Inside Claude Code, run:

```
/plugin marketplace add smarikacodes/yo-nudge-me
/plugin install yo-nudge-me@yo-nudge-me
```

Then start a new session. You should hear "Yahoo!" once, which means it's working.

## Cursor

The same repo is a Cursor plugin. Mario yells when a shell command or MCP tool is about to run (that is when Cursor asks you to approve it), when a turn finishes or errors, and once when a new chat starts. He stays quiet while Cursor is the app in front. Those permission hooks also run for commands Cursor auto-runs, so you can hear them while you are in another app.

Load this checkout locally, then restart Cursor:

```
ln -sfn "$(pwd)" ~/.cursor/plugins/local/yo-nudge-me
```

`/yo` works the same way. Your sounds and settings are stored in `~/.cursor/plugins/data/yo-nudge-me`.

## Commands

```
/yo list                       show all sounds and your current settings
/yo set approval <sound>       change the "needs approval" sound
/yo set task_complete <sound>  change the "finished" sound
/yo preview <sound>            play a sound
/yo test                       try it: run this, then switch apps within 5 seconds
/yo on | off                   turn sounds on or off
/yo volume <0-100>             set the volume (default 50)
```

The built-in sounds are `letsgo`, `yahoo`, `pipe` and `powerup`.

## Add your own sounds

1. Run `/yo list`. It shows your sounds folder, usually `~/.claude/plugins/data/yo-nudge-me-yo-nudge-me/sounds/`.
2. Put a `.wav` file in that folder, for example `ding.wav`.
3. Run `/yo set approval ding`.

Short clips (under 2 seconds, 16-bit WAV) work best. File names can only use letters, numbers, `-` and `_`.

## When it stays quiet

- **You're already in the app running Claude.** It checks the app, not the exact window or tab. If Claude is in one VS Code window and you're in another, it stays quiet.
- **Claude is still working**, for example waiting for a subagent to finish.
- **Another tool started the session** in the background, so nobody is waiting for it.

If it can't tell whether you're looking, it plays the sound.

## What you need

| OS | Setup |
|---|---|
| macOS | Nothing to install. |
| Windows | [Git for Windows](https://git-scm.com/download/win). Without it, no sounds play. |
| Linux | One of `paplay`, `pw-play`, `ffplay` or `aplay` to play sounds. Install `xdotool` too, or sounds will play even when you're looking. On Wayland they always play. |

## Troubleshooting

**I don't hear anything**

Run `/yo test` and switch to another app within 5 seconds. It will tell you what happened.

**It plays even when I'm looking at Claude**

- **VS Code on macOS:** go to System Settings → Privacy & Security → Automation → Visual Studio Code and turn on System Events. The plugin needs this to see which app you're using.
- **tmux, screen or zellij:** the plugin can't tell which terminal app they're in, so it always plays.
- **Windows Terminal:** open Windows Terminal first and start Claude there, instead of opening PowerShell or cmd directly.

**It plays more than once for one task**

You probably have another `Stop` hook that makes Claude keep going. You'll hear a sound each time Claude stops.

**The volume setting doesn't work**

Some basic players always play at full volume: `aplay` on Linux, and the backup player on Windows. `/yo volume 0` still silences them.

**`/yo` says "Could not write"**

If you use Claude Code's Bash sandbox, allow it to write to `~/.claude/plugins/data/yo-nudge-me-yo-nudge-me`.

## License

The code is MIT licensed. The sound files are not covered by that license.
