// Renders multiple alerts inside a single DaisyUI toast container so they
// stack vertically instead of overlapping. Auto-dismisses after 4 seconds.
export function showToasts(alerts) {
  const toast = document.createElement("div")
  toast.className = "toast toast-bottom toast-end z-50"
  toast.innerHTML = alerts
    .map(a => `<div class="alert ${a.cls}"><span>${a.message}</span></div>`)
    .join("")
  document.body.appendChild(toast)
  setTimeout(() => toast.remove(), 4000)
}
