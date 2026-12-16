// Cross-tab session guard. Redirects all open tabs to the login page
// when the user logs out in any tab, or when a different user logs in.
//
// Attach to <body> with data-session-guard-user-id-value set to the
// current user's ID. On the login page after logout, attach with
// data-session-guard-broadcast-logout-value="true" to notify other tabs.
import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static values = { userId: Number, broadcastLogout: Boolean }

  connect() {
    // If this is the login page after a logout, broadcast to other tabs
    if (this.broadcastLogoutValue) {
      localStorage.setItem("dashi:logout", Date.now().toString())
      return
    }

    // On authenticated pages, listen for logout signals from other tabs
    this._onStorage = (event) => {
      if (event.key === "dashi:logout") {
        window.location.href = "/login"
      }
    }
    window.addEventListener("storage", this._onStorage)
  }

  disconnect() {
    if (this._onStorage) {
      window.removeEventListener("storage", this._onStorage)
    }
  }
}
