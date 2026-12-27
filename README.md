# Launchd Manager

A small native macOS app for your own launchd background services (the plists in
`~/Library/LaunchAgents`). It lives in the menu bar and also opens as a window.

- Lists agents and their state, the TCP ports they listen on, PID, last exit code, command and schedule.
- Starts, stops and restarts them.
- Adds a script or program as a new service.
- Shows recent log output, and opens logs and plists in Finder.

Swift and SwiftUI, no third-party dependencies. Needs macOS 14 and Xcode (Swift 6).

## Build and run

```bash
./scripts/build-app.sh
```

```bash
open "build/Launchd Manager.app"
```

Point at a service for quick actions, or click it for details, labelled buttons and its log.
Right-click a web app to open it in your browser.
Other apps' agents are folded away under "Other apps".

Close the window with Escape, Command-W or "Close Window" in the "…" menu, and drag its background
to move it.

The app has no Dock icon. If its menu bar icon is hidden, open the app again to show the window.
To start it with your Mac, turn on "Open at Login" in the "…" menu. Only the menu bar icon appears then.
The app is signed only for this Mac.

## Adding a service

Click "+" in the header, drop a file on the window, or use Open With on a script in Finder. Works with `.command`,
`.sh`, `.py` and other scripts, and with command-line programs. The app writes
`~/Library/LaunchAgents/local.<name>.plist` and starts it.

- The service runs the original file, so keep it where it is. Edits apply at the next restart.
- macOS usually blocks background services from reading files on the Desktop, in Documents, Downloads
  or iCloud Drive, and on external drives. The app warns you when you pick a file there.
- **Keep running** starts it again after a crash, but not when it finishes normally.
- There is no Terminal window, so scripts that ask for input will not work.
- It runs in the file's own folder, with the `PATH` your shell had when you added it.
- Output goes to `~/Library/Logs/<name>.log`.
- The app never replaces an existing service.

To remove one, open its details and click the trash icon. This stops the service and moves its plist
to the Trash. The script and its log stay. Only `local.*` services can be removed.

## Tests

```bash
swift test
```

This also tests start, stop and restart in the real launchd, using throwaway agents that are
removed afterwards. It does not touch your own services:

```bash
LAUNCHD_INTEGRATION=1 swift test
```

## States

| State | Meaning |
| --- | --- |
| Running | The process is up. |
| Waiting | The start script is still running and has not reached its `exec` yet, for example because a port is busy. |
| Idle | Loaded and healthy, with nothing to run right now. Normal for interval jobs. |
| Failed | The last run ended with an error code or a signal, and the job is not running now. |
| Stopped | Not loaded in launchd. |
| Empty plist | The file has no `Label`, so launchd cannot load it. |

"Waiting" is only recognised for agents of the form `zsh -c "…; exec program"`.

## Good to know

- **Stop** unloads the service (`launchctl bootout`), so KeepAlive cannot bring it back. launchd
  loads the agent again at your next login.
- **Restart** (`launchctl kickstart -k`) uses the settings launchd already has. After editing a
  plist, use Stop and then Start. launchd can wait about 10 seconds before it runs a job again.
- Agents are yours if their label starts with `local.`. All others are read-only until you turn on
  "Allow changes", which resets when the app quits.
- The app only uses your own `gui/<uid>` domain: no sudo, no system daemons.
- `launchctl print` is not a stable format. If a macOS update changes it, the app shows "Unknown"
  when it cannot find a state. The parser is in `Sources/LaunchdCore/ServiceInfo.swift`.

## App icon

`scripts/AppIcon.icns` is drawn by code. After changing it, run `swift scripts/make-icon.swift`.

## Possible next steps

Editing services in the app.
