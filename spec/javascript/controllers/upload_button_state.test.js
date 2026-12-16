import { describe, it, expect, afterEach } from "vitest"
import { Application } from "@hotwired/stimulus"
import MediaPickerController from "controllers/media_picker_controller"
import MediaUploadController from "controllers/media_upload_controller"

let app

function fakeFiles(count) {
  return Array.from({ length: count }, (_, i) => ({ name: `photo-${i + 1}.jpg` }))
}

function setFiles(input, files) {
  Object.defineProperty(input, "files", {
    value: files,
    configurable: true
  })
  input.dispatchEvent(new Event("change", { bubbles: true }))
}

async function mountMediaPicker() {
  document.body.innerHTML = `
    <div data-controller="media-picker"
         data-media-picker-upload-limit-value="8"
         data-media-picker-upload-limit-message-value="Only the first 8 images can be uploaded at a time.">
      <input data-media-picker-target="fileInput"
             data-action="change->media-picker#fileSelectionChanged">
      <div data-media-picker-target="uploadTooltip">
        <button data-media-picker-target="uploadBtn">Upload</button>
      </div>
    </div>
  `
  app = Application.start(document.documentElement)
  app.register("media-picker", MediaPickerController)
  await new Promise((resolve) => setTimeout(resolve, 0))
}

async function mountMediaUpload() {
  document.body.innerHTML = `
    <div data-controller="media-upload"
         data-media-upload-upload-limit-value="8"
         data-media-upload-upload-limit-message-value="Only the first 8 images can be uploaded at a time.">
      <form data-media-upload-target="form">
        <input data-media-upload-target="fileInput"
               data-action="change->media-upload#fileSelectionChanged">
        <div data-media-upload-target="uploadTooltip">
          <button data-media-upload-target="uploadBtn">Upload</button>
        </div>
      </form>
    </div>
  `
  app = Application.start(document.documentElement)
  app.register("media-upload", MediaUploadController)
  await new Promise((resolve) => setTimeout(resolve, 0))
}

function expectUploadBlocked(identifier) {
  const input = document.querySelector(`[data-${identifier}-target="fileInput"]`)
  const button = document.querySelector(`[data-${identifier}-target="uploadBtn"]`)
  const tooltip = document.querySelector(`[data-${identifier}-target="uploadTooltip"]`)

  setFiles(input, fakeFiles(9))
  expect(button.disabled).toBe(true)
  expect(tooltip.classList.contains("tooltip")).toBe(true)
  expect(tooltip.dataset.tip).toBe("Only the first 8 images can be uploaded at a time.")

  setFiles(input, fakeFiles(8))
  expect(button.disabled).toBe(false)
  expect(tooltip.classList.contains("tooltip")).toBe(false)
  expect(tooltip.dataset.tip).toBe("")
}

describe("upload button state", () => {
  afterEach(() => {
    app?.stop()
    app = null
  })

  it("blocks generated post file picker uploads over the 8 image limit", async () => {
    await mountMediaPicker()
    expectUploadBlocked("media-picker")
  })

  it("blocks media library file picker uploads over the 8 image limit", async () => {
    await mountMediaUpload()
    expectUploadBlocked("media-upload")
  })
})
