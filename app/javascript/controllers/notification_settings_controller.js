// Manages client-side validation for the contact details form on the business
// edit page. Validates phone number format inline and disables save when a
// phone number has an invalid format.
import { Controller } from "@hotwired/stimulus"
import { isValidPhone } from "utils/phone"

export default class extends Controller {
  static targets = [
    "smsNumber", "whatsappNumber",
    "smsFormatHint", "whatsappFormatHint",
    "submitBtn"
  ]

  connect() {
    this.syncState()
  }

  // Fired on input in either phone field
  validatePhone(event) {
    const input = event.target
    const value = input.value.trim()

    const isSms = this.hasSmsNumberTarget && input === this.smsNumberTarget
    const hintTarget = isSms ? this.smsFormatHintTarget : this.whatsappFormatHintTarget

    if (value.length > 0 && !isValidPhone(value)) {
      input.classList.add("input-error")
      hintTarget.classList.remove("hidden")
    } else {
      input.classList.remove("input-error")
      hintTarget.classList.add("hidden")
    }

    this.syncState()
  }

  syncState() {
    const smsVal = this.hasSmsNumberTarget ? this.smsNumberTarget.value.trim() : ""
    const whatsappVal = this.hasWhatsappNumberTarget ? this.whatsappNumberTarget.value.trim() : ""

    const smsFormatError = smsVal !== "" && !isValidPhone(smsVal)
    const whatsappFormatError = whatsappVal !== "" && !isValidPhone(whatsappVal)

    if (this.hasSubmitBtnTarget) {
      this.submitBtnTarget.disabled = smsFormatError || whatsappFormatError
    }
  }
}
