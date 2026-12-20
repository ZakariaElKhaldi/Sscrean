// Called after MSE commits a chunk. Keep compressed frames in order, since
// later H.264 frames can depend on earlier ones.
function drawingPlayback(video, pending) {
    let lastSeek = -Infinity, seeks = 0, peakQueue = 0;
    let lastPresented, lastTime, displayed = 0, delays = [], started = performance.now();
    function reset() {
        video.playbackRate = 1;
        lastSeek = -Infinity;
        lastPresented = lastTime = undefined;
        seeks = displayed = peakQueue = 0;
        delays = [];
        started = performance.now();
    }
    function afterAppend(ranges) {
        peakQueue = Math.max(peakQueue, pending());
        if (!ranges.length || video.seeking || document.hidden || video.readyState < 1) return;
        const i = ranges.length - 1, end = ranges.end(i);
        if (!Number.isFinite(end)) return;
        const fps = frame_rate_scale(settings.frame_rate_input.valueAsNumber);
        const frame = 1 / (fps > 0 ? fps : 30);
        const lag = end - video.currentTime;
        const now = performance.now();
        const fast = settings.check_aggressive_seek.checked;
        // The endpoint is exclusive. Land inside the last frame, never on the
        // empty boundary. Space out seeks so a slow decoder can make progress.
        const limit = fast ? 3 * frame : Math.max(0.25, 6 * frame);
        let rate = 1;
        if (lag > limit && now - lastSeek >= 250) {
            const target = Math.max(ranges.start(i), end - frame * 0.75);
            if (target > video.currentTime) {
                video.currentTime = target;
                lastSeek = now;
                seeks++;
            }
        } else if (fast && lag > 2 * frame) {
            rate = 1.1;
        }
        if (video.playbackRate !== rate) video.playbackRate = rate;
    }
    function presented(now, info) {
        if (!document.hidden) {
            displayed += lastPresented === undefined ? 1 : Math.max(0, info.presentedFrames - lastPresented);
            lastPresented = info.presentedFrames;
            lastTime = info.mediaTime;
            const ranges = video.buffered;
            if (ranges.length) {
                const ms = (ranges.end(ranges.length - 1) - lastTime) * 1000;
                if (Number.isFinite(ms) && ms >= 0) delays.push(ms);
            }
        }
        video.requestVideoFrameCallback(presented);
    }
    if (video.requestVideoFrameCallback) video.requestVideoFrameCallback(presented);
    document.addEventListener("visibilitychange", reset);
    setInterval(() => {
        const now = performance.now();
        if (document.hidden || now - started < 1000) return;
        const fps = video.requestVideoFrameCallback ? Math.round(1000 * displayed / (now - started)) : null;
        delays.sort((a,b) => a-b);
        const quantile = p => delays.length ? Math.round(delays[Math.floor((delays.length-1)*p)]) : null;
        const median = quantile(0.5), p95 = quantile(0.95);
        const mode = settings.check_aggressive_seek.checked ? "fast" : "smooth";
        const size = video.videoWidth + "x" + video.videoHeight;
        const text = size + " · " + (fps ?? "—") + " displayed fps · buffer median / p95 " +
            (median ?? "—") + " / " + (p95 ?? "—") + " ms · peak queue " + peakQueue + " · seeks " + seeks;
        video.drawFPS = fps;
        document.getElementById("draw-buffer").textContent = text;
        window.reportPlayback?.(mode + " " + text);
        displayed = seeks = peakQueue = 0;
        delays = [];
        started = now;
    }, 2000);
    return {reset, afterAppend};
}
