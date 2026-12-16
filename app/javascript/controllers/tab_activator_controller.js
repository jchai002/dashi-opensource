// Watches for Turbo Stream prepend/append events inside tab content panels.
// When a new item is streamed into a tab's list, activates that tab
// automatically so the user sees the incoming message/comment/review.
//
// Usage:
//   <div data-controller="tab-activator">
//     <input type="radio" data-tab-activator-target="tab" data-list="messages_list" ... />
//     <div>
//       <div id="messages_list" data-tab-activator-target="list" ...>
//     </div>
//     ...
//   </div>
import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["tab", "list"]

  connect() {
    this.observer = new MutationObserver((mutations) => {
      for (const mutation of mutations) {
        if (mutation.type === "childList" && mutation.addedNodes.length > 0) {
          this.activateTabForList(mutation.target)
          break
        }
      }
    })

    this.listTargets.forEach((list) => {
      this.observer.observe(list, { childList: true })
    })
  }

  disconnect() {
    this.observer?.disconnect()
  }

  activateTabForList(listElement) {
    const listId = listElement.id
    const tab = this.tabTargets.find((t) => t.dataset.list === listId)
    if (tab && !tab.checked) {
      tab.checked = true
    }
  }
}
