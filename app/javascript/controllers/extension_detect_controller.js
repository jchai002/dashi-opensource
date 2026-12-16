// Detects whether the Dashi Content Bridge Chrome extension is installed.
//
// On connect, pings the extension via externally_connectable. If the ping
// fails (extension not installed or not Chrome), shows an install banner
// prompting the user to install it from the Chrome Web Store.
import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["banner"]

  connect() {
    this.detectExtension()
  }

  async detectExtension() {
    const extId = document.querySelector('meta[name="dashi-extension-id"]')?.content
    if (!extId || typeof chrome === "undefined" || !chrome.runtime) {
      this.showBanner()
      return
    }

    try {
      const response = await new Promise((resolve, reject) => {
        chrome.runtime.sendMessage(extId, { type: "ping" }, (res) => {
          if (chrome.runtime.lastError) reject(chrome.runtime.lastError)
          else resolve(res)
        })
      })

      if (!response?.ok) this.showBanner()
    } catch {
      this.showBanner()
    }
  }

  showBanner() {
    if (this.hasBannerTarget) {
      this.bannerTarget.classList.remove("hidden")
    }
  }
}
