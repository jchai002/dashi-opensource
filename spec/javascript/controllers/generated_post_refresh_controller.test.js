import { describe, it, expect, afterEach, vi } from "vitest"
import { Application } from "@hotwired/stimulus"
import GeneratedPostRefreshController from "controllers/generated_post_refresh_controller"

let app

async function mount(version = "1.0") {
  document.body.innerHTML = `
    <turbo-frame id="generated_post_1_show_content"
                 data-controller="generated-post-refresh"
                 data-generated-post-refresh-url-value="/posts/1/show_content"
                 data-generated-post-refresh-version-value="${version}"
                 data-generated-post-refresh-interval-value="3000">
      <span>Rendering</span>
    </turbo-frame>
  `
  app = Application.start(document.documentElement)
  app.register("generated-post-refresh", GeneratedPostRefreshController)
  await new Promise((resolve) => setTimeout(resolve, 0))
}

describe("GeneratedPostRefreshController", () => {
  afterEach(() => {
    app?.stop()
    app = null
    vi.restoreAllMocks()
  })

  it("replaces the frame when the server returns a newer version", async () => {
    vi.spyOn(window, "fetch").mockResolvedValue({
      ok: true,
      text: async () => `
        <turbo-frame id="generated_post_1_show_content"
                     data-generated-post-refresh-version-value="2.0">
          <span>Ready</span>
        </turbo-frame>
      `
    })

    await mount()
    await new Promise((resolve) => setTimeout(resolve, 0))

    expect(document.querySelector("turbo-frame").dataset.generatedPostRefreshVersionValue).toBe("2.0")
    expect(document.body.textContent).toContain("Ready")
  })

  it("keeps the current frame when the version has not changed", async () => {
    vi.spyOn(window, "fetch").mockResolvedValue({
      ok: true,
      text: async () => `
        <turbo-frame id="generated_post_1_show_content"
                     data-generated-post-refresh-version-value="1.0">
          <span>Ready</span>
        </turbo-frame>
      `
    })

    await mount()
    await new Promise((resolve) => setTimeout(resolve, 0))

    expect(document.body.textContent).toContain("Rendering")
  })
})
