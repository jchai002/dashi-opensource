// Handles file uploads on the media library page via AJAX — both drag-and-drop
// and the regular upload button. Prepends thumbnails to the gallery grid and
// shows stacked toasts for success/dedup counts. No full-page navigation.
//
// Usage: data-controller="media-upload" on the page wrapper.
// Targets: form, fileInput, grid, emptyState.
import { Controller } from "@hotwired/stimulus"
import { showToasts } from "utils/toast"
import { limitFilesForUpload } from "utils/upload_limit"

export default class extends Controller {
  static targets = ["fileInput", "form", "uploadBtn", "uploadTooltip", "grid", "emptyState"]
  static values = {
    uploadLimit: { type: Number, default: 8 },
    uploadLimitMessage: { type: String, default: "Only the first 8 images can be uploaded at a time." },
    dupMessage: { type: String, default: "duplicate(s) already in your library — skipped." },
    uploadedMessage: { type: String, default: "photo(s) uploaded." }
  }

  connect() {
    // Intercept form submit so the button uses the same AJAX path as drop
    this.boundHandleSubmit = this.handleSubmit.bind(this)
    this.formTarget.addEventListener("submit", this.boundHandleSubmit)
    this.updateUploadButtonState()
  }

  disconnect() {
    if (this.hasFormTarget) {
      this.formTarget.removeEventListener("submit", this.boundHandleSubmit)
    }
  }

  // Button click — grab files from the input and upload via AJAX
  async handleSubmit(event) {
    event.preventDefault()
    const input = this.fileInputTarget
    if (!input.files || input.files.length === 0) return
    if (this.tooManyFilesSelected()) return
    await this.uploadFiles(Array.from(input.files))
    input.value = ""
    this.updateUploadButtonState()
  }

  fileSelectionChanged() {
    this.updateUploadButtonState()
  }

  // Drag-and-drop — receives files from the dropzone controller
  async handleDrop(event) {
    const files = event.detail?.files
    if (!files || files.length === 0) return
    await this.uploadFiles(files)
  }

  // Shared upload logic for both button and drop paths
  async uploadFiles(files) {
    files = this.limitFiles(files)
    if (files.length === 0) return

    this.dropzone?.showProgress()

    const formData = new FormData()
    for (const file of files) {
      formData.append("files[]", file)
    }

    try {
      const response = await fetch("/media", {
        method: "POST",
        headers: {
          "X-CSRF-Token": document.querySelector('meta[name="csrf-token"]')?.content,
          "Accept": "application/json"
        },
        body: formData
      })

      if (!response.ok) throw new Error("Upload failed")

      const data = await response.json()

      // Hide empty state if present
      if (this.hasEmptyStateTarget) {
        this.emptyStateTarget.remove()
      }

      // Ensure grid exists — create one after the upload area if empty library
      let grid = this.hasGridTarget ? this.gridTarget : null
      if (!grid) {
        grid = document.createElement("div")
        grid.classList.add("grid", "grid-cols-2", "sm:grid-cols-3", "md:grid-cols-4", "lg:grid-cols-5", "gap-3")
        grid.dataset.mediaUploadTarget = "grid"
        grid.dataset.infiniteScrollTarget = "grid"
        const uploadArea = this.formTarget.closest("[data-controller~='dropzone']")
        uploadArea.after(grid)
      }

      // Prepend server-rendered cards (identical to _item_card partial)
      if (data.cards_html) {
        grid.insertAdjacentHTML("afterbegin", data.cards_html)
      }

      // Show toasts for upload results — collect alerts into one toast container
      // so DaisyUI stacks them vertically instead of overlapping.
      const alerts = []
      if (data.new_count > 0) {
        alerts.push({ message: `${data.new_count} ${this.uploadedMessageValue}`, cls: "alert-success" })
      }
      if (data.dup_count > 0) {
        alerts.push({ message: `${data.dup_count} ${this.dupMessageValue}`, cls: "alert-warning" })
      }
      if (alerts.length > 0) showToasts(alerts)
    } catch (e) {
      console.error("Upload error:", e)
    } finally {
      this.dropzone?.hideProgress()
    }
  }

  limitFiles(files) {
    return limitFilesForUpload(files, this.uploadLimitValue, this.uploadLimitMessageValue)
  }

  tooManyFilesSelected() {
    return this.hasFileInputTarget &&
      this.fileInputTarget.files &&
      this.fileInputTarget.files.length > this.uploadLimitValue
  }

  updateUploadButtonState() {
    const overLimit = this.tooManyFilesSelected()

    if (this.hasUploadBtnTarget) {
      this.uploadBtnTarget.disabled = overLimit
    }

    if (this.hasUploadTooltipTarget) {
      this.uploadTooltipTarget.classList.toggle("tooltip", overLimit)
      this.uploadTooltipTarget.classList.toggle("tooltip-warning", overLimit)
      this.uploadTooltipTarget.dataset.tip = overLimit ? this.uploadLimitMessageValue : ""
    }
  }

  get dropzone() {
    const el = this.element.querySelector("[data-controller~='dropzone']")
    return el ? this.application.getControllerForElementAndIdentifier(el, "dropzone") : null
  }
}
