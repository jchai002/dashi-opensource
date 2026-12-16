// Manages photo selection state in the media picker grid on the new post form.
// Tracks selected media item IDs, enforces max selection, updates hidden form
// fields + visual indicators. Also handles inline file uploads: saves photos to
// the media library via AJAX, injects thumbnails into the grid, and auto-selects them.
// New uploads are always prepended so they appear first in the grid.
//
// Usage: data-controller="media-picker" on the form element.
// Each selectable thumbnail gets data-action="click->media-picker#toggle"
// and data-media-picker-id-param="<media_item_id>".
import { Controller } from "@hotwired/stimulus"
import { showToasts } from "utils/toast"
import { limitFilesForUpload } from "utils/upload_limit"

export default class extends Controller {
  static targets = ["item", "count", "hiddenFields", "grid", "fileInput", "uploadBtn", "uploadTooltip", "emptyState", "submitBtn", "platformGroup", "loadMoreBtn", "loadMoreWrapper"]
  static values = {
    selected: { type: Array, default: [] },
    max: { type: Number, default: 20 },
    uploadLimit: { type: Number, default: 8 },
    uploadLimitMessage: { type: String, default: "Only the first 8 images can be uploaded at a time." },
    dupMessage: { type: String, default: "duplicate(s) already in your library — skipped." },
    uploadedMessage: { type: String, default: "photo(s) uploaded." }
  }

  connect() {
    this.checkReady()
    this.updateUploadButtonState()
  }

  // Called when platform radio buttons change
  platformChanged() {
    this.checkReady()
  }

  toggle(event) {
    const id = event.currentTarget.dataset.mediaPickerIdParam
    if (!id) return

    const index = this.selectedValue.indexOf(id)
    if (index === -1) {
      if (this.selectedValue.length >= this.maxValue) return
      this.selectedValue = [...this.selectedValue, id]
    } else {
      this.selectedValue = this.selectedValue.filter(i => i !== id)
    }
  }

  // Upload files from the file input button
  async upload() {
    const input = this.fileInputTarget
    if (!input.files || input.files.length === 0) return
    if (this.tooManyFilesSelected()) return

    this.uploadBtnTarget.classList.add("loading")
    this.uploadBtnTarget.disabled = true

    try {
      await this.uploadFiles(Array.from(input.files))
      input.value = ""
    } finally {
      this.uploadBtnTarget.classList.remove("loading")
      this.updateUploadButtonState()
    }
  }

  fileSelectionChanged() {
    this.updateUploadButtonState()
  }

  // Handle files from the dropzone controller's custom event
  handleDrop(event) {
    const files = event.detail?.files
    if (!files || files.length === 0) return
    this.uploadFiles(files)
  }

  // Fetch next page of media items and append to the grid.
  // Uses offset-based pagination so the page size used here (server's PER_PAGE=10)
  // doesn't need to match the initial load size (MEDIA_PICKER_PER_PAGE=20).
  async loadMore() {
    if (!this.hasLoadMoreBtnTarget) return

    this.loadMoreBtnTarget.classList.add("loading")
    this.loadMoreBtnTarget.disabled = true

    try {
      const currentCount = this.gridTarget.querySelectorAll("[data-media-picker-id-param]").length
      const response = await fetch(`/media?offset=${currentCount}&partial=1&picker=1`, {
        headers: { "X-CSRF-Token": document.querySelector('meta[name="csrf-token"]')?.content }
      })

      if (!response.ok) throw new Error("Failed to load")

      const html = await response.text()

      if (html.trim() === "") {
        // No more items
        this.loadMoreWrapperTarget.remove()
        return
      }

      this.gridTarget.insertAdjacentHTML("beforeend", html)

      // Check if we got a full page — if not, no more items
      const temp = document.createElement("div")
      temp.innerHTML = html
      if (temp.children.length < 10) {
        this.loadMoreWrapperTarget.remove()
      } else {
        this.loadMoreBtnTarget.classList.remove("loading")
        this.loadMoreBtnTarget.disabled = false
      }

      // Re-apply selection styles to newly added items
      this.updateItemStyles()
    } catch (e) {
      console.error("Load more error:", e)
      this.loadMoreBtnTarget.classList.remove("loading")
      this.loadMoreBtnTarget.disabled = false
    }
  }

  // Shared upload logic — POSTs files to media library, prepends thumbnails,
  // auto-selects them, and shows dedup toast if needed.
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

      // Ensure grid exists — create if first upload and grid wasn't rendered
      let grid = this.hasGridTarget ? this.gridTarget : null
      if (!grid) {
        grid = document.createElement("div")
        grid.classList.add("grid", "grid-cols-3", "sm:grid-cols-4", "md:grid-cols-5", "gap-2")
        grid.dataset.mediaPickerTarget = "grid"
        this.hiddenFieldsTarget.before(grid)
      }

      // Prepend each uploaded item to the grid (newest first) and auto-select
      const newIds = []
      const firstChild = grid.firstChild
      for (const item of data.items) {
        // Skip items already in the grid (dedup returned existing item)
        if (grid.querySelector(`[data-media-picker-id-param="${item.id}"]`)) {
          newIds.push(String(item.id))
          continue
        }

        newIds.push(String(item.id))

        const div = document.createElement("div")
        div.className = "relative aspect-square cursor-pointer rounded-lg overflow-hidden transition-all"
        div.dataset.mediaPickerTarget = "item"
        div.dataset.action = "click->media-picker#toggle"
        div.dataset.mediaPickerIdParam = String(item.id)

        const img = document.createElement("img")
        img.src = item.thumbnail_url
        img.className = "w-full h-full object-cover"
        img.loading = "lazy"
        img.alt = `Media ${item.id}`

        div.appendChild(img)
        grid.insertBefore(div, firstChild)
      }

      // Auto-select newly uploaded items
      this.selectedValue = [...new Set([...newIds, ...this.selectedValue])].slice(0, this.maxValue)

      // Show toasts — collect into one container so they stack, not overlap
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

  // Returns the dropzone controller on a child element (if present).
  get dropzone() {
    const el = this.element.querySelector("[data-controller~='dropzone']")
    return el ? this.application.getControllerForElementAndIdentifier(el, "dropzone") : null
  }

  // Stimulus callback when selectedValue changes — update UI
  selectedValueChanged() {
    this.updateItemStyles()
    this.updateCount()
    this.updateHiddenFields()
    this.checkReady()
  }

  updateItemStyles() {
    this.itemTargets.forEach(el => {
      const id = el.dataset.mediaPickerIdParam
      if (this.selectedValue.includes(id)) {
        el.classList.add("ring-2", "ring-primary", "ring-offset-0")
        el.classList.remove("opacity-70")
      } else {
        el.classList.remove("ring-2", "ring-primary", "ring-offset-0")
        if (this.selectedValue.length > 0) {
          el.classList.add("opacity-70")
        } else {
          el.classList.remove("opacity-70")
        }
      }
    })
  }

  updateCount() {
    if (this.hasCountTarget) {
      this.countTarget.textContent = this.selectedValue.length
    }
  }

  updateHiddenFields() {
    if (!this.hasHiddenFieldsTarget) return

    this.hiddenFieldsTarget.innerHTML = ""
    this.selectedValue.forEach(id => {
      const input = document.createElement("input")
      input.type = "hidden"
      input.name = "generated_post[media_item_ids][]"
      input.value = id
      this.hiddenFieldsTarget.appendChild(input)
    })
  }

  // Enable/disable the submit button based on photo + platform selection.
  checkReady() {
    if (!this.hasSubmitBtnTarget) return
    const hasPhotos = this.selectedValue.length > 0
    const hasPlatform = this.hasPlatformGroupTarget
      ? this.platformGroupTarget.querySelector("input:checked") !== null
      : true
    this.submitBtnTarget.disabled = !(hasPhotos && hasPlatform)
  }

}
