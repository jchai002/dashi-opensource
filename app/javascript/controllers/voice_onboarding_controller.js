// One microphone beside Send; completed voice exchanges join the saved text chat.
import { Controller } from "@hotwired/stimulus"
import { GeminiLiveSession } from "utils/gemini_live_session"
import { showToasts } from "utils/toast"

export default class extends Controller {
  static targets = ["microphone", "status"]
  static values = { url: String, saveUrl: String, labels: Object }

  connect() {
    this.pendingTurns = 0
    this.queue = Promise.resolve()
    this.cancellation = 0
    this.onFocus = event => { if (event.target.matches('[data-business-assistant-target="input"]')) this.voice.stop() }
    this.onSubmit = event => this.beforeTextSubmit(event)
    this.onBlur = () => { this.cancellation++ }
    this.onHidden = () => { if (document.hidden) this.cancellation++ }
    this.element.addEventListener("focusin", this.onFocus)
    this.element.addEventListener("submit", this.onSubmit, true)
    window.addEventListener("blur", this.onBlur)
    document.addEventListener("visibilitychange", this.onHidden)
    this.voice = new GeminiLiveSession({
      url: this.urlValue,
      onState: state => this.updateState(state),
      onTurn: turn => this.sendTurn(turn),
      beforeProvision: () => this.queue,
      onError: code => this.error(this.labelsValue[code] || this.labelsValue.unavailable)
    })
    this.updateState("idle")
  }

  disconnect() {
    this.cancellation++
    this.voice.destroy()
    this.element.removeEventListener("focusin", this.onFocus)
    this.element.removeEventListener("submit", this.onSubmit, true)
    window.removeEventListener("blur", this.onBlur)
    document.removeEventListener("visibilitychange", this.onHidden)
  }

  beforeTextSubmit(event) {
    if (!event.target.matches('[data-business-assistant-target="form"]')) return
    this.voice.stop()
    if (!this.pendingTurns) return
    // Typing is always available. Only order the actual text send after the
    // quick transcript write, never after model extraction or socket shutdown.
    event.preventDefault()
    event.stopImmediatePropagation()
    if (this.waitingSubmit) return
    this.waitingSubmit = true
    const form = event.target
    this.queue.finally(() => {
      this.waitingSubmit = false
      if (form.isConnected && !document.hidden && document.hasFocus()) form.requestSubmit()
    })
  }

  toggle() {
    if (this.state !== "idle") { this.voice.stop(); return }
    if (this.element.querySelector('[data-business-assistant-target="submitBtn"]')?.disabled) return
    this.voice.start()
  }

  sendTurn(turn) {
    const attempt = this.voice.attempt
    const cancellation = this.cancellation
    this.pendingTurns++
    this.renderState()
    // Serialize complete turns so typed chat always sees them in order. Never
    // submit queued/late content once the originating attempt was cancelled.
    this.queue = this.queue.then(async () => {
      if (!attempt || attempt.cancelled || cancellation !== this.cancellation || (!this.voice.current(attempt) && !attempt.stopped) || document.hidden || !document.hasFocus()) return
      const response = await fetch(this.saveUrlValue, {
        method: "POST", credentials: "same-origin",
        headers: { "Content-Type": "application/json", "Accept": "application/json", "X-CSRF-Token": document.querySelector('meta[name="csrf-token"]')?.content || "" },
        body: JSON.stringify({ content: turn.owner, assistant_content: turn.assistant, turn_id: turn.id, interrupted: turn.interrupted })
      })
      if (!response.ok || !response.headers.get("content-type")?.includes("application/json")) throw new Error("save failed")
      const result = await response.json()
      // The request may commit after focus loss; don't resurrect a cancelled UI.
      if (document.hidden || !document.hasFocus() || !this.element.isConnected) return
      window.Turbo.renderStreamMessage(result.stream)
      this.element.querySelector("#messages")?.scrollTo({ top: this.element.querySelector("#messages").scrollHeight })
    }).catch(() => {
      this.voice.cancel()
      this.error(this.labelsValue.send_failed)
    }).finally(() => {
      this.pendingTurns--
      this.renderState()
    })
    return this.queue
  }

  error(message) { showToasts([{ cls: "alert-error", message }]) }
  updateState(state) { this.state = state; this.renderState() }

  microphoneTargetConnected() { if (this.state) this.renderState() }

  renderState() {
    const active = this.state !== "idle"
    const blocked = active
    this.element.dataset.voiceBusy = String(blocked)
    // The text input stays focusable so focusing it can leave voice instantly.
    if (this.hasMicrophoneTarget) {
      this.microphoneTarget.setAttribute("aria-label", active ? this.labelsValue.stop : this.labelsValue.start)
      this.microphoneTarget.setAttribute("aria-pressed", String(active))
      this.microphoneTarget.title = active ? this.labelsValue.stop : this.labelsValue.start
      this.microphoneTarget.classList.toggle("btn-error", active)
      this.microphoneTarget.disabled = false
      this.microphoneTarget.querySelectorAll("[data-voice-icon]").forEach(icon => {
        icon.classList.toggle("hidden", (icon.dataset.voiceIcon === "close") !== active)
      })
    }
    if (this.hasStatusTarget) this.statusTarget.textContent = this.pendingTurns && !active ? this.labelsValue.sending : (active ? this.labelsValue[this.state] : "")
  }
}
