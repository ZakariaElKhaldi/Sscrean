# Sscrean

USB drawing on Hyprland

Run `./usb-draw.sh` with one authorized Android USB device connected. Keep the terminal open and select the laptop display or drawing window in Weylus. Ctrl+C ends the session. Replug the same device within 90 seconds to restore the USB route and reopen the page.

## Drawing controls

Tap **Draw** in the lower corner. The counter shows displayed FPS when the browser supports video frame callbacks. Otherwise it falls back to the Weylus receive counter. The rate selector sets a target. Actual performance depends on capture, encoding, transfer and decoding.

- Use **Fit canvas** to preserve proportions. Use **Fullscreen** to hide browser chrome when supported.
- On the S7+, enable **Pen only** to block mouse and finger input on the canvas. Finger taps still operate the menu. Turning this off enables all three input types. Leave it off on the A54.
- With the panel open, move the pen over the canvas to inspect browser pressure and tilt. Verify pressure in your drawing application with a pressure-sensitive brush.
- **Undo** and **Redo** send Ctrl+Z and Ctrl+Shift+Z to the focused Linux application. Focus the drawing app first.
- **Keep awake** requests a browser screen wake lock for this page. Browser and power settings can deny it.
- **All settings** opens Weylus controls for capture, resolution, lower latency, minimum pressure, left-handed layout and input. Weylus saves preferences per browser and port.
- **Reconnect** reloads the page. It can interrupt an active stroke.

## Launcher options

- `--check` shows USB devices, services, input access and recent diagnostics.
- `--debug` adds a startup overlay and a local usb-status log. Debug terminal output can include browser request headers.
- `--vaapi` asks Weylus to try hardware encoding. Compare with the default using the same canvas and settings. Hardware availability and latency are unverified.
- `--browser PORT` tries another installed browser on a running session.
- `--install` installs dependencies on Arch Linux.

Weylus listens on laptop loopback. Use a trusted phone and computer. The launcher can request sudo to temporarily give your account system-wide input injection access through uinput. Stop it normally to release that access.

Run `bash tests/run.sh` with Node.js and the Weylus Flatpak installed to check generated controls and simulated USB recovery. This does not measure latency or test physical pen input.

## Checking playback delay

Use `./usb-draw.sh --debug` and keep the drawing moving for at least 15 seconds. The Draw menu updates every two seconds. Debug mode records the first 60 sample windows in the local status log. Keep the source, resolution and FPS target unchanged when comparing runs.

- Buffer median and p95 measure the distance between displayed media timestamps and the end of appended video. This includes the duration of the displayed frame. It excludes capture, encoding, USB transit and time waiting to be appended.
- Peak queue counts compressed chunks waiting to be appended. A chunk may contain part of a frame or several frames.
- Seeks counts playback corrections within the sample. Lower Latency in Weylus settings selects the tighter catch-up threshold. Neither mode changes the resolution.
- Missing frame callbacks give no delay estimate. Zero displayed FPS can also mean the source is idle.

The playback test replays synthetic browser events against both the installed and updated JavaScript. Its seek counts are regression checks, not device benchmarks.
