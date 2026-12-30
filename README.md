# BellPerch · 栖铃

**English** · [简体中文](README.zh-CN.md)

<img src="Assets/BellPerch.svg" alt="The BellPerch icon, a cream-colored bird with clock hands on its wing" width="128" height="128">

BellPerch is a lightweight native macOS timer built with Swift. Start a countdown or set a reminder for a specific time today. When time is up, an always-on-top alert appears in the middle of the screen and can stay in the lower-right corner until you dismiss it.

## Build and run

You need **macOS 13 or later** and the **Xcode Command Line Tools**. Run `xcode-select --install` if you need to install the tools. Clone the repository, then build and launch the app.

```sh
git clone https://github.com/LingFeng-Lu/bellPerch.git
cd bellPerch
./build.command
open BellPerch.app
```

The build creates a locally signed app for your Mac's architecture. BellPerch currently uses a Chinese interface.

BellPerch runs one timer at a time. You can close the main window while the timer runs and reopen it from the Dock to check or cancel the timer. Open Settings (设置…) from the gear button, the Dock context menu, or the app menu. The keyboard shortcut is <kbd>⌘</kbd> + <kbd>,</kbd>. macOS asks for permission when BellPerch first requests access to system notifications.

## Timers from the command line

In **Settings → Command-line tools** (设置 → 命令行工具), click **Install** (安装) to link `bellPerch` into `~/.local/bin`. If needed, run `export PATH="$HOME/.local/bin:$PATH"` in your shell. Scripts can also call `"$HOME/.local/bin/bellPerch"` directly. The same settings section lets you remove the link or repair it after moving the app.

```sh
bellPerch --start 00:25:00
bellPerch --start --f 1h30m
bellPerch --start --f "2030-06-01 15:30:00"
bellPerch --stop
```

- Use `HH:MM:SS` for a duration, or combine units as in `25m`, `90s`, or `1h30m15s`. Durations range from one second to 9999 hours, 59 minutes, and 59 seconds.
- A date and time use the Mac’s local time zone and can fall on a future day. Seconds are optional. The deadline must be at least 30 seconds away when the app processes the request.
- An active timer or undismissed alert blocks a new timer. With `--f`, BellPerch validates the new time before replacing the existing timer or alert. `--stop` cancels a timer or dismisses an alert and also succeeds when idle.

The CLI sends one request over a local Unix domain socket for the current user, launching BellPerch in the background if needed. It exits as soon as the app replies. The desktop app handles the countdown and expiry actions. Success goes to stdout and errors to stderr. Exit codes are `0` for success, `1` for an unconfirmed result, `2` for invalid arguments or time, and `3` for an existing timer or alert.

## How reminders work

- Choose **Countdown** (倒计时) or **Time today** (指定时刻). For example, set a 25-minute countdown or a reminder for 15:30.
- By default, a small overlay appears for the final minute and shows the time remaining. It updates every second and lets clicks pass through to the app beneath it.
- When time is up, the alert appears in the center of the screen. Click anywhere on it to dismiss it. After the configured hold time, the alert moves to the lower-right corner or closes automatically, depending on your settings.
- The corner alert shows the original deadline and how long ago it passed. Click anywhere on the alert to dismiss it.
- If your Mac is asleep at the deadline, BellPerch shows the alert silently when the desktop becomes visible again. The hold time starts when the alert appears. Elapsed time is measured from the original deadline.
- BellPerch saves the active timer and any undismissed reminder locally. If you quit the app, it restores the timer or shows the missed reminder silently the next time you open it.

## Settings

Settings are saved on your Mac. Under **Countdown shortcuts** (倒计时快捷选择), add, edit, or remove up to five presets in minutes. Clicking a shortcut fills in the duration. Click **Start countdown** (开始倒计时) to begin.

| Setting | Default |
| --- | --- |
| Menu bar icon and countdown | Off. When enabled, the icon stays in the menu bar and shows the remaining time while a timer runs, independently of the overlay. Click it to open BellPerch, cancel a timer, or open Settings. |
| Show the countdown overlay | Final minute by default. Show it from the start, show it for the last 1, 2, 3, or 5 minutes, or turn it off. Changes apply to the current timer. |
| Countdown overlay position | Lower right. Choose any of the four corners. |
| Run a local script at expiry | Off |
| Send a system notification | On |
| Play a reminder sound | Off |
| Reminder sound | Soft bell |
| Time the alert stays centered | 5 seconds. Choose 2, 3, 5, 8, 10, or 15 seconds. |
| Keep the reminder in the lower-right corner | On |

With reminder sounds enabled, choose and preview **Soft bell**, **Glass tap**, **Pluck**, **Electronic cue**, or a custom audio file. Custom files can be WAV, AIFF (`.aif` or `.aiff`), MP3, M4A, CAF, or AAC, depending on what macOS can decode. BellPerch saves the original file path and uses Soft bell if the file is moved or cannot be read.

Reminder sounds play when a timer expires while the desktop is available. System notifications and restored alerts are silent.

## Run a script at expiry

In Settings, choose a local file and turn on **Run a local script at expiry** (到点执行本地脚本). Executable scripts use the interpreter in their shebang. Readable `.sh`, `.zsh`, and `.command` files can run with the system `zsh`. The script runs from its own folder, and Settings shows the most recent result.

BellPerch launches the interpreter from the app's main thread when the expiry alert first appears. If the timer expires during sleep, the script runs when the desktop becomes visible again. Moving, dismissing, or restoring an alert that has already appeared leaves the script run count unchanged.

## License

The source code and original app icon use the [BSD 3-Clause license](LICENSE). The bundled sounds are by Kenney and use CC0 1.0. [Sound credits and source files](Assets/Sounds/NOTICE.md)
