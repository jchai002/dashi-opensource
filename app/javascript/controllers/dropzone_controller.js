// Full-page drag-and-drop overlay for image uploads. Shows a visual overlay
// when files are dragged over the page, then delegates to a configurable
// callback on drop. Includes a thin progress bar at the top of the page
// that sibling controllers can show/hide during upload.
//
// Usage:
//   <div data-controller="dropzone" data-action="dropzone:files->some-controller#handleFiles">
//     <div data-dropzone-target="overlay" class="hidden ...">...</div>
//     <div data-dropzone-target="progressBar" class="hidden ..."></div>
//     ...
//   </div>
//
// On drop, dispatches a "dropzone:files" custom event with detail.files
// containing the accepted image File objects.
import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["overlay", "progressBar"]

  connect() {
    this.boundDragOver = this.handleDragOver.bind(this)
    this.boundDragLeave = this.handleDragLeave.bind(this)
    this.boundDrop = this.handleDrop.bind(this)
    this.element.addEventListener("dragover", this.boundDragOver)
    this.element.addEventListener("dragleave", this.boundDragLeave)
    this.element.addEventListener("drop", this.boundDrop)
  }

  disconnect() {
    this.element.removeEventListener("dragover", this.boundDragOver)
    this.element.removeEventListener("dragleave", this.boundDragLeave)
    this.element.removeEventListener("drop", this.boundDrop)
  }

  handleDragOver(event) {
    event.preventDefault()
    if (this.hasOverlayTarget) {
      this.overlayTarget.classList.remove("hidden")
      this.overlayTarget.classList.add("flex")
    }
  }

  handleDragLeave(event) {
    if (!this.element.contains(event.relatedTarget)) this.hideOverlay()
  }

  handleDrop(event) {
    event.preventDefault()
    event.stopPropagation()
    this.hideOverlay()

    const files = Array.from(event.dataTransfer.files).filter(f =>
      f.type.startsWith("image/")
    )
    if (files.length === 0) return

    this.dispatch("files", { detail: { files } })
  }

  hideOverlay() {
    if (this.hasOverlayTarget) {
      this.overlayTarget.classList.add("hidden")
      this.overlayTarget.classList.remove("flex")
    }
  }

  showProgress() {
    if (this.hasProgressBarTarget) {
      this.progressBarTarget.classList.remove("hidden")
    }
  }

  hideProgress() {
    if (this.hasProgressBarTarget) {
      this.progressBarTarget.classList.add("hidden")
    }
  }
}
