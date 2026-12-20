"""Build one self-contained page from the installed Weylus client."""
from pathlib import Path
import subprocess
import sys
import os

WEB = Path(__file__).resolve().parents[1] / "web"
debug = sys.argv[1] == "--debug"
if debug:
    sys.argv.pop(1)


def asset(name):
    result = subprocess.check_output([*sys.argv[1:], "--print-" + name], text=True)
    if not result.strip():
        raise SystemExit("Empty Weylus asset: " + name)
    return result

def replace_once(source, old, new):
    if source.count(old) != 1:
        raise SystemExit("Unexpected Weylus client format: " + old)
    return source.replace(old, new)

page = asset("index-html")
css = asset("style-css")
js = asset("lib-js")
# Replace only the playback path of the installed client. Fail explicitly
# when the expected Weylus implementation changes.
start = js.index("        // only seek if there is data available")
end = js.index("\n    };\n}\nfunction check_apis()", start)
if "video.currentTime = seek_time;" not in js[start:end]:
    raise SystemExit("Unexpected Weylus seek logic")
js = js[:start] + js[end:]
js = replace_once(js, "let queue = [];", """let queue = [];
    const playback = drawingPlayback(video, () => queue.length);
    let streamURL;""")
js = replace_once(js, "video.src = URL.createObjectURL(mediaSource);", """queue.length = 0;
                    playback.reset();
                    if (streamURL) URL.revokeObjectURL(streamURL);
                    streamURL = URL.createObjectURL(mediaSource);
                    video.src = streamURL;""")
js = replace_once(js, 'mediaSource.addEventListener("sourceopen", (_) => {',
                  """mediaSource.addEventListener("sourceopen", (event) => {
                        if (event.target !== mediaSource || sourceBuffer) return;""")
js = replace_once(js, 'sourceBuffer.addEventListener("updateend", upd_buf);',
                  """sourceBuffer.addEventListener("updateend", (event) => {
                            if (event.target !== sourceBuffer) return;
                            playback.afterAppend(sourceBuffer.buffered);
                            upd_buf();
                        });
                        upd_buf();""")
js = (WEB / "playback.js").read_text() + "\n" + js
if "{{" in css + js or "</script" in js.lower() or "</style" in css.lower():
    raise SystemExit("Cannot safely inline this Weylus version")
page = replace_once(page, '<link rel="stylesheet" href="style.css">', '<style>\n' + css + '\n</style>')
page = replace_once(page, '<script src="lib.js"></script>', '<script>\n' + js + '\n</script>')
# Start once the DOM is available, independently of the window load event.
page = replace_once(page, 'run("{{log_level}}");', '''document.addEventListener("DOMContentLoaded", () => {
            run("{{log_level}}");
            const startWeylus = window.onload;
            window.onload = null;
            startWeylus();
        }, {once:true});''')
page = replace_once(page, '<head>', '<head>\n<!-- usb-draw-inline -->')
tools = (WEB / "drawing-tools.html").read_text()
tools = replace_once(tools, "PANEL_CSS", (WEB / "panel.css").read_text())
page = replace_once(page, "</body>", tools + "</body>")
# Weylus uses a non-linear conversion. Integer range steps round some FPS targets.
page = replace_once(page, 'id="frame_rate" value=', 'id="frame_rate" step="any" value=')
if debug:
    page = replace_once(page, '<head>', '<head>\n' + (WEB / 'weylus-debug.html').read_text())
    page = replace_once(page, '<body>', """<body>
<pre id="usb-status" style="position:fixed;bottom:0;left:0;z-index:2147483647;background:black;color:white;pointer-events:none;white-space:pre-wrap">Waiting for JavaScript</pre>""")
if os.environ.get("SSCREAN_TOKEN"):
    from audio_bridge import controls
    panel = controls(int(os.environ["SSCREAN_AUDIO_PORT"]), os.environ["SSCREAN_TOKEN"])
    page = replace_once(page, "<!-- SOUND_BUTTON -->",
                        '<button id="show-sound" aria-controls="tools-sound" aria-pressed="false">Sound</button>')
    page = replace_once(page, "<!-- SOUND_PANEL -->", '<div id="tools-sound" hidden>' + panel + '</div>')
print(page)
