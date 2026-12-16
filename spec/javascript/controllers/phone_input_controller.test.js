import { describe, it, expect, afterEach } from "vitest"
import { Application } from "@hotwired/stimulus"
import PhoneInputController from "controllers/phone_input_controller"
import NotificationChannelController from "controllers/notification_channel_controller"

let app

async function mountOnboardingPhoneInput() {
  document.body.innerHTML = `
    <form data-controller="notification-channel">
      <input type="radio" name="notification_channel" value="sms" data-action="change->notification-channel#toggle">
      <input type="radio" name="notification_channel" value="whatsapp" checked data-action="change->notification-channel#toggle">
      <div data-notification-channel-target="phoneSection">
        <div data-controller="phone-input" data-phone-input-locked-value="false">
          <input type="hidden" name="phone_number" value="" data-phone-input-target="hidden">
          <button type="button" data-action="phone-input#toggleDropdown" data-phone-input-target="code">+1</button>
          <input type="tel" data-phone-input-target="number" data-action="input->phone-input#updateHidden">
          <div class="hidden" data-phone-input-target="dropdown">
            <input data-phone-input-target="search">
            <ul data-phone-input-target="list"></ul>
          </div>
        </div>
      </div>
      <div class="hidden" data-notification-channel-target="telegramSection"></div>
      <button data-notification-channel-target="submitBtn">Continue</button>
    </form>
  `
  app = Application.start(document.documentElement)
  app.register("phone-input", PhoneInputController)
  app.register("notification-channel", NotificationChannelController)
  await new Promise((resolve) => setTimeout(resolve, 0))
}

describe("phone input channel locking", () => {
  afterEach(() => {
    app?.stop()
    app = null
  })

  it("forces the country code back to +1 when switching from WhatsApp to SMS", async () => {
    await mountOnboardingPhoneInput()

    const wrapper = document.querySelector('[data-controller="phone-input"]')
    const form = document.querySelector('[data-controller="notification-channel"]')
    const phoneController = app.getControllerForElementAndIdentifier(wrapper, "phone-input")
    const channelController = app.getControllerForElementAndIdentifier(form, "notification-channel")
    const sms = document.querySelector('input[value="sms"]')
    const code = document.querySelector('[data-phone-input-target="code"]')
    const number = document.querySelector('[data-phone-input-target="number"]')
    const hidden = document.querySelector('[data-phone-input-target="hidden"]')

    phoneController.selectedValue = "+44"
    code.textContent = "+44"
    number.value = "7700900123"
    number.dispatchEvent(new Event("input", { bubbles: true }))
    expect(hidden.value).toBe("+447700900123")

    sms.checked = true
    channelController.toggle()

    expect(code.textContent).toBe("+1")
    expect(code.disabled).toBe(true)
    expect(hidden.value).toBe("+17700900123")
  })
})
