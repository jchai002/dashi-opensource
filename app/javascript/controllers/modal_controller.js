// Opens server-rendered DaisyUI dialogs when Turbo injects them.
import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  connect() {
    this.element.addEventListener("close", this.remove)
    if (typeof this.element.showModal === "function" && !this.element.open) {
      this.element.showModal()
    }
  }

  disconnect() {
    this.element.removeEventListener("close", this.remove)
  }

  close(event) {
    event.preventDefault()
    this.element.close()
  }

  remove = () => {
    this.element.remove()
  }
}
