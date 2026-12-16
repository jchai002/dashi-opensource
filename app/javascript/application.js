// Configure your import map in config/importmap.rb. Read more: https://github.com/rails/importmap-rails
import "@hotwired/turbo-rails"
import "controllers"

// DaisyUI modal confirm — shared by Turbo confirm and Stimulus controllers.
// Returns a Promise<boolean>. Usage: `if (await confirmModal("message")) { ... }`
window.confirmModal = (message) => {
  const dialog = document.createElement("dialog")
  dialog.className = "modal"

  // Build DOM nodes instead of innerHTML to prevent XSS via message content
  const box = document.createElement("div")
  box.className = "modal-box"
  const p = document.createElement("p")
  p.className = "py-4"
  p.textContent = message
  const actions = document.createElement("div")
  actions.className = "modal-action"
  const cancelBtn = document.createElement("button")
  cancelBtn.className = "btn btn-outline"
  cancelBtn.dataset.action = "cancel"
  cancelBtn.textContent = document.querySelector('meta[name="i18n-cancel"]')?.content || "Cancel"
  const confirmBtn = document.createElement("button")
  confirmBtn.className = "btn btn-error"
  confirmBtn.dataset.action = "confirm"
  confirmBtn.textContent = document.querySelector('meta[name="i18n-confirm"]')?.content || "Confirm"
  actions.append(cancelBtn, confirmBtn)
  box.append(p, actions)

  const backdrop = document.createElement("form")
  backdrop.method = "dialog"
  backdrop.className = "modal-backdrop"
  const backdropBtn = document.createElement("button")
  backdropBtn.textContent = "close"
  backdrop.appendChild(backdropBtn)

  dialog.append(box, backdrop)
  document.body.appendChild(dialog)

  return new Promise((resolve) => {
    confirmBtn.addEventListener("click", () => {
      dialog.close()
      dialog.remove()
      resolve(true)
    })
    cancelBtn.addEventListener("click", () => {
      dialog.close()
      dialog.remove()
      resolve(false)
    })
    backdropBtn.addEventListener("click", () => {
      dialog.remove()
      resolve(false)
    })
    dialog.showModal()
  })
}

// Replace native confirm() dialogs with the DaisyUI modal.
// Turbo calls this for any element with data-turbo-confirm.
Turbo.config.forms.confirm = (message, _element) => confirmModal(message)

// Close open <details> dropdowns (DaisyUI menu) on outside click.
document.addEventListener("click", (e) => {
  document.querySelectorAll(".navbar details[open]").forEach((el) => {
    if (!el.contains(e.target)) el.removeAttribute("open")
  })
})
