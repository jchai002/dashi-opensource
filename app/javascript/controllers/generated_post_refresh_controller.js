import { Controller } from "@hotwired/stimulus"

// Fallback for missed Turbo Stream updates on generated post pages.
// WebSocket broadcasts are real-time but not replayed if the browser subscribes
// just after a status change. While a post is in progress, this controller polls
// the frame partial and swaps in newer markup when updated_at changes.
export default class extends Controller {
  static values = {
    url: String,
    version: String,
    interval: { type: Number, default: 3000 }
  }

  connect() {
    this.loading = false
    this.timer = window.setInterval(() => this.refresh(), this.intervalValue)
    this.refresh()
  }

  disconnect() {
    window.clearInterval(this.timer)
    this.abortController?.abort()
  }

  async refresh() {
    if (this.loading || !this.hasUrlValue) return

    this.loading = true
    this.abortController = new AbortController()

    try {
      const response = await fetch(this.urlValue, {
        headers: { Accept: "text/html", "X-Requested-With": "XMLHttpRequest" },
        signal: this.abortController.signal
      })
      if (!response.ok) return

      const html = await response.text()
      const replacement = this.replacementFrameFrom(html)
      if (!replacement) return

      const nextVersion = replacement.dataset.generatedPostRefreshVersionValue
      if (nextVersion && nextVersion !== this.versionValue) {
        this.element.replaceWith(replacement)
      }
    } catch (error) {
      if (error.name !== "AbortError") console.warn("Generated post refresh failed", error)
    } finally {
      this.loading = false
    }
  }

  replacementFrameFrom(html) {
    const template = document.createElement("template")
    template.innerHTML = html.trim()
    return template.content.querySelector(`turbo-frame#${this.element.id}`)
  }
}
