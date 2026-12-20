# Sscrean

Use an Android phone or tablet as a wired drawing surface, PC audio receiver or microphone. Designed for Arch Linux with Hyprland, PipeWire and Weylus Community Edition. The USB link uses ADB and requires no Wi-Fi.

## Start here

1. On Arch, run `./sscrean install` from this folder. Drawing requires Flathub, PipeWire and a working Hyprland screen-sharing portal. For audio, make sure pipewire-pulse is running.
2. Enable USB debugging, connect one Android device with a data cable, unlock it and authorize the computer.
3. Run `./sscrean` in a terminal. Select drawing, audio controls, hardware encoding or diagnostics in the desktop chooser. The mic and listening remain off until you enable them on Android.
4. Select the display or drawing window if prompted. Open **Draw** in the lower corner of the Android page. Choose **Video** for playback controls or **Sound** for audio.
5. Leave the terminal open. Replug the same device within 90 seconds to restore the USB route. Press Ctrl+C to end the session.

| Command | Purpose |
| --- | --- |
| `./sscrean start` | Drawing with sound controls |
| `./sscrean draw` | Drawing without starting the audio service |
| `./sscrean audio` | Sound and microphone only, without screen capture or uinput |
| `./sscrean doctor` | Inspect USB, installed tools, services and latest diagnostics |
| `./sscrean browser PORT` | Try another browser on an active drawing port |
| `./sscrean test` | Run automated tests with Node.js and the installed Weylus assets |

Use `--debug` and `--vaapi` with **start** or **draw**. Diagnostics appear under `$XDG_STATE_HOME/sscrean` (default `~/.local/state/sscrean`). Debug terminal output can contain browser headers. VA-API is a request to try hardware encoding. Check its effect with the same canvas and settings.

## Compatibility and testing

The client builder reads assets from the locally installed Weylus Community Edition Flatpak. The tested build is 2026.5.22. A changed upstream template can require updating the builder. Tests exercise generated JavaScript, audio pipes and simulated USB recovery. Before relying on a new setup, check display orientation, pen pressure, mic shutdown, speaker routing, reconnect and Ctrl+C cleanup on the actual devices.

## Drawing controls

Tap **Draw** in the lower corner. The counter shows displayed FPS when the browser supports video frame callbacks. Otherwise it falls back to the Weylus receive counter. Use the Video tab to toggle streaming, low latency, aspect ratio and the FPS counter. The rate selector sets a target. Actual performance depends on capture, encoding, transfer and decoding.

- Use **Fit canvas** to preserve proportions. Use **Fullscreen** to hide browser chrome when supported.
- On the S7+, enable **Pen only** to block mouse and finger input on the canvas. Finger taps still operate the menu. Turning this off enables all three input types. Leave it off on the A54. Use the Touch, Stylus and Mouse buttons to change individual inputs.
- With the panel open, move the pen over the canvas to inspect browser pressure and tilt. Verify pressure in your drawing application with a pressure-sensitive brush.
- **Undo** and **Redo** send Ctrl+Z and Ctrl+Shift+Z to the focused Linux application. Focus the drawing app first.
- **Keep awake** requests a browser screen wake lock for this page. Browser and power settings can deny it.
- **All settings** opens Weylus controls for capture, resolution, lower latency, minimum pressure, left-handed layout and input. Weylus saves preferences per browser and port.
- **Reconnect** reloads the page. It can interrupt an active stroke.

Weylus listens on laptop loopback. Use a trusted phone and computer. The launcher can request sudo to temporarily give your account system-wide input injection access through uinput. Stop it normally to release that access.

## Checking playback delay

Use `./sscrean draw --debug` and keep the drawing moving for at least 15 seconds. The Draw menu updates every two seconds. Debug mode records the first 60 sample windows in the local status log. Keep the source, resolution and FPS target unchanged when comparing runs.

- Buffer median and p95 measure the distance between displayed media timestamps and the end of appended video. This includes the duration of the displayed frame. It excludes capture, encoding, USB transit and time waiting to be appended.
- Peak queue counts compressed chunks waiting to be appended. A chunk may contain part of a frame or several frames.
- Seeks counts playback corrections within the sample. Lower Latency in Weylus settings selects the tighter catch-up threshold. Neither mode changes the resolution.
- Missing frame callbacks give no delay estimate. Zero displayed FPS can also mean the source is idle.

The playback test replays synthetic browser events against both the installed and updated JavaScript. Its seek counts are regression checks, not device benchmarks.

## PC audio and Android microphone over USB

Start with one unlocked, USB-authorized phone or tablet. Connect Bluetooth earbuds to **Android** and choose them in Android's media output picker. Keep Bluetooth on. The PC-to-Android link uses USB and needs no Wi-Fi.

- Run `./sscrean audio` to listen and use the mic without Weylus, screen capture or uinput.
- Run `./sscrean start` to add audio controls inside **Draw**. Combine with `--debug` or `--vaapi` if wanted.
- **Listen to PC** mirrors the current Linux default output. Select it again after changing PC outputs. Laptop speakers stay active. The volume slider adjusts the Android stream only.
- For earbud-only playback, select **Separate Sscrean USB output**, tap **Listen to PC**, then route your Linux app to **Sscrean_USB** using your audio mixer. To send all apps there, select it as the default output and check already-playing apps. Linux may move apps back to speakers on disconnect.
- Tap **Enable microphone**, allow the browser to use the microphone, and select **Sscrean_Mic** in the Linux app. The input appears while active. Use headphones to avoid echo. Android chooses the actual microphone and may switch Bluetooth profiles when recording. Earbud mic selection and simultaneous stereo quality depend on the device.
- Stop the mic from the page or hide the tab. Closing the page stops both routes. Keep the browser in the foreground for reliable playback. After replugging, tap the controls again. Ctrl+C ends the session and removes temporary audio modules.

The audio service listens on IPv4 loopback with a per-session URL. Use only trusted devices and keep the session URL private. It uses 48 kHz stereo PCM playback and mono mic audio in 10 ms packets. Packet duration is not a latency measurement. Bluetooth adds its own buffering. No audio is written to disk by Sscrean.

Requires a Linux PipeWire session with pipewire-pulse, pactl, parec, Python GObject and libsoup 3.6 or newer. On Arch the additional client packages are `libpulse python-gobject libsoup3`. The browser needs AudioWorklet, 48 kHz Web Audio and microphone permission for recording.
