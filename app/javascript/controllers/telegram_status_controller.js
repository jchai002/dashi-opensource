// Syncs the notification channel dropdown's error state when the Telegram
// status partial is replaced via Turbo Stream (after linking or unlinking).
// Attached to the telegram_status turbo frame content so it fires on every
// replacement — connect() runs, checks linked state, toggles select-error,
// and dispatches an event so notification_settings_controller can update too.
import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static values = { linked: Boolean }

  connect() {
    const select = document.getElementById("business_notification_channel")
    if (!select) return

    if (this.linkedValue) {
      select.classList.remove("select-error")
    } else if (select.value === "telegram") {
      select.classList.add("select-error")
    }

    // Notify the notification-settings controller of the new linked state
    this.dispatch("changed", { detail: { linked: this.linkedValue } })
  }
}
