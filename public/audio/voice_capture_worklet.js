// Buffers microphone samples into short PCM16 chunks for Gemini Live.
class VoiceCapture extends AudioWorkletProcessor {
  constructor() {
    super()
    this.samples = new Int16Array(512)
    this.position = 0
  }

  process(inputs) {
    for (const sample of inputs[0]?.[0] || []) {
      this.samples[this.position++] = Math.round(Math.max(-1, Math.min(1, sample)) * 32767)
      if (this.position === this.samples.length) {
        this.port.postMessage(this.samples.buffer, [this.samples.buffer])
        this.samples = new Int16Array(512)
        this.position = 0
      }
    }
    return true
  }
}
registerProcessor("voice-capture", VoiceCapture)
