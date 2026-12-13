# Plain Notch

A quiet MacBook notch for people who code with AI agents. The logo tells you whether an agent is running. The number
tells you how much of your 5-hour Claude limit is used.

**Click the notch to see your sessions, then click a session to jump to it.** If it runs in Claude's VS Code extension,
its own tab opens. Moving the pointer over the notch does nothing.

**Each Claude session goes by its conversation title, not its folder name.** Five sessions in one project? You can tell
which is which. Rename a session in Claude and the notch uses your name.

```bash
npx github:Loligrame/plain-notch
```

![The closed notch at rest, waiting for you, working, and nearly out of quota](docs/closed.png)

Plain Notch is a fork of **[Nosy Notch](https://github.com/ddkbs/nosynotch) by David Kubus**, who wrote nearly all of
this code. If you want Nosy the mascot, the animations and a list that opens on hover, use the original.

## What it shows

| Logo | Meaning |
|---|---|
| Green, still | Nothing is running |
| Agent's colour, moving | An agent is working (orange for Claude, blue for Codex, silver for Cursor) |
| Amber | An agent is waiting for you |
| Red | A session stopped on an error |

The number turns red from 85 %. It fades when it is more than 15 minutes old.

## What a click does

| Click | What happens |
|---|---|
| The notch | Opens the list: your sessions, the 5-hour and weekly limits, and when each one resets |
| A session in Claude's VS Code extension | Opens that session's tab |
| A session in a terminal or another app | Brings that app to the front |
| Allow or Deny on a permission request | Answers the agent without leaving what you are doing |

Move the pointer away and the list closes. You can also write a reply in the notch. It is typed into the terminal for
you; for a VS Code tab it is copied, and you paste it.

![The open list: two sessions in one folder, each with its own title, and both limits with their reset times](docs/open.png)

The notch opens on its own when there is news: a finished task, a permission request, an error, or a usage limit that has
reset. Charging, headphones, the end of the focus timer, a meeting
that starts and a file you drag towards it open it too. You start the timer yourself; the others have a switch in the
settings.

## What changed from Nosy Notch

- The list opens on a click, not on hover.
- The closed notch shows your 5-hour usage. It replaces the clock and the album cover. A running focus timer takes its
  place while no agent works.
- A click on a VS Code session opens its tab, not just VS Code.
- A Claude session shows its conversation title instead of its folder name. Until Claude has written a title, and for
  Codex and Cursor, you see the folder.
- A permission request shows the command itself, not the agent's description of it.
- Reset times are always visible in the open list.
- The mascot, its levels and the confetti are gone.
- It has its own port, hooks and settings, so it can be installed next to Nosy Notch.

## Install

You need macOS 14 or later, [Node.js](https://nodejs.org) 18 or later, and a MacBook with a notch to see the usage when
nothing is running.

```bash
npx github:Loligrame/plain-notch
```

This installs the app in `~/.plainnotch/`, adds hooks to the agents it finds and starts the app. It backs up each
settings file before the first change. Restart the Claude Code sessions that are already open. Codex asks you to trust
the new hooks once (`/hooks` in the CLI).

```bash
npx github:Loligrame/plain-notch status      # what is installed and running
npx github:Loligrame/plain-notch autostart   # start at login
npx github:Loligrame/plain-notch uninstall   # remove the app, the hooks and autostart
```

Coming from Nosy Notch? Run `npx nosynotch uninstall` before you install Plain Notch. If you remove it afterwards, a
status line of your own can get lost.

The app is not signed with an Apple Developer ID.

## Works with

| | Live status | Allow / deny | Usage in the closed notch | Usage in the open list |
|---|:---:|:---:|:---:|:---:|
| **Claude Code** | yes | yes | yes, Pro and Max | yes |
| **Codex** | yes | yes | no | yes |
| **Cursor** | yes | yes, outside its sandbox | no | no |

**Known limit:** Claude Code only shares its usage through the status line of the terminal. If you only use the VS Code
extension or the desktop app, the number may be missing or old.

## Privacy

The hooks talk to `127.0.0.1` only. The app has no analytics. Its only network requests fetch album covers, from Spotify
and from Apple's iTunes Search, when the music player is on.

## Build and test

```bash
swift test
node --test Tests/*.test.js
./scripts/build-app.sh --open
```

## Licence

MIT, like the original. Copyright David Kubus for Nosy Notch, Loligrame for the changes.

Not affiliated with Anthropic, OpenAI or Anysphere.
