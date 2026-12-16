// Covers permission-first startup, cancellation races, and the actual Live wire events.
import { beforeEach, afterEach, describe, it, expect, vi } from "vitest"
import { GeminiLiveSession } from "utils/gemini_live_session"

let voice, stream, socket, context, getUserMedia, onState, onTranscript, onTurn, onError
const deferred = () => { let resolve; const promise = new Promise(r => { resolve = r }); return { promise, resolve } }
const credentials = { token: "auth_tokens/synthetic", setup: { model: "models/gemini-3.8-live" }, expires_at: new Date(Date.now() + 300000).toISOString() }

beforeEach(() => {
  vi.useFakeTimers()
  vi.spyOn(document, "hasFocus").mockReturnValue(true)
  vi.spyOn(document, "hidden", "get").mockReturnValue(false)
  stream = { getTracks: () => [{ stop: stopTrack }], getAudioTracks: () => [{ readyState: "live" }] }
  getUserMedia = vi.fn().mockResolvedValue(stream)
  vi.stubGlobal("navigator", { mediaDevices: { getUserMedia } })
  context = {
    resume: vi.fn().mockResolvedValue(), close: vi.fn().mockResolvedValue(),
    audioWorklet: { addModule: vi.fn().mockResolvedValue() },
    createMediaStreamSource: vi.fn(() => ({ connect: vi.fn(), disconnect: vi.fn() })),
    createBuffer: vi.fn((_, length, rate) => ({ duration: length / rate, getChannelData: () => new Float32Array(length) })),
    createBufferSource: vi.fn(() => ({ connect: vi.fn(), disconnect: vi.fn(), start: vi.fn(), stop: vi.fn() })),
    sampleRate: 16000, currentTime: 0, destination: {}
  }
  vi.stubGlobal("AudioContext", class { constructor() { return context } })
  vi.stubGlobal("AudioWorkletNode", class { constructor() { return { port: {}, connect: vi.fn(), disconnect: vi.fn() } } })
  vi.stubGlobal("WebSocket", class {
    static OPEN = 1
    constructor(url) { this.url = url; this.readyState = 1; this.bufferedAmount = 0; this.send = vi.fn(); this.close = vi.fn(); socket = this }
  })
  vi.stubGlobal("fetch", vi.fn().mockResolvedValue({ ok: true, headers: new Headers({ "Content-Type": "application/json" }), json: async () => credentials }))
  onState = vi.fn(); onTranscript = vi.fn(); onTurn = vi.fn(); onError = vi.fn()
  voice = new GeminiLiveSession({ url: "/business_assistant/voice_sessions", onState, onTranscript, onTurn, onError })
})
const stopTrack = vi.fn()
afterEach(() => { voice.destroy(); vi.useRealTimers(); vi.restoreAllMocks(); vi.unstubAllGlobals(); stopTrack.mockClear(); socket = undefined })

async function connected() {
  await voice.start()
  socket.onopen()
  await socket.onmessage({ data: JSON.stringify({ setupComplete: {} }) })
}

describe("voice startup", () => {
  it("waits for permission before requesting credentials or opening a socket", async () => {
    const permission = deferred()
    getUserMedia.mockReturnValue(permission.promise)
    const starting = voice.start()
    expect(fetch).not.toHaveBeenCalled()
    expect(socket).toBeUndefined()
    permission.resolve(stream)
    await starting
    expect(fetch).toHaveBeenCalledOnce()
    expect(socket.url).toContain("BidiGenerateContentConstrained?access_token=auth_tokens%2Fsynthetic")
    socket.onopen()
    expect(JSON.parse(socket.send.mock.calls[0][0])).toEqual({ setup: credentials.setup })
  })

  it("creates no Google session when microphone permission is denied", async () => {
    getUserMedia.mockRejectedValue(new DOMException("Denied", "NotAllowedError"))
    await voice.start()
    expect(fetch).not.toHaveBeenCalled()
    expect(socket).toBeUndefined()
    expect(onError).toHaveBeenCalledWith("microphone")
    expect(context.close).toHaveBeenCalled()
  })

  it("ignores permission-dialog blur, but cancels on blur once permission is granted", async () => {
    const permission = deferred()
    getUserMedia.mockReturnValue(permission.promise)
    const starting = voice.start()
    window.dispatchEvent(new Event("blur"))
    expect(voice.attempt).not.toBeNull()
    permission.resolve(stream)
    await starting
    window.dispatchEvent(new Event("blur"))
    expect(socket.close).toHaveBeenCalled()
    expect(stopTrack).toHaveBeenCalled()
    expect(voice.attempt).toBeNull()
  })

  it("releases late microphone permission after cancellation without provisioning", async () => {
    const permission = deferred()
    getUserMedia.mockReturnValue(permission.promise)
    const starting = voice.start()
    voice.cancel()
    permission.resolve(stream)
    await starting
    expect(stopTrack).toHaveBeenCalled()
    expect(fetch).not.toHaveBeenCalled()
  })

  it("ignores a token response after focus loss", async () => {
    const pending = deferred()
    fetch.mockReturnValue(pending.promise)
    const starting = voice.start()
    await vi.waitFor(() => expect(fetch).toHaveBeenCalled())
    window.dispatchEvent(new Event("blur"))
    pending.resolve({ ok: true, headers: new Headers({ "Content-Type": "application/json" }), json: async () => credentials })
    await starting
    expect(socket).toBeUndefined()
    expect(stopTrack).toHaveBeenCalled()
  })

  it("does not start when permission resolves into a hidden tab", async () => {
    vi.spyOn(document, "hidden", "get").mockReturnValue(true)
    await voice.start()
    expect(fetch).not.toHaveBeenCalled()
    expect(stopTrack).toHaveBeenCalled()
  })
})

describe("voice transport", () => {
  it("waits for setup acknowledgement before streaming PCM", async () => {
    await connected()
    voice.attempt.capture.port.onmessage({ data: new Uint8Array([0, 0, 1, 0]).buffer })
    const wire = JSON.parse(socket.send.mock.calls.at(-1)[0])
    expect(wire.realtimeInput.audio).toEqual({ data: "AAABAA==", mimeType: "audio/pcm;rate=16000" })
    expect(onState).toHaveBeenCalledWith("listening")
  })

  it("assembles transcript fragments and immediately clears playback on interruption", async () => {
    await connected()
    const attempt = voice.attempt
    voice.receive(attempt, { serverContent: { inputTranscription: { text: "We open " }, outputTranscription: { text: "What time?" }, modelTurn: { parts: [{ inlineData: { mimeType: "audio/pcm;rate=24000", data: "AAAAAA==" } }] } } })
    const source = [...attempt.sources][0]
    voice.receive(attempt, { serverContent: { interrupted: true, inputTranscription: { text: "at nine." } } })
    expect(source.stop).toHaveBeenCalled()
    expect(attempt.sources.size).toBe(0)
    expect(onTurn).toHaveBeenCalledWith(expect.objectContaining({ owner: "We open ", assistant: "What time?", interrupted: true }))
    expect(onTranscript).toHaveBeenLastCalledWith("at nine.", "")
  })

  it("automatically emits completed exchanges without preview or approval", async () => {
    await connected()
    voice.receive(voice.attempt, { serverContent: { inputTranscription: { text: "Nine to five" }, outputTranscription: { text: "And on Sundays?" }, turnComplete: true } })
    expect(onTurn).toHaveBeenCalledWith(expect.objectContaining({ owner: "Nine to five", assistant: "And on Sundays?", interrupted: false }))
    expect(onState).not.toHaveBeenCalledWith("reviewing")
  })

  it("explicit Stop immediately returns to idle without waiting for Gemini or saving", async () => {
    await connected()
    voice.receive(voice.attempt, { serverContent: { inputTranscription: { text: "Nine to five" } } })
    const pendingSave = deferred()
    onTurn.mockReturnValue(pendingSave.promise)
    voice.stop()
    expect(JSON.parse(socket.send.mock.calls.at(-1)[0])).toEqual({ realtimeInput: { audioStreamEnd: true } })
    expect(voice.attempt).toBeNull()
    expect(stopTrack).toHaveBeenCalled()
    expect(socket.close).toHaveBeenCalled()
    expect(onState).toHaveBeenLastCalledWith("idle")
    expect(onTurn).toHaveBeenCalledWith(expect.objectContaining({ owner: "Nine to five", interrupted: true }))
    await vi.advanceTimersByTimeAsync(20000)
    expect(onError).not.toHaveBeenCalled()
    pendingSave.resolve()
  })

  it("ignores queued socket callbacks after cancellation", async () => {
    await connected()
    const callback = socket.onmessage
    voice.cancel()
    await callback({ data: JSON.stringify({ serverContent: { inputTranscription: { text: "late" } } }) })
    expect(voice.owner).toBe("")
  })

  it("releases capture on network failure and never reconnects automatically", async () => {
    await connected()
    socket.onerror()
    expect(stopTrack).toHaveBeenCalled()
    expect(onError).toHaveBeenCalledWith("unavailable")
    expect(voice.attempt).toBeNull()
    expect(fetch).toHaveBeenCalledOnce()
  })
})

// Infrastructure failure boundaries: no live provider calls or audio-quality judge.
describe("voice infrastructure failures", () => {
  it("releases the microphone if worklet initialization fails before provisioning", async () => {
    context.audioWorklet.addModule.mockRejectedValue(new Error("load failed"))
    await voice.start()
    expect(fetch).not.toHaveBeenCalled()
    expect(stopTrack).toHaveBeenCalled()
    expect(context.close).toHaveBeenCalled()
    expect(onError).toHaveBeenCalledWith("unavailable")
  })

  it("cleans up an unauthenticated HTML token response without opening a socket", async () => {
    fetch.mockResolvedValue({ ok: true, headers: new Headers({ "Content-Type": "text/html" }) })
    await voice.start()
    expect(socket).toBeUndefined()
    expect(stopTrack).toHaveBeenCalled()
    expect(onError).toHaveBeenCalledWith("unavailable")
  })

  it("times out setup acknowledgement and closes every resource", async () => {
    await voice.start()
    socket.onopen()
    await vi.advanceTimersByTimeAsync(20000)
    expect(voice.attempt).toBeNull()
    expect(socket.close).toHaveBeenCalledOnce()
    expect(context.close).toHaveBeenCalledOnce()
    expect(stopTrack).toHaveBeenCalledOnce()
    expect(onError).toHaveBeenCalledWith("unavailable")
    expect(vi.getTimerCount()).toBe(0)
  })

  it("returns to text silently on inactivity without awaiting shutdown acknowledgement", async () => {
    await connected()
    await vi.advanceTimersByTimeAsync(60000)
    expect(voice.attempt).toBeNull()
    expect(onState).toHaveBeenLastCalledWith("idle")
    expect(onError).not.toHaveBeenCalled()
    expect(vi.getTimerCount()).toBe(0)
  })

  it("stops at the credential expiry instead of silently continuing capture", async () => {
    fetch.mockResolvedValue({ ok: true, headers: new Headers({ "Content-Type": "application/json" }), json: async () => ({ ...credentials, expires_at: new Date(Date.now() + 5000).toISOString() }) })
    await connected()
    await vi.advanceTimersByTimeAsync(5000)
    expect(stopTrack).toHaveBeenCalled()
    expect(onState).toHaveBeenLastCalledWith("idle")
  })

  it("rejects malformed socket messages and oversized outbound buffering", async () => {
    await connected()
    await socket.onmessage({ data: "not JSON" })
    expect(voice.attempt).toBeNull()
    expect(onError).toHaveBeenCalledWith("unavailable")
    await connected()
    socket.bufferedAmount = 256001
    voice.attempt.capture.port.onmessage({ data: new ArrayBuffer(4) })
    expect(voice.attempt).toBeNull()
    expect(stopTrack).toHaveBeenCalled()
  })

  it("cancels capture/playback and clears timers when navigating away", async () => {
    await connected()
    const attempt = voice.attempt
    voice.play(attempt, "AAAAAA==")
    const source = [...attempt.sources][0]
    window.dispatchEvent(new Event("pagehide"))
    expect(source.stop).toHaveBeenCalled()
    expect(attempt.capture.disconnect).toHaveBeenCalled()
    expect(attempt.input.disconnect).toHaveBeenCalled()
    expect(attempt.capture.port.onmessage).toBeNull()
    expect(socket.close).toHaveBeenCalled()
    expect(vi.getTimerCount()).toBe(0)
    expect(onTurn).not.toHaveBeenCalled()
  })

  it("makes repeated Stop silent and idempotent", async () => {
    await connected()
    voice.play(voice.attempt, "AAAAAA==")
    voice.stop()
    voice.stop()
    expect(onState).toHaveBeenLastCalledWith("idle")
    expect(onError).not.toHaveBeenCalled()
    const endSignals = socket.send.mock.calls.map(([body]) => JSON.parse(body)).filter(body => body.realtimeInput?.audioStreamEnd)
    expect(endSignals).toHaveLength(1)
    expect(stopTrack).toHaveBeenCalledOnce()
    expect(vi.getTimerCount()).toBe(0)
  })
})
