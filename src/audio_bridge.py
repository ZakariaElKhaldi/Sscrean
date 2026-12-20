"""USB audio companion. Only keep PipeWire streams open on explicit request."""
import argparse
import fcntl
from contextlib import ExitStack
import os
from pathlib import Path
import signal
import subprocess
import sys
import tempfile

import gi
gi.require_version("Soup", "3.0")
from gi.repository import GLib, Soup

ROOT = Path(__file__).resolve().parents[1] / "web"
RATE = 48000
# Stereo, signed 16-bit, 10 ms per packet.
PACKET = RATE // 100 * 4


def controls(port, token):
    html = (ROOT / "audio.html").read_text()
    worklet = (ROOT / "audio-worklet.js").read_text()
    return (html.replace("AUDIO_WORKLET_CODE", worklet)
            .replace("AUDIO_ENDPOINT", f"ws://127.0.0.1:{port}/{token}"))


def load(stack, module, *args):
    number = subprocess.check_output(["pactl", "load-module", module, *args],
                                     text=True, timeout=5).strip()
    if not number.isdigit():
        raise RuntimeError("PipeWire did not return a module ID")
    stack.callback(subprocess.run, ["pactl", "unload-module", number], timeout=5)


def terminate(process):
    if process.poll() is None:
        process.kill()
    process.wait()
    process.stdout.close()


class Audio:
    def __init__(self):
        self.active = {}

    def stop(self, key, socket):
        if self.active.get(key, (None,))[0] is socket:
            _, stack = self.active.pop(key)
            stack.close()
            print(f"{key} off", flush=True)

    def connect(self, server, message, path, socket, *_):
        mode = path.rsplit("/", 1)[-1]
        key = "mic" if mode == "mic" else "playback"
        if key in self.active or mode not in ("mic", "mirror", "private"):
            socket.close(1008, "Audio already active or invalid mode")
            return
        socket.set_max_incoming_payload_size(4096)
        socket.set_keepalive_interval(5)
        socket.set_keepalive_pong_timeout(5)
        stack = ExitStack()
        self.active[key] = (socket, stack)
        socket.connect("closed", lambda ws: self.stop(key, ws))
        try:
            if mode == "mic":
                self.microphone(socket, stack)
            else:
                self.playback(socket, stack, mode)
            socket.send_text("ready")
            print(f"{mode} on", flush=True)
        except (OSError, RuntimeError, subprocess.SubprocessError, GLib.Error) as exc:
            print(f"Audio startup failed: {exc}", file=sys.stderr)
            self.stop(key, socket)
            socket.close(1011, "Check PipeWire in the laptop terminal")

    def microphone(self, socket, stack):
        folder = stack.enter_context(tempfile.TemporaryDirectory(prefix="sscrean-"))
        fifo = str(Path(folder) / "mic")
        load(stack, "module-pipe-source", "file=" + fifo, "source_name=sscrean_mic",
             "source_properties=device.description=Sscrean_Mic",
             "format=s16le", "rate=48000", "channels=1", "channel_map=mono")
        fd = os.open(fifo, os.O_WRONLY | os.O_NONBLOCK)
        stack.callback(os.close, fd)
        # Limit stale speech if the application pauses consumption.
        fcntl.fcntl(fd, fcntl.F_SETPIPE_SZ, 4096)

        def receive(ws, kind, message):
            if self.active.get("mic", (None,))[0] is not ws:
                return
            if kind != Soup.WebsocketDataType.BINARY or message.get_size() != PACKET // 2:
                ws.close(1008, "Invalid mic packet")
                return
            try:
                os.write(fd, message.get_data())
            except BlockingIOError:
                pass  # No consumer. Never block desktop playback.
            except OSError:
                ws.close(1011, "Mic disconnected")
        socket.connect("message", receive)

    def playback(self, socket, stack, mode):
        source = "@DEFAULT_MONITOR@"
        if mode == "private":
            name = f"sscrean_{os.getpid()}"
            load(stack, "module-null-sink", "sink_name=" + name,
                 "sink_properties=device.description=Sscrean_USB", "channels=2", "rate=48000")
            source = name + ".monitor"
        process = subprocess.Popen(["parec", "--raw", "--device=" + source,
                                    "--client-name=Sscrean", "--format=s16le",
                                    "--channels=2", "--rate=48000", "--latency-msec=20",
                                    "--process-time-msec=10"], stdout=subprocess.PIPE)
        stack.callback(terminate, process)
        fd = process.stdout.fileno()
        os.set_blocking(fd, False)
        pending = bytearray()
        in_flight = 0

        def ack(ws, kind, message):
            nonlocal in_flight
            if kind == Soup.WebsocketDataType.TEXT and message.get_data() == b"ack":
                in_flight = max(0, in_flight - 1)

        watch = None
        def pump(_, condition):
            nonlocal watch
            nonlocal in_flight
            try:
                chunk = os.read(fd, 65536)
            except BlockingIOError:
                return True
            if not chunk:
                watch = None
                if socket.get_state() == Soup.WebsocketState.OPEN:
                    socket.close(1011, "PC playback capture stopped")
                return False
            pending.extend(chunk)
            while len(pending) >= PACKET:
                if in_flight < 8 and socket.get_state() == Soup.WebsocketState.OPEN:
                    socket.send_message(Soup.WebsocketDataType.BINARY,
                                        GLib.Bytes.new(bytes(pending[:PACKET])))
                    in_flight += 1
                del pending[:PACKET]
            return True

        socket.connect("message", ack)
        watch = GLib.io_add_watch(fd, GLib.PRIORITY_DEFAULT,
                                  GLib.IO_IN | GLib.IO_HUP | GLib.IO_ERR, pump)
        stack.callback(lambda: watch is not None and GLib.source_remove(watch))

    def close(self):
        for key, (socket, _) in list(self.active.items()):
            self.stop(key, socket)
            socket.close(1001, "Session ended")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("port", type=int)
    parser.add_argument("page_port", type=int)
    parser.add_argument("ready", type=Path)
    args = parser.parse_args()
    token = os.environ["SSCREAN_TOKEN"]
    bridge = Audio()
    server = Soup.Server()
    origin = f"http://127.0.0.1:{args.page_port}"
    if args.port == args.page_port:
        page = ('<!doctype html><meta charset="utf-8"><meta name="viewport" '
                'content="width=device-width,initial-scale=1"><title>Sscrean USB audio</title>'
                '<body style="background:#101a27;color:white;font:16px system-ui;margin:6vw">'
                '<h1>Sscrean · USB audio</h1>' + controls(args.port, token)).encode()

        def serve(_, message, path, query, *unused):
            if path != "/listen/" + token or message.get_method() != "GET":
                message.set_status(404, None)
                return
            message.get_response_headers().replace("Cache-Control", "no-store")
            message.get_response_headers().replace("Referrer-Policy", "no-referrer")
            message.set_status(200, None)
            message.set_response("text/html; charset=utf-8", Soup.MemoryUse.COPY, page)
        server.add_handler("/listen", serve)
    for mode in ("mic", "mirror", "private"):
        server.add_websocket_handler(f"/{token}/{mode}", origin, None, bridge.connect)
    server.listen_local(args.port, Soup.ServerListenOptions.IPV4_ONLY)
    loop = GLib.MainLoop()
    for sig in (signal.SIGINT, signal.SIGTERM):
        GLib.unix_signal_add(GLib.PRIORITY_DEFAULT, sig, loop.quit)
    args.ready.touch()
    try:
        loop.run()
    finally:
        bridge.close()
        server.disconnect()


if __name__ == "__main__":
    main()
