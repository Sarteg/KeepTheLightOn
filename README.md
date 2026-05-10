# KeepTheLightOn

I often run long-running apps on my MacBook, or use remote Citrix sessions etc. I got lazy typing in `caffeinate` or turning off the screen-idling in System Settings, so I built this to wrap `caffeinate` as a menu bar app.

While you are working the idle timer resets, and caffeinate stays active. If you are away for **x** minutes (configurable), it will exit caffeinate and let the screen and the rest go to sleep normally.

## Features

- Lives in the macOS menu bar — no Dock icon, no clutter
- Wraps `/usr/bin/caffeinate` with a configurable idle-timeout
- Idle threshold configurable: 1 h / 2 h / 3 h / 5 h / 8 h
- Toggle individual caffeinate flags: Display, Idle, Disk, System (AC only)
- Animated lightbulb icon: lit when awake, timer when counting down, dim when off
- Enable/Disable without quitting
- Cleans up orphaned `caffeinate` processes on launch
- Optionally launch at login via a LaunchAgent

## Requirements

- macOS 13 Ventura or later
- Apple Silicon or Intel Mac

## Install (pre-built)

1. Download `Klo.app.zip` from the [Releases](../../releases) page.
2. Unzip and move `Klo.app` to `/Applications`.
3. Remove the quarantine flag if macOS blocks it:
   ```sh
   xattr -rd com.apple.quarantine /Applications/Klo.app
   ```
4. Open it. Look for the lightbulb in your menu bar.

## Build from source

```sh
git clone https://github.com/Sarteg/KeepTheLightOn.git
cd KeepTheLightOn
make build        # builds Klo.app in the project root
make install      # copies to /Applications
make install-login  # also registers a login LaunchAgent
```

## How it works

Every 30 seconds, Klo reads the system idle time via IOKit. If the idle time is below your chosen threshold, it ensures `caffeinate` is running. The moment you have been away longer than the threshold, it terminates `caffeinate` and the normal display/sleep settings take over. The lightbulb icon in the menu bar flickers when the state transitions so you always know what's happening.

## License

MIT
