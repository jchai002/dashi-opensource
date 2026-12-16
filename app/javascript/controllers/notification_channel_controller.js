// Toggles between phone number input (SMS/WhatsApp) and Telegram linking
// section on the onboarding notification setup page. When Telegram is selected,
// hides the phone field and shows the deep link.
//
// Telegram link status is received via Turbo Stream broadcast (no polling).
// A MutationObserver watches the Telegram section for changes and updates
// the submit button state when the linked status appears.
//
// Manages the continue button's disabled state:
//   - SMS/WhatsApp: disabled until a valid-looking phone number is entered
//   - Telegram: disabled until the account is linked (detected via broadcast)
import { Controller } from "@hotwired/stimulus"
import { isValidPhone } from "utils/phone"

export default class extends Controller {
  static targets = ["phoneSection", "telegramSection", "submitBtn"]
  static values = { telegramLinked: Boolean }

  connect() {
    this.toggle()
    this.observeTelegramSection()
  }

  toggle() {
    const selected = this.element.querySelector('input[name="notification_channel"]:checked')?.value
    const isTelegram = selected === "telegram"
    const isSms = selected === "sms"

    this.phoneSectionTarget.classList.toggle("hidden", isTelegram)
    this.telegramSectionTarget.classList.toggle("hidden", !isTelegram)
    this.syncPhoneCountryLock(isSms)

    // Toggle phone field required attribute
    const phoneInput = this.phoneSectionTarget.querySelector("input[type=tel]")
    if (phoneInput) phoneInput.required = !isTelegram

    this.updateSubmitState()
  }

  // Called on every keystroke in the phone input
  validatePhone() {
    this.updateSubmitState()
  }

  updateSubmitState() {
    if (!this.hasSubmitBtnTarget) return

    const selected = this.element.querySelector('input[name="notification_channel"]:checked')?.value
    let enabled = false

    if (selected === "telegram") {
      enabled = this.telegramLinkedValue || this.detectLinked()
    } else {
      const hiddenInput = this.phoneSectionTarget.querySelector("input[type=hidden][data-phone-input-target=hidden]")
      const phoneInput = hiddenInput || this.phoneSectionTarget.querySelector("input[type=tel]")
      enabled = phoneInput && isValidPhone(phoneInput.value) && (selected !== "sms" || phoneInput.value.startsWith("+1"))
    }

    this.submitBtnTarget.disabled = !enabled
  }

  syncPhoneCountryLock(lockedToUS) {
    const wrapper = this.phoneSectionTarget.querySelector('[data-controller~="phone-input"]')
    const controller = wrapper && this.application.getControllerForElementAndIdentifier(wrapper, "phone-input")

    if (lockedToUS) {
      controller?.lockToUS()
    } else {
      controller?.unlockCountry()
    }
  }

  // Check if the Telegram section now shows a success alert (linked via broadcast)
  detectLinked() {
    const section = document.getElementById("onboarding_telegram_section")
    return section?.querySelector(".alert-success") !== null
  }

  // Watch for Turbo Stream replacements of the Telegram section
  observeTelegramSection() {
    const section = document.getElementById("onboarding_telegram_section")
    if (!section) return

    this.observer = new MutationObserver(() => {
      if (this.detectLinked()) {
        this.telegramLinkedValue = true
        this.updateSubmitState()
      }
    })
    this.observer.observe(section.parentElement, { childList: true, subtree: true })
  }

  disconnect() {
    this.observer?.disconnect()
  }
}
