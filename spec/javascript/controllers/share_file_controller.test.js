import { describe, it, expect, afterEach, vi } from "vitest"
import { Application } from "@hotwired/stimulus"
import ShareFileController from "controllers/share_file_controller"

let app

async function mount() {
  document.body.innerHTML = `
    <button data-controller="share-file"
            data-share-file-url-value="/rails/active_storage/blobs/proxy/video.mp4"
            data-share-file-filename-value="post-video.mp4"
            data-share-file-title-value="Generated post"
            data-action="share-file#share">
      Share / Save video
    </button>
  `

  app = Application.start(document.documentElement)
  app.register("share-file", ShareFileController)
  await new Promise((resolve) => setTimeout(resolve, 0))
}

function setNavigatorShare({ share, canShare } = {}) {
  Object.defineProperty(window.navigator, "share", {
    configurable: true,
    value: share
  })
  Object.defineProperty(window.navigator, "canShare", {
    configurable: true,
    value: canShare
  })
}

describe("ShareFileController", () => {
  afterEach(() => {
    app?.stop()
    app = null
    vi.restoreAllMocks()
    delete window.navigator.share
    delete window.navigator.canShare
  })

  it("shares fetched files through the native share sheet", async () => {
    const share = vi.fn().mockResolvedValue(undefined)
    const canShare = vi.fn().mockReturnValue(true)
    setNavigatorShare({ share, canShare })
    vi.spyOn(window, "fetch").mockResolvedValue({
      ok: true,
      blob: async () => new Blob(["video"], { type: "video/mp4" })
    })

    await mount()
    document.querySelector("button").click()
    await new Promise((resolve) => setTimeout(resolve, 0))
    await new Promise((resolve) => setTimeout(resolve, 0))

    expect(fetch).toHaveBeenCalledWith(
      "/rails/active_storage/blobs/proxy/video.mp4",
      { credentials: "include" }
    )
    expect(canShare).toHaveBeenCalled()
    expect(share).toHaveBeenCalled()
    const shareData = share.mock.calls[0][0]
    expect(shareData.title).toBe("Generated post")
    expect(shareData.files[0].name).toBe("post-video.mp4")
  })

  it("opens the file when native sharing is unavailable", async () => {
    setNavigatorShare({ share: undefined, canShare: undefined })
    const open = vi.spyOn(window, "open").mockReturnValue({})
    const fetch = vi.spyOn(window, "fetch")

    await mount()
    document.querySelector("button").click()

    expect(fetch).not.toHaveBeenCalled()
    expect(open).toHaveBeenCalledWith(
      "/rails/active_storage/blobs/proxy/video.mp4",
      "_blank",
      "noopener"
    )
  })
})
