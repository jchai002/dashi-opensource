// Verifies automatic voice exchanges, shared-chat updates and cancellation races.
import { Application } from "@hotwired/stimulus"
import { beforeEach, afterEach, it, expect, vi } from "vitest"
import VoiceController from "controllers/voice_onboarding_controller"
let app, controller
beforeEach(async () => {
  document.body.innerHTML = `<div data-controller="voice-onboarding" data-voice-onboarding-save-url-value="/business_assistant/voice_transcripts" data-voice-onboarding-labels-value='{"idle":"Ready","start":"Voice","stop":"Stop","sending":"Sending","send_failed":"Failed"}'>
    <div id="messages"></div><div id="header_actions"></div>
    <div id="message_form_container"><textarea data-business-assistant-target="input"></textarea><button data-voice-onboarding-target="microphone"><svg><path data-voice-icon="microphone"></path><path class="hidden" data-voice-icon="close"></path></svg></button><button data-business-assistant-target="submitBtn"></button><span data-voice-onboarding-target="status"></span></div></div>`
  app = Application.start(document.documentElement)
  app.register("voice-onboarding", VoiceController)
  await new Promise(resolve => setTimeout(resolve, 0))
  controller = app.getControllerForElementAndIdentifier(document.querySelector("[data-controller]"), "voice-onboarding")
  vi.spyOn(document, "hasFocus").mockReturnValue(true)
  vi.spyOn(document, "hidden", "get").mockReturnValue(false)
  vi.stubGlobal("Turbo", { renderStreamMessage: vi.fn() })
  vi.stubGlobal("fetch", vi.fn().mockResolvedValue({ ok: true, headers: new Headers({ "Content-Type": "application/json" }), json: async () => ({ stream: "<turbo-stream>shared turn</turbo-stream>" }) }))
  controller.voice.attempt = { abort: new AbortController(), sources: new Set(), turn: { id: crypto.randomUUID(), owner: "", assistant: "" } }
})
afterEach(() => { controller.disconnect(); app.stop(); vi.restoreAllMocks(); vi.unstubAllGlobals(); document.body.innerHTML = "" })
const turn = () => ({ id: crypto.randomUUID(), owner: "Nine to five", assistant: "And Sundays?", interrupted: false })

it("automatically sends both roles and updates shared chat without reloading", async () => {
  const speech = turn()
  await controller.sendTurn(speech)
  expect(JSON.parse(fetch.mock.calls[0][1].body)).toEqual({ content: speech.owner, assistant_content: speech.assistant, turn_id: speech.id, interrupted: false })
  expect(Turbo.renderStreamMessage).toHaveBeenCalledWith("<turbo-stream>shared turn</turbo-stream>")
})
it("keeps text focusable during voice and enables it immediately on stop", () => {
  controller.updateState("listening")
  expect(controller.microphoneTarget.querySelector('[data-voice-icon="close"]').classList.contains("hidden")).toBe(false)
  expect(controller.microphoneTarget.querySelector('[data-voice-icon="microphone"]').classList.contains("hidden")).toBe(true)
  expect(controller.microphoneTarget.disabled).toBe(false)
  expect(controller.element.querySelector("textarea").disabled).toBe(false)
  controller.voice.cancel()
  expect(controller.microphoneTarget.querySelector('[data-voice-icon="microphone"]').classList.contains("hidden")).toBe(false)
  expect(controller.microphoneTarget.querySelector('[data-voice-icon="close"]').classList.contains("hidden")).toBe(true)
  expect(controller.element.querySelector("textarea").disabled).toBe(false)
})
it("does not submit a queued turn cancelled by focus loss", async () => {
  const queued = controller.sendTurn(turn())
  controller.voice.cancel()
  await queued
  expect(fetch).not.toHaveBeenCalled()
})
it("surfaces save failures and stops recording instead of silently losing turns", async () => {
  fetch.mockResolvedValue({ ok: false })
  await controller.sendTurn(turn())
  expect(controller.state).toBe("idle")
  expect(document.body.textContent).toContain("Failed")
})
it("serializes completed turns so saved context stays in order", async () => {
  let resolve
  fetch.mockReturnValueOnce(new Promise(r => { resolve = r }))
  const first = controller.sendTurn(turn())
  const second = controller.sendTurn(turn())
  await Promise.resolve()
  expect(fetch).toHaveBeenCalledOnce()
  resolve({ ok: true, headers: new Headers({ "Content-Type": "application/json" }), json: async () => ({ stream: "first" }) })
  await Promise.all([first, second])
  expect(fetch).toHaveBeenCalledTimes(2)
})

it("focusing the text input switches modes instantly while transcript saving is pending", async () => {
  let resolve
  fetch.mockReturnValue(new Promise(r => { resolve = r }))
  controller.voice.attempt.turn = turn()
  controller.updateState("listening")
  controller.element.querySelector("textarea").dispatchEvent(new FocusEvent("focusin", { bubbles: true }))
  expect(controller.state).toBe("idle")
  expect(controller.microphoneTarget.disabled).toBe(false)
  expect(controller.element.querySelector("textarea").disabled).toBe(false)
  await Promise.resolve()
  expect(fetch).toHaveBeenCalledOnce()
  resolve({ ok: true, headers: new Headers({ "Content-Type": "application/json" }), json: async () => ({ stream: "saved" }) })
  await controller.queue
})

it("keeps typing available while ordering text submission after only the transcript write", async () => {
  let resolve
  fetch.mockReturnValue(new Promise(r => { resolve = r }))
  const pending = controller.sendTurn(turn())
  const form = document.createElement("form")
  form.dataset.businessAssistantTarget = "form"
  controller.element.append(form)
  const submit = vi.spyOn(form, "requestSubmit").mockImplementation(() => {})
  const event = new Event("submit", { bubbles: true, cancelable: true })
  form.dispatchEvent(event)
  expect(event.defaultPrevented).toBe(true)
  expect(controller.element.querySelector("textarea").disabled).toBe(false)
  expect(submit).not.toHaveBeenCalled()
  await Promise.resolve()
  resolve({ ok: true, headers: new Headers({ "Content-Type": "application/json" }), json: async () => ({ stream: "saved" }) })
  await pending
  await Promise.resolve()
  expect(submit).toHaveBeenCalledOnce()
})
