// Sends adapted content to the Dashi Chrome extension for posting.
//
// When the owner clicks "Post to Facebook/Instagram/TikTok" on an adaptation
// card, this controller sends a message to the extension via the
// externally_connectable API. The extension stores the content, opens the
// target platform, and the content script prefills the composer.
import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static values = {
    platform: String,
    text: String,
    hashtags: Array,
    mediaUrls: Array,
    recordType: { type: String, default: "cross_post" },
    crossPostId: Number,
    generatedPostId: Number,
    adaptationId: Number,
    itemId: Number,
    platformUrl: String,
    reelTitle: String,
    msgNoExtension: { type: String, default: "Extension ID not configured." },
    msgNoChrome: { type: String, default: "Chrome extension not available." },
    msgSending: { type: String, default: "Sending..." },
    msgSent: { type: String, default: "Sent to extension!" },
    msgNotResponding: { type: String, default: "Extension not responding." },
  }

  get extensionId() {
    return document.querySelector('meta[name="dashi-extension-id"]')?.content
  }

  async post() {
    const extId = this.extensionId
    if (!extId) {
      this.showError(this.msgNoExtensionValue)
      return
    }

    // Check if Chrome extension API is available
    if (typeof chrome === "undefined" || !chrome.runtime) {
      this.showError(this.msgNoChromeValue)
      return
    }

    const btn = this.element.querySelector("button, [data-action]")
    const originalText = btn?.textContent
    if (btn) btn.textContent = this.msgSendingValue

    try {
      // Ping extension first to check if it's reachable
      const ping = await this.sendToExtension(extId, { type: "ping" })
      console.log("[Dashi] Extension ping:", ping)

      const response = await this.sendToExtension(extId, {
        type: "post",
        platform: this.platformValue,
        text: this.textValue,
        hashtags: this.hashtagsValue,
        media_urls: this.mediaUrlsValue,
        record_type: this.recordTypeValue,
        cross_post_id: this.crossPostIdValue,
        generated_post_id: this.generatedPostIdValue,
        adaptation_id: this.adaptationIdValue,
        item_id: this.itemIdValue,
        platform_url: this.platformUrlValue,
        reel_title: this.reelTitleValue,
      })

      if (response?.ok) {
        if (btn) {
          btn.textContent = this.msgSentValue
          setTimeout(() => btn.textContent = originalText, 2000)
        }
      } else {
        this.resetBtn(btn, originalText)
        this.showError(this.msgNotRespondingValue)
      }
    } catch (err) {
      console.error("[Dashi] Post to extension failed:", err)
      this.resetBtn(btn, originalText)
      this.showError(`Extension error: ${err.message}`)
    }
  }

  sendToExtension(extensionId, message) {
    return new Promise((resolve, reject) => {
      try {
        chrome.runtime.sendMessage(extensionId, message, (response) => {
          if (chrome.runtime.lastError) {
            reject(new Error(chrome.runtime.lastError.message))
          } else {
            resolve(response)
          }
        })
      } catch (e) {
        reject(new Error(`sendMessage threw: ${e.message}`))
      }
    })
  }

  resetBtn(btn, text) {
    if (btn) btn.textContent = text
  }

  showError(msg) {
    const toast = document.createElement("div")
    toast.className = "toast toast-bottom toast-end z-50"
    const alert = document.createElement("div")
    alert.className = "alert alert-error"
    const span = document.createElement("span")
    span.textContent = msg
    alert.appendChild(span)
    toast.appendChild(alert)
    document.body.appendChild(toast)
    setTimeout(() => toast.remove(), 5000)
  }
}
