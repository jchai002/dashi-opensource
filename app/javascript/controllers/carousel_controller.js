// Image carousel for multi-image cross posts.
// Uses CSS transform sliding instead of display toggle for smooth animation.
import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["track", "counter"]

  connect() {
    this.index = 0
    this.total = this.track.children.length
  }

  get track() {
    return this.trackTarget
  }

  prev() {
    this.index = (this.index - 1 + this.total) % this.total
    this.slide()
  }

  next() {
    this.index = (this.index + 1) % this.total
    this.slide()
  }

  slide() {
    this.track.style.transform = `translateX(-${this.index * 100}%)`
    if (this.hasCounterTarget) {
      this.counterTarget.textContent = `${this.index + 1} / ${this.total}`
    }
  }
}
