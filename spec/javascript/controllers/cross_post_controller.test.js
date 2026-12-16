import { describe, it, expect, afterEach, vi } from "vitest"
import { Application } from "@hotwired/stimulus"
import CrossPostController from "controllers/cross_post_controller"

let app

async function mount(attributes) {
  document.body.innerHTML = `
    <meta name="dashi-extension-id" content="test-extension">
    <div data-controller="cross-post" ${attributes}>
      <button data-action="cross-post#post">Post via Browser</button>
    </div>
  `
  app = Application.start(document.documentElement)
  app.register("cross-post", CrossPostController)
  await new Promise((resolve) => setTimeout(resolve, 0))
}

function installChromeMock(messages) {
  globalThis.chrome = {
    runtime: {
      sendMessage: vi.fn((_extensionId, message, callback) => {
        messages.push(message)
        callback({ ok: true })
      })
    }
  }
}

describe("CrossPostController", () => {
  afterEach(() => {
    app?.stop()
    app = null
    delete globalThis.chrome
    vi.restoreAllMocks()
  })

  it("sends generated post identity to the extension", async () => {
    const messages = []
    installChromeMock(messages)
    await mount(`
      data-cross-post-platform-value="xiaohongshu"
      data-cross-post-text-value="caption"
      data-cross-post-hashtags-value='["tag"]'
      data-cross-post-media-urls-value='["/media/1"]'
      data-cross-post-record-type-value="generated_post"
      data-cross-post-generated-post-id-value="42"
      data-cross-post-item-id-value="42"
    `)

    document.querySelector("button").click()
    await new Promise((resolve) => setTimeout(resolve, 0))

    const postMessage = messages.find((message) => message.type === "post")
    expect(postMessage.record_type).toBe("generated_post")
    expect(postMessage.generated_post_id).toBe(42)
    expect(postMessage.item_id).toBe(42)
  })

  it("sends cross post identity to the extension", async () => {
    const messages = []
    installChromeMock(messages)
    await mount(`
      data-cross-post-platform-value="instagram"
      data-cross-post-text-value="caption"
      data-cross-post-hashtags-value='[]'
      data-cross-post-media-urls-value='[]'
      data-cross-post-record-type-value="cross_post"
      data-cross-post-cross-post-id-value="12"
      data-cross-post-adaptation-id-value="30"
      data-cross-post-item-id-value="12"
    `)

    document.querySelector("button").click()
    await new Promise((resolve) => setTimeout(resolve, 0))

    const postMessage = messages.find((message) => message.type === "post")
    expect(postMessage.record_type).toBe("cross_post")
    expect(postMessage.cross_post_id).toBe(12)
    expect(postMessage.adaptation_id).toBe(30)
  })
})
