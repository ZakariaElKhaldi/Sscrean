from pathlib import Path
from unittest.mock import patch
import os
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "src"))
from audio_bridge import Audio, GLib, Soup, PACKET, controls


class Socket:
    def __init__(self):
        self.handlers = {}
        self.output = []

    def set_keepalive_interval(self, value): pass
    def set_keepalive_pong_timeout(self, value): pass
    def set_max_incoming_payload_size(self, value): pass
    def get_state(self): return Soup.WebsocketState.OPEN
    def connect(self, signal, handler): self.handlers[signal] = handler
    def send_text(self, data): self.output.append(data)
    def send_message(self, kind, data): self.output.append(data.get_data())
    def close(self, code, message):
        if "closed" in self.handlers:
            self.handlers["closed"](self)


class Capture:
    def __init__(self):
        fd, self.writer = os.pipe()
        self.stdout = os.fdopen(fd, "rb")
    def wait(self): os.close(self.writer)
    def poll(self): return 0


def fake_module(stack, module, *args):
    if module == "module-pipe-source":
        fifo = args[0].split("=", 1)[1]
        os.mkfifo(fifo)
        fake_module.reader = os.open(fifo, os.O_RDONLY | os.O_NONBLOCK)
        stack.callback(os.close, fake_module.reader)


with patch("audio_bridge.load", fake_module), patch("subprocess.Popen", return_value=Capture()) as spawn:
    bridge = Audio()
    play, mic = Socket(), Socket()
    bridge.connect(None, None, "/session/mirror", play)
    assert "--device=@DEFAULT_MONITOR@" in spawn.call_args.args[0]
    bridge.connect(None, None, "/session/mic", mic)
    assert play.output == mic.output == ["ready"]
    samples = bytes(range(240)) * 4
    mic.handlers["message"](mic, Soup.WebsocketDataType.BINARY, GLib.Bytes.new(samples))
    assert os.read(fake_module.reader, 1024) == samples
    audio = samples * 2
    assert len(audio) == PACKET
    for i in range(10):
        os.write(spawn.return_value.writer, audio)
        GLib.MainContext.default().iteration(False)
    assert play.output == ["ready"] + [audio] * 8
    play.handlers["message"](play, Soup.WebsocketDataType.TEXT, GLib.Bytes.new(b"ack"))
    os.write(spawn.return_value.writer, audio)
    GLib.MainContext.default().iteration(False)
    assert len(play.output) == 10
    mic.close(1000, "")
    assert set(bridge.active) == {"playback"}
    bridge.close()
    assert not bridge.active and spawn.return_value.stdout.closed
html = controls(11111, "sample")
assert "ws://127.0.0.1:11111/sample/" in html and "registerProcessor" in html
print("Audio routes, FIFO, backpressure and cleanup passed")
