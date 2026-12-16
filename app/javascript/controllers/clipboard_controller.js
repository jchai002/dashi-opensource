// Copies text to clipboard and shows "Copied!" feedback on the button.
// Usage: data-controller="clipboard" data-clipboard-text-value="..."
//        data-action="click->clipboard#copy"
import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static values = {
    text: String,
    copiedLabel: { type: String, default: "Copied!" }
  }

  copy() {
    navigator.clipboard.writeText(this.textValue).then(() => {
      const original = this.element.textContent
      this.element.textContent = this.copiedLabelValue
      setTimeout(() => { this.element.textContent = original }, 2000)
    })
  }
}
