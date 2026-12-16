// Live character counter for textareas with a maximum length.
// Attach to a wrapper element with data-char-counter-max-value set.
// Targets: "input" (the textarea), "display" (the counter label).
import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["input", "display"]
  static values = { max: Number }

  update() {
    const count = this.inputTarget.value.length
    const max = this.maxValue
    this.displayTarget.textContent = `${count.toLocaleString()} / ${max.toLocaleString()}`
    this.displayTarget.classList.toggle("text-error", count >= max)
  }
}
