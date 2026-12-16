// Manages the notification channel selector form on the business edit page.
// Auto-saves on change. The server re-renders the notifications card to
// show/hide warning banners based on the selected channel.
import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["channel"]
  static values = {
    smsNumber: Boolean,
    whatsappNumber: Boolean,
    telegramLinked: Boolean
  }

  connect() {}

  channelChanged() {
    this.element.requestSubmit()
  }

  // Fired by telegram_status_controller when link state changes
  telegramStatusChanged(event) {
    this.telegramLinkedValue = event.detail.linked
  }
}
