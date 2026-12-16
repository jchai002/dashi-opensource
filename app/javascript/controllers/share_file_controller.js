// Shares a same-origin generated media file through the native share sheet.
// Falls back to opening the file when file sharing is unavailable.
import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static values = {
    filename: String,
    title: String,
    url: String
  }

  async share(event) {
    event.preventDefault()

    this.element.disabled = true
    try {
      if (!navigator.share || typeof File === "undefined") {
        this.openFallback()
        return
      }

      const response = await fetch(this.urlValue, { credentials: "include" })
      if (!response.ok) throw new Error(`Unable to fetch file: ${response.status}`)

      const blob = await response.blob()
      const file = new File([blob], this.filenameValue, { type: blob.type || "video/mp4" })
      const shareData = { files: [file], title: this.titleValue }

      if (navigator.canShare && !navigator.canShare({ files: [file] })) {
        this.openFallback()
        return
      }

      await navigator.share(shareData)
    } catch (error) {
      if (error.name !== "AbortError") this.openFallback()
    } finally {
      this.element.disabled = false
    }
  }

  openFallback() {
    const opened = window.open(this.urlValue, "_blank", "noopener")
    if (!opened) window.location.href = this.urlValue
  }
}
