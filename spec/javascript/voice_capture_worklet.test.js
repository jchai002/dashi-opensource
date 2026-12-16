// Exercises actual worklet code with synthetic samples, without a microphone.
import { readFileSync } from "node:fs"
import { runInNewContext } from "node:vm"
import { it, expect } from "vitest"

it("buffers successive render blocks into bounded, clipped PCM16 chunks", () => {
  let Capture
  runInNewContext(readFileSync("public/audio/voice_capture_worklet.js", "utf8"), {
    AudioWorkletProcessor: class { constructor() { this.port = { postMessage: (buffer, transfer) => output.push({ buffer, transfer }) } } },
    registerProcessor: (_name, implementation) => { Capture = implementation }
  })
  const output = []
  const capture = new Capture()
  const block = Float32Array.from({ length: 128 }, (_, i) => [-2, -1, 0, 0.5, 1, 2][i % 6])
  for (let i = 0; i < 3; i++) expect(capture.process([[block]])).toBe(true)
  expect(output).toHaveLength(0)
  capture.process([[block]])
  expect(output).toHaveLength(1)
  expect(output[0].buffer.byteLength).toBe(1024)
  expect(output[0].transfer[0]).toBe(output[0].buffer)
  const pcm = new DataView(output[0].buffer)
  expect(Array.from({ length: 6 }, (_, i) => pcm.getInt16(i * 2, true))).toEqual([-32767, -32767, 0, 16384, 32767, 32767])
  for (let i = 0; i < 4; i++) capture.process([[new Float32Array(128)]])
  expect(output).toHaveLength(2)
  expect(output[1].buffer).not.toBe(output[0].buffer)
  expect(Array.from(new Int16Array(output[1].buffer)).every(value => value === 0)).toBe(true)
})
