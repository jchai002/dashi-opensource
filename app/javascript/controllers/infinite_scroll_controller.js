// Loads more items when the user scrolls near the bottom of a list.
// Uses IntersectionObserver on a sentinel element to trigger fetching
// the next page of results, then appends the returned HTML to the grid.
//
// Usage:
//   <div data-controller="infinite-scroll"
//        data-infinite-scroll-url-value="/media"
//        data-infinite-scroll-page-value="2">
//     <div data-infinite-scroll-target="grid">...items...</div>
//     <div data-infinite-scroll-target="sentinel"></div>
//   </div>
import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["grid", "sentinel"]
  static values = {
    url: String,
    page: { type: Number, default: 2 },
    loading: { type: Boolean, default: false },
    exhausted: { type: Boolean, default: false }
  }

  connect() {
    this.observer = new IntersectionObserver(
      (entries) => { if (entries[0].isIntersecting) this.loadMore() },
      { rootMargin: "200px" }
    )
    if (this.hasSentinelTarget) {
      this.observer.observe(this.sentinelTarget)
    }
  }

  disconnect() {
    this.observer?.disconnect()
  }

  async loadMore() {
    if (this.loadingValue || this.exhaustedValue) return
    this.loadingValue = true

    try {
      const url = `${this.urlValue}?page=${this.pageValue}&partial=1`
      const response = await fetch(url, {
        headers: { "X-Requested-With": "XMLHttpRequest" }
      })
      if (!response.ok) {
        this.removeSentinel()
        return
      }

      const html = await response.text()
      if (html.trim() === "") {
        this.removeSentinel()
        return
      }

      this.gridTarget.insertAdjacentHTML("beforeend", html)
      this.pageValue++

      // Re-observe sentinel so the observer fires again if it's still visible
      // (IntersectionObserver only fires on state changes, not while static)
      if (this.hasSentinelTarget) {
        this.observer.unobserve(this.sentinelTarget)
        this.observer.observe(this.sentinelTarget)
      }
    } catch {
      this.removeSentinel()
    } finally {
      this.loadingValue = false
    }
  }

  removeSentinel() {
    this.exhaustedValue = true
    if (this.hasSentinelTarget) this.sentinelTarget.remove()
  }
}
