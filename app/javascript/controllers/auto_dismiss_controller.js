// Auto-dismisses a toast notification after a short delay.
// Attach to the toast element: data-controller="auto-dismiss"
import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  connect() {
    setTimeout(() => {
      this.element.remove()
    }, 3000)
  }
}
