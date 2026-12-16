// Toggles between mutually exclusive form panels.
// Clicking a button shows its associated panel and hides the other.
// Clicking the same button again hides all panels.
import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["editForm", "aiForm", "feedbackForm", "view"]

  showEdit() {
    if (!this.hasEditFormTarget) return
    const visible = !this.editFormTarget.classList.contains("hidden")
    this.hideAll()
    if (!visible) {
      this.editFormTarget.classList.remove("hidden")
      this.hideViews()
    }
  }

  showAi() {
    if (!this.hasAiFormTarget) return
    const visible = !this.aiFormTarget.classList.contains("hidden")
    this.hideAll()
    if (!visible) {
      this.aiFormTarget.classList.remove("hidden")
      this.hideViews()
    }
  }

  // Toggles the text feedback form. Can be clicked multiple times to
  // open/close, but only the first submitted feedback is persisted.
  showFeedback() {
    if (!this.hasFeedbackFormTarget) return
    const visible = !this.feedbackFormTarget.classList.contains("hidden")
    this.hideAll()
    if (!visible) {
      this.feedbackFormTarget.classList.remove("hidden")
      this.hideViews()
    }
  }

  hideAll() {
    if (this.hasEditFormTarget) this.editFormTarget.classList.add("hidden")
    if (this.hasAiFormTarget) this.aiFormTarget.classList.add("hidden")
    if (this.hasFeedbackFormTarget) this.feedbackFormTarget.classList.add("hidden")
    this.showViews()
  }

  hideViews() {
    this.viewTargets.forEach((target) => target.classList.add("hidden"))
  }

  showViews() {
    this.viewTargets.forEach((target) => target.classList.remove("hidden"))
  }
}
