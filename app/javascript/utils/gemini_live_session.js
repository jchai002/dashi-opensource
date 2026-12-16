// Streams one ephemeral voice attempt and delegates complete exchanges to chat.
// Focus loss cancels startup/capture and drops incomplete or late content.
export class GeminiLiveSession {
  constructor({ url, onState, onTranscript = () => {}, onTurn = () => {}, beforeProvision = () => {}, onError }) {
    Object.assign(this, { url, onState, onTranscript, onTurn, beforeProvision, onError })
    this.onBlur = () => { if (this.attempt?.armed) this.cancel() }
    this.onVisibility = () => { if (document.hidden) this.cancel() }
    this.onLeave = () => this.cancel()
    window.addEventListener("blur", this.onBlur)
    document.addEventListener("visibilitychange", this.onVisibility)
    document.addEventListener("turbo:before-cache", this.onLeave)
    window.addEventListener("pagehide", this.onLeave)
    this.owner = ""
    this.assistant = ""
  }

  async start() {
    if (this.attempt) return
    this.cancel()
    const attempt = { abort: new AbortController(), sources: new Set(), turn: this.newTurn() }
    this.attempt = attempt
    this.onState("permission")
    try {
      if (!navigator.mediaDevices?.getUserMedia || !window.AudioContext) throw new Error("unsupported")
      // Create/resume from the click gesture; no Google credentials or connection yet.
      attempt.context = new AudioContext({ sampleRate: 16000 })
      const resumed = attempt.context.resume()
      resumed.catch(() => {}) // Permission can fail before we reach the await below.
      const stream = await navigator.mediaDevices.getUserMedia({ audio: { echoCancellation: true, noiseSuppression: true }, video: false })
      if (!this.current(attempt)) { stream.getTracks().forEach(track => track.stop()); return }
      attempt.stream = stream
      if (!stream.getAudioTracks().some(track => track.readyState === "live")) throw new Error("microphone")
      if (!this.focused()) { this.cancel(); return }
      attempt.armed = true
      await resumed
      await attempt.context.audioWorklet.addModule("/audio/voice_capture_worklet.js")
      if (!this.ready(attempt)) return
      this.onState("connecting")
      await this.beforeProvision()
      if (!this.ready(attempt)) return
      const response = await fetch(this.url, {
        method: "POST", credentials: "same-origin", signal: attempt.abort.signal,
        headers: { "Accept": "application/json", "X-CSRF-Token": document.querySelector('meta[name="csrf-token"]')?.content || "" }
      })
      if (!response.ok || !response.headers.get("content-type")?.includes("application/json")) throw new Error("unavailable")
      const credentials = await response.json()
      if (!this.ready(attempt)) return
      const socket = new WebSocket(`wss://generativelanguage.googleapis.com/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContentConstrained?access_token=${encodeURIComponent(credentials.token)}`)
      attempt.socket = socket
      attempt.startTimer = setTimeout(() => this.fail(attempt, "unavailable"), 20000)
      socket.onopen = () => { if (this.ready(attempt)) socket.send(JSON.stringify({ setup: credentials.setup })) }
      socket.onmessage = async event => {
        try {
          const text = typeof event.data === "string" ? event.data : await event.data.text()
          if (this.ready(attempt)) this.receive(attempt, JSON.parse(text))
        } catch { this.fail(attempt, "unavailable") }
      }
      socket.onerror = () => this.fail(attempt, "unavailable")
      socket.onclose = () => this.fail(attempt, "disconnected")
      attempt.limitTimer = setTimeout(() => this.stop(), Math.max(0, Math.min(300000, Date.parse(credentials.expires_at) - Date.now())))
    } catch (error) {
      this.fail(attempt, ["NotAllowedError", "NotFoundError", "NotReadableError"].includes(error.name) ? "microphone" : error.message === "unsupported" ? "unsupported" : "unavailable")
    }
  }

  current(attempt) { return this.attempt === attempt }
  focused() { return !document.hidden && document.hasFocus() }
  ready(attempt) {
    if (!this.current(attempt)) return false
    if (!this.focused()) { this.cancel(); return false }
    return true
  }

  receive(attempt, message) {
    if (message.error || message.goAway) { this.fail(attempt, "disconnected"); return }
    if (message.setupComplete && !attempt.capture) {
      clearTimeout(attempt.startTimer)
      const input = attempt.context.createMediaStreamSource(attempt.stream)
      const capture = new AudioWorkletNode(attempt.context, "voice-capture")
      attempt.input = input
      attempt.capture = capture
      capture.port.onmessage = event => {
        if (!this.ready(attempt) || attempt.socket.readyState !== WebSocket.OPEN) return
        if (attempt.socket.bufferedAmount > 256000) { this.fail(attempt, "unavailable"); return }
        const bytes = new Uint8Array(event.data)
        let binary = ""
        for (const byte of bytes) binary += String.fromCharCode(byte)
        attempt.socket.send(JSON.stringify({ realtimeInput: { audio: { data: btoa(binary), mimeType: `audio/pcm;rate=${attempt.context.sampleRate}` } } }))
      }
      // Worklet outputs silence; connecting to destination keeps processing alive.
      input.connect(capture)
      capture.connect(attempt.context.destination)
      this.onState("listening")
      this.resetIdle(attempt)
    }
    const content = message.serverContent
    if (!content) return
    this.resetIdle(attempt)
    if (content.interrupted) {
      this.clearPlayback(attempt)
      this.completeTurn(attempt, true)
      attempt.interrupted = true
      this.onState("listening")
    }
    if (content.inputTranscription?.text) attempt.turn.owner += content.inputTranscription.text
    if (content.outputTranscription?.text) {
      attempt.interrupted = false
      attempt.turn.assistant += content.outputTranscription.text
    }
    this.owner = attempt.turn.owner
    this.assistant = attempt.turn.assistant
    if (this.owner.length + this.assistant.length > 32000) { this.fail(attempt, "unavailable"); return }
    this.onTranscript(this.owner, this.assistant)
    if (!content.interrupted) {
      for (const part of content.modelTurn?.parts || []) {
        if (part.inlineData?.mimeType?.startsWith("audio/pcm")) this.play(attempt, part.inlineData.data)
      }
    }
    if (content.turnComplete) {
      if (!attempt.interrupted) this.completeTurn(attempt, false)
      attempt.interrupted = false
    }
  }

  newTurn() { return { id: crypto.randomUUID(), owner: "", assistant: "" } }

  completeTurn(attempt, interrupted) {
    const turn = attempt.turn
    attempt.turn = this.newTurn()
    if (turn.owner.trim()) return this.onTurn({ ...turn, interrupted })
  }

  play(attempt, encoded) {
    const binary = atob(encoded)
    if (binary.length % 2) throw new Error("invalid audio")
    const data = new DataView(Uint8Array.from(binary, c => c.charCodeAt(0)).buffer)
    const buffer = attempt.context.createBuffer(1, binary.length / 2, 24000)
    const samples = buffer.getChannelData(0)
    for (let i = 0; i < samples.length; i++) samples[i] = data.getInt16(i * 2, true) / 32768
    const start = Math.max(attempt.context.currentTime, attempt.nextAudio || 0)
    if (start - attempt.context.currentTime > 15) throw new Error("audio backlog")
    const source = attempt.context.createBufferSource()
    source.buffer = buffer
    source.connect(attempt.context.destination)
    attempt.sources.add(source)
    source.onended = () => {
      attempt.sources.delete(source)
      source.disconnect()
      if (this.current(attempt) && !attempt.sources.size) this.onState("listening")
    }
    attempt.nextAudio = start + buffer.duration
    source.start(start)
    this.onState("speaking")
  }

  resetIdle(attempt) {
    clearTimeout(attempt.idleTimer)
    attempt.idleTimer = setTimeout(() => this.stop(), 60000)
  }

  clearPlayback(attempt) {
    for (const source of attempt.sources) { source.onended = null; source.stop(); source.disconnect() }
    attempt.sources.clear()
    attempt.nextAudio = 0
  }

  release() {
    const attempt = this.attempt
    this.attempt = null // Invalidate async callbacks before releasing anything.
    if (!attempt) return
    attempt.abort.abort()
    clearTimeout(attempt.startTimer)
    clearTimeout(attempt.limitTimer)
    clearTimeout(attempt.idleTimer)
    attempt.stream?.getTracks().forEach(track => track.stop())
    attempt.capture?.disconnect()
    attempt.input?.disconnect()
    if (attempt.capture) attempt.capture.port.onmessage = null
    this.clearPlayback(attempt)
    if (attempt.socket) {
      attempt.socket.onopen = attempt.socket.onmessage = attempt.socket.onerror = attempt.socket.onclose = null
      attempt.socket.close()
    }
    attempt.context?.close().catch(() => {})
  }

  stop() {
    const attempt = this.attempt
    if (!attempt) return
    // Explicit mic-off is an immediate mode switch, not a network failure.
    // Save available transcribed speech, marking any generated reply interrupted.
    attempt.stopped = true
    if (attempt.socket && attempt.socket.readyState === WebSocket.OPEN) {
      try { attempt.socket.send(JSON.stringify({ realtimeInput: { audioStreamEnd: true } })) } catch { /* Closing anyway. */ }
    }
    this.completeTurn(attempt, true)
    this.release()
    this.owner = this.assistant = ""
    this.onTranscript("", "")
    this.onState("idle")
  }

  cancel() {
    if (this.attempt) this.attempt.cancelled = true
    this.release()
    this.owner = this.assistant = ""
    this.onTranscript("", "")
    this.onState("idle")
  }

  fail(attempt, code) {
    if (!this.current(attempt)) return
    this.cancel()
    this.onError(code)
  }

  destroy() {
    this.cancel()
    window.removeEventListener("blur", this.onBlur)
    document.removeEventListener("visibilitychange", this.onVisibility)
    document.removeEventListener("turbo:before-cache", this.onLeave)
    window.removeEventListener("pagehide", this.onLeave)
  }
}
