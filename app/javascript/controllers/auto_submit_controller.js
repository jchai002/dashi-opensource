// Submits the enclosing form automatically when a field value changes.
// Attach to a form element: data-controller="auto-submit"
// Trigger from an input: data-action="change->auto-submit#submit"
//
// For radio buttons in styled label containers, updates the visual highlight
// to match the selected option (swaps border-primary/bg-base-200 classes).
import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  submit(event) {
    // Update radio button label styling if applicable
    if (event.target.type === "radio") {
      this.element.querySelectorAll("label.flex").forEach(label => {
        label.classList.remove("border-primary", "bg-base-200")
        label.classList.add("border-base-300")
      })
      const selectedLabel = event.target.closest("label")
      if (selectedLabel) {
        selectedLabel.classList.remove("border-base-300")
        selectedLabel.classList.add("border-primary", "bg-base-200")
      }
    }

    this.element.requestSubmit()
  }
}
