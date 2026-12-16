import { describe, it, expect, beforeEach, vi } from "vitest"
import { limitFilesForUpload } from "utils/upload_limit"
import { showToasts } from "utils/toast"

vi.mock("utils/toast", () => ({
  showToasts: vi.fn()
}))

function files(count) {
  return Array.from({ length: count }, (_, i) => ({ name: `photo-${i + 1}.jpg` }))
}

describe("limitFilesForUpload", () => {
  beforeEach(() => {
    showToasts.mockClear()
  })

  it("keeps only the first 8 files and warns the user", () => {
    const limited = limitFilesForUpload(
      files(10),
      8,
      "Only the first 8 images can be uploaded at a time."
    )

    expect(limited.map((file) => file.name)).toEqual([
      "photo-1.jpg",
      "photo-2.jpg",
      "photo-3.jpg",
      "photo-4.jpg",
      "photo-5.jpg",
      "photo-6.jpg",
      "photo-7.jpg",
      "photo-8.jpg"
    ])
    expect(showToasts).toHaveBeenCalledWith([
      { message: "Only the first 8 images can be uploaded at a time.", cls: "alert-warning" }
    ])
  })

  it("leaves files alone when the count is within the limit", () => {
    const uploadFiles = files(8)

    expect(limitFilesForUpload(uploadFiles, 8, "limit")).toEqual(uploadFiles)
    expect(showToasts).not.toHaveBeenCalled()
  })
})
