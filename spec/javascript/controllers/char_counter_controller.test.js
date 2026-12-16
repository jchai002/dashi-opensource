import { describe, it, expect, beforeEach } from "vitest"
import { Application } from "@hotwired/stimulus"
import CharCounterController from "controllers/char_counter_controller"

function mount(maxValue) {
  document.body.innerHTML = `
    <div data-controller="char-counter" data-char-counter-max-value="${maxValue}">
      <textarea data-char-counter-target="input" data-action="input->char-counter#update"></textarea>
      <span data-char-counter-target="display"></span>
    </div>
  `
  const app = Application.start(document.documentElement)
  app.register("char-counter", CharCounterController)
  return new Promise((resolve) => setTimeout(resolve, 0))
}

describe("CharCounterController", () => {
  beforeEach(async () => {
    await mount(100)
  })

  it("updates the display on input", async () => {
    const textarea = document.querySelector("textarea")
    const display = document.querySelector("[data-char-counter-target='display']")

    textarea.value = "hello"
    textarea.dispatchEvent(new Event("input", { bubbles: true }))
    await new Promise((r) => setTimeout(r, 0))

    expect(display.textContent).toBe("5 / 100")
  })

  it("adds error class at max length", async () => {
    const textarea = document.querySelector("textarea")
    const display = document.querySelector("[data-char-counter-target='display']")

    textarea.value = "a".repeat(100)
    textarea.dispatchEvent(new Event("input", { bubbles: true }))
    await new Promise((r) => setTimeout(r, 0))

    expect(display.classList.contains("text-error")).toBe(true)
  })

  it("removes error class below max", async () => {
    const textarea = document.querySelector("textarea")
    const display = document.querySelector("[data-char-counter-target='display']")

    textarea.value = "a".repeat(100)
    textarea.dispatchEvent(new Event("input", { bubbles: true }))

    textarea.value = "a".repeat(50)
    textarea.dispatchEvent(new Event("input", { bubbles: true }))
    await new Promise((r) => setTimeout(r, 0))

    expect(display.classList.contains("text-error")).toBe(false)
  })
})
