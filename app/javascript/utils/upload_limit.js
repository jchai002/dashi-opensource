import { showToasts } from "utils/toast"

export function limitFilesForUpload(files, uploadLimit, uploadLimitMessage) {
  const allFiles = Array.from(files)
  if (allFiles.length <= uploadLimit) return allFiles

  showToasts([{ message: uploadLimitMessage, cls: "alert-warning" }])
  return allFiles.slice(0, uploadLimit)
}
