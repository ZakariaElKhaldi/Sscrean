class UsbAudio extends AudioWorkletProcessor {
    constructor(options) {
        super();
        this.mic = options.processorOptions.mic;
        this.frames = [];
        this.offset = 0;
        this.packet = new Int16Array(480);
        this.port.onmessage = event => {
            this.frames.push(event.data);
            if (this.frames.length > 6) {
                this.frames.splice(0, this.frames.length - 3);
                this.offset = 0;
            }
        };
    }
    process(inputs, outputs) {
        if (this.mic) {
            const samples = inputs[0][0];
            if (samples) for (const sample of samples) {
                this.packet[this.offset++] = Math.round(Math.max(-1, Math.min(1, sample)) * 32767);
                if (this.offset === 480) {
                    this.port.postMessage(this.packet);
                    this.offset = 0;
                }
            }
            return true; // Output stays silent. Never monitor the local mic.
        }
        const [left, right] = outputs[0];
        for (let i = 0; i < left.length && this.frames.length; i++) {
            const frame = this.frames[0];
            left[i] = frame[this.offset++] / 32768;
            right[i] = frame[this.offset++] / 32768;
            if (this.offset === frame.length) {
                this.offset = 0;
                this.frames.shift();
            }
        }
        return true;
    }
}
registerProcessor("sscrean-usb", UsbAudio);
