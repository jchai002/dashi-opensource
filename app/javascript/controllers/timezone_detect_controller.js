// Auto-detects the browser's timezone and sets it on a hidden field or
// sends it to the server via a PATCH request. Used on pages where the
// business timezone may not be set yet.
import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static values = { url: String, current: String }

  connect() {
    if (this.currentValue) return // already set, skip

    const tz = Intl.DateTimeFormat().resolvedOptions().timeZone
    if (!tz || !this.urlValue) return

    fetch(this.urlValue, {
      method: "PATCH",
      headers: {
        "Content-Type": "application/json",
        "X-CSRF-Token": document.querySelector('meta[name="csrf-token"]')?.content
      },
      body: JSON.stringify({ business: { timezone: tz } })
    })
  }
}
