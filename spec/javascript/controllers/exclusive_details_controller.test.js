import { describe, it, expect, afterEach } from "vitest"
import { Application } from "@hotwired/stimulus"
import ExclusiveDetailsController from "controllers/exclusive_details_controller"

let app

async function mount() {
  document.body.innerHTML = `
    <div data-controller="exclusive-details">
      <div data-exclusive-details-target="view">Generated text</div>
      <button data-action="exclusive-details#showEdit">Edit</button>
      <div class="hidden" data-exclusive-details-target="editForm">
        <input value="Generated text">
        <button data-action="exclusive-details#hideAll">Cancel</button>
      </div>
    </div>
  `

  app = Application.start(document.documentElement)
  app.register("exclusive-details", ExclusiveDetailsController)
  await new Promise((resolve) => setTimeout(resolve, 0))
}

describe("ExclusiveDetailsController", () => {
  afterEach(() => {
    app?.stop()
    app = null
  })

  it("replaces view content with the edit form and restores it on cancel", async () => {
    await mount()

    const view = document.querySelector("[data-exclusive-details-target='view']")
    const form = document.querySelector("[data-exclusive-details-target='editForm']")

    document.querySelector("button").click()
    expect(view.classList.contains("hidden")).toBe(true)
    expect(form.classList.contains("hidden")).toBe(false)

    form.querySelector("button").click()
    expect(view.classList.contains("hidden")).toBe(false)
    expect(form.classList.contains("hidden")).toBe(true)
  })
})
