// Manages multi-select on the media library gallery. Click cards to toggle
// selection, then bulk-delete via a floating action bar at the bottom.
// Coexists with the dropzone and media-upload controllers on the same page.
//
// Usage: data-controller="media-select" on the page wrapper.
// Each selectable card gets data-media-select-target="item"
// and data-action="click->media-select#toggle"
// with data-media-select-id-param="<item_id>".
import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["item", "count", "actionBar", "idsField"]
  static values = {
    selected: { type: Array, default: [] },
    confirmMessage: { type: String, default: "Delete these photos? This cannot be undone." }
  }

  toggle(event) {
    // Don't toggle if clicking the single-item delete button
    if (event.target.closest("form[method='post']")) return

    const id = event.currentTarget.dataset.mediaSelectIdParam
    if (!id) return

    const index = this.selectedValue.indexOf(id)
    if (index === -1) {
      this.selectedValue = [...this.selectedValue, id]
    } else {
      this.selectedValue = this.selectedValue.filter(i => i !== id)
    }
  }

  // Clear all selections
  clearSelection() {
    this.selectedValue = []
  }

  // Confirm via DaisyUI modal, then submit the bulk delete form
  async bulkDelete(event) {
    if (this._confirmed) { this._confirmed = false; return }
    event.preventDefault()
    if (await window.confirmModal(this.confirmMessageValue)) {
      this._confirmed = true
      event.target.closest("form").requestSubmit()
    }
  }

  selectedValueChanged() {
    this.updateItemStyles()
    this.updateActionBar()
    this.updateHiddenFields()
  }

  updateItemStyles() {
    this.itemTargets.forEach(el => {
      const id = el.dataset.mediaSelectIdParam
      if (this.selectedValue.includes(id)) {
        el.classList.add("ring-2", "ring-primary", "ring-offset-0")
        el.classList.remove("opacity-100")
        el.classList.add("opacity-80")
      } else {
        el.classList.remove("ring-2", "ring-primary", "ring-offset-0", "opacity-80")
      }
    })
  }

  updateActionBar() {
    if (!this.hasActionBarTarget) return

    if (this.selectedValue.length > 0) {
      this.actionBarTarget.classList.remove("hidden")
      this.actionBarTarget.classList.add("flex")
    } else {
      this.actionBarTarget.classList.add("hidden")
      this.actionBarTarget.classList.remove("flex")
    }

    if (this.hasCountTarget) {
      this.countTarget.textContent = this.selectedValue.length
    }
  }

  updateHiddenFields() {
    if (!this.hasIdsFieldTarget) return

    this.idsFieldTarget.innerHTML = ""
    this.selectedValue.forEach(id => {
      const input = document.createElement("input")
      input.type = "hidden"
      input.name = "ids[]"
      input.value = id
      this.idsFieldTarget.appendChild(input)
    })
  }
}
