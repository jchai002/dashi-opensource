// Handles chat UX for the Business Assistant: auto-scroll, typing indicator,
// eagerly shows user message before server responds, error state with resend.
// Supports text messages and multiple document uploads (PDF, DOCX, XLSX, CSV, TXT, MD).
// The entire page is a drop zone for file uploads.
import { Controller } from "@hotwired/stimulus"

// Map file extensions to friendly labels shown in the file preview cards
const FILE_TYPE_LABELS = {
  pdf: "PDF", docx: "Word", xlsx: "Excel",
  xls: "Excel", csv: "CSV", txt: "TXT", md: "Markdown",
  jpg: "Image", jpeg: "Image", png: "Image", webp: "Image",
}

const ACCEPTED_EXTENSIONS = Object.keys(FILE_TYPE_LABELS)

// SVG icon paths reused across preview cards and bubbles
const ICON = {
  doc: '<path fill-rule="evenodd" d="M4 4a2 2 0 012-2h4.586A2 2 0 0112 2.586L15.414 6A2 2 0 0116 7.414V16a2 2 0 01-2 2H6a2 2 0 01-2-2V4z" clip-rule="evenodd" />',
  close: '<path fill-rule="evenodd" d="M4.293 4.293a1 1 0 011.414 0L10 8.586l4.293-4.293a1 1 0 111.414 1.414L11.414 10l4.293 4.293a1 1 0 01-1.414 1.414L10 11.414l-4.293 4.293a1 1 0 01-1.414-1.414L8.586 10 4.293 5.707a1 1 0 010-1.414z" clip-rule="evenodd" />',
  error: '<path fill-rule="evenodd" d="M18 10a8 8 0 11-16 0 8 8 0 0116 0zm-7 4a1 1 0 11-2 0 1 1 0 012 0zm-1-9a1 1 0 00-1 1v4a1 1 0 102 0V6a1 1 0 00-1-1z" clip-rule="evenodd" />',
  send: '<path fill-rule="evenodd" d="M10 18a8 8 0 100-16 8 8 0 000 16zm3.707-8.707l-3-3a1 1 0 00-1.414 0l-3 3a1 1 0 001.414 1.414L9 9.414V13a1 1 0 102 0V9.414l1.293 1.293a1 1 0 001.414-1.414z" clip-rule="evenodd" />',
}

function svg(name, cls) {
  return `<svg xmlns="http://www.w3.org/2000/svg" class="${cls}" viewBox="0 0 20 20" fill="currentColor">${ICON[name]}</svg>`
}

// File preview card shown in the composer (with remove button)
function filePreviewCard(fileName, label, index, escapeFn) {
  return `
    <div class="inline-flex items-center gap-2 px-3 py-2 bg-base-200 border border-base-300 rounded-lg text-sm">
      ${svg("doc", "h-6 w-6 text-error shrink-0")}
      <div class="flex flex-col min-w-0">
        <span class="font-medium truncate max-w-[10rem]">${escapeFn(fileName)}</span>
        <span class="text-xs opacity-60">${label}</span>
      </div>
      <button type="button" class="btn btn-outline btn-xs btn-circle ms-1"
              data-action="business-assistant#removeFile" data-index="${index}">
        ${svg("close", "h-4 w-4")}
      </button>
    </div>
  `
}

// Small file chip shown in the eager chat bubble (no remove button)
function fileBubbleChip(fileName, label, escapeFn) {
  return `
    <div class="flex justify-end">
      <div class="inline-flex items-center gap-1.5 px-2 py-1 rounded-md bg-base-200 border border-base-300 text-xs opacity-80">
        ${svg("doc", "h-3.5 w-3.5 text-error shrink-0")}
        <span>${escapeFn(fileName)}</span>
        <span class="opacity-60">${label}</span>
      </div>
    </div>
  `
}

export default class extends Controller {
  static targets = [
    "messages", "form", "input", "submitBtn", "typing",
    "file", "fileList", "fileLabel", "dropOverlay"
  ]
  static values = {
    youLabel: { type: String, default: "You" },
    crawlingLabel: { type: String, default: "Crawling website..." },
    processingFilesLabel: { type: String, default: "Processing files..." },
    sendFailedLabel: { type: String, default: "Failed to send. Click to retry." },
    filesSkippedLabel: { type: String, default: "file(s) skipped — unsupported type. Accepted: PDF, Word, Excel, CSV, TXT, Markdown." },
    moreFilesLabel: { type: String, default: "more file(s)" }
  }

  connect() {
    this.pendingFiles = []

    this.scrollToBottom()
    if (this.hasInputTarget) this.inputTarget.focus()

    this.boundHandleSubmitStart = this.handleSubmitStart.bind(this)
    this.boundHandleSubmitEnd = this.handleSubmitEnd.bind(this)
    this.element.addEventListener("turbo:submit-start", this.boundHandleSubmitStart)
    this.element.addEventListener("turbo:submit-end", this.boundHandleSubmitEnd)

    this.boundDragOver = this.handleDragOver.bind(this)
    this.boundDragLeave = this.handleDragLeave.bind(this)
    this.boundDrop = this.handleDrop.bind(this)
    this.element.addEventListener("dragover", this.boundDragOver)
    this.element.addEventListener("dragleave", this.boundDragLeave)
    this.element.addEventListener("drop", this.boundDrop)

    if (this.hasFileLabelTarget && this.hasFileTarget) {
      this.boundFileClick = () => this.fileTarget.click()
      this.fileLabelTarget.addEventListener("click", this.boundFileClick)
    }
  }

  disconnect() {
    this.element.removeEventListener("turbo:submit-start", this.boundHandleSubmitStart)
    this.element.removeEventListener("turbo:submit-end", this.boundHandleSubmitEnd)
    this.element.removeEventListener("dragover", this.boundDragOver)
    this.element.removeEventListener("dragleave", this.boundDragLeave)
    this.element.removeEventListener("drop", this.boundDrop)
    if (this.boundFileClick && this.hasFileLabelTarget) {
      this.fileLabelTarget.removeEventListener("click", this.boundFileClick)
    }
  }

  // ── Drag & Drop ──────────────────────────────────────────────────────

  handleDragOver(event) {
    event.preventDefault()
    if (this.hasDropOverlayTarget) {
      this.dropOverlayTarget.classList.remove("hidden")
      this.dropOverlayTarget.classList.add("flex")
    }
  }

  handleDragLeave(event) {
    if (!this.element.contains(event.relatedTarget)) this.hideDropOverlay()
  }

  handleDrop(event) {
    event.preventDefault()
    this.hideDropOverlay()

    const dropped = Array.from(event.dataTransfer.files)
    const accepted = dropped.filter(f => this.isAcceptedFile(f))
    const rejected = dropped.length - accepted.length

    if (rejected > 0) {
      const toast = document.createElement("div")
      toast.className = "toast toast-bottom toast-end z-50"
      const alertDiv = document.createElement("div")
      alertDiv.className = "alert alert-warning"
      const span = document.createElement("span")
      span.textContent = `${rejected} ${this.filesSkippedLabelValue}`
      alertDiv.appendChild(span)
      toast.appendChild(alertDiv)
      document.body.appendChild(toast)
      setTimeout(() => toast.remove(), 5000)
    }

    accepted.forEach(f => this.addFile(f))
  }

  hideDropOverlay() {
    if (this.hasDropOverlayTarget) {
      this.dropOverlayTarget.classList.add("hidden")
      this.dropOverlayTarget.classList.remove("flex")
    }
  }

  // ── File Management ──────────────────────────────────────────────────

  filesSelected() {
    if (this.element.dataset.voiceBusy === "true") return
    if (!this.hasFileTarget) return
    Array.from(this.fileTarget.files).forEach(f => {
      if (!this.pendingFiles.some(pf => pf.name === f.name && pf.size === f.size)) {
        this.pendingFiles.push(f)
      }
    })
    this.renderFilePreviews()
    // Don't clear+reassign fileTarget.files — mobile Safari silently fails
    // to restore files via DataTransfer. The native input keeps the last
    // selection; pendingFiles is the source of truth for the preview UI.
  }

  addFile(file) {
    if (this.element.dataset.voiceBusy === "true") return
    if (this.pendingFiles.some(f => f.name === file.name && f.size === file.size)) return
    this.pendingFiles.push(file)
    this.renderFilePreviews()
    this.syncFileInput()
  }

  removeFile(event) {
    const index = parseInt(event.currentTarget.dataset.index, 10)
    this.pendingFiles.splice(index, 1)
    this.renderFilePreviews()
    this.syncFileInput()
  }

  renderFilePreviews() {
    if (!this.hasFileListTarget) return

    if (this.pendingFiles.length === 0) {
      this.fileListTarget.classList.add("hidden")
      this.fileListTarget.classList.remove("flex")
      this.fileListTarget.innerHTML = ""
      return
    }

    this.fileListTarget.classList.remove("hidden")
    this.fileListTarget.classList.add("flex")

    const first = this.pendingFiles[0]
    const ext = this.fileExtension(first.name)
    const label = FILE_TYPE_LABELS[ext] || ext.toUpperCase()
    let html = filePreviewCard(first.name, label, 0, this.escapeHtml)

    if (this.pendingFiles.length > 1) {
      const extra = this.pendingFiles.length - 1
      html += `
        <div class="inline-flex items-center px-3 py-2 text-sm opacity-60">
          +${extra} ${this.moreFilesLabelValue}
        </div>
      `
    }

    this.fileListTarget.innerHTML = html
  }

  syncFileInput() {
    if (!this.hasFileTarget) return
    const dt = new DataTransfer()
    this.pendingFiles.forEach(f => dt.items.add(f))
    this.fileTarget.files = dt.files
  }

  clearFiles() {
    this.pendingFiles = []
    this.renderFilePreviews()
    if (this.hasFileTarget) this.fileTarget.value = ""
  }

  // ── Form Submission ──────────────────────────────────────────────────

  send(event) {
    if (this.element.dataset.voiceBusy === "true") { event.preventDefault(); return }
    const content = this.inputTarget.value.trim()
    const hasFiles = this.pendingFiles.length > 0

    if (!content && !hasFiles) {
      event.preventDefault()
      return
    }

    const fileNames = this.pendingFiles.map(f => f.name)

    this.lastSentContent = content
    this.lastSentFiles = [...this.pendingFiles]
    this.pendingBubble = this.insertUserMessage(content, fileNames)

    // Do NOT touch form fields here — Turbo hasn't serialized FormData yet.
    // All cleanup (disable, clear, spinner) happens in handleSubmitStart.
  }

  // ── Eager Bubble ─────────────────────────────────────────────────────

  insertUserMessage(content, fileNames = []) {
    const wrapper = document.createElement("div")
    wrapper.id = "pending-message"
    wrapper.setAttribute("data-pending-message", "")

    let html = ""
    if (content) {
      html += `
        <div class="chat chat-end">
          <div class="chat-header">${this.youLabelValue}</div>
          <div class="chat-bubble chat-bubble-primary">${this.escapeHtml(content)}</div>
        </div>
      `
    }
    if (fileNames.length > 0) {
      const ext = this.fileExtension(fileNames[0])
      const label = FILE_TYPE_LABELS[ext] || ext.toUpperCase()
      html += fileBubbleChip(fileNames[0], label, this.escapeHtml)
      if (fileNames.length > 1) {
        const extra = fileNames.length - 1
        html += `
          <div class="flex justify-end">
            <span class="text-xs opacity-50">+${extra} ${this.moreFilesLabelValue}</span>
          </div>
        `
      }
    }
    if (fileNames.length > 0) {
      html += `
        <div class="flex justify-end">
          <span class="text-xs opacity-50">${this.processingFilesLabelValue}</span>
        </div>
      `
    } else if (content && content.match(/(?:https?:\/\/|www\.)\S+|\b\S+\.(?:com|org|net|io|ai|co|app|dev|store|shop|biz|info|me)(?:\/\S*)?/i)) {
      html += `
        <div class="flex justify-end">
          <span class="text-xs opacity-50">${this.crawlingLabelValue}</span>
        </div>
      `
    }
    wrapper.innerHTML = html

    if (this.hasTypingTarget) {
      this.messagesTarget.appendChild(this.typingTarget)
      this.messagesTarget.insertBefore(wrapper, this.typingTarget)
    } else {
      this.messagesTarget.appendChild(wrapper)
    }
    this.scrollToBottom()
    return wrapper
  }

  // ── Turbo Lifecycle ──────────────────────────────────────────────────

  // Turbo has serialized the FormData — safe to clear/disable the form now.
  handleSubmitStart() {
    this.submitBtnTarget.disabled = true
    this.inputTarget.disabled = true
    this.inputTarget.value = ""
    this.resetTextarea()
    this.clearFiles()
    this.submitBtnTarget.innerHTML = '<span class="loading loading-spinner loading-sm"></span>'

    if (this.hasTypingTarget) {
      this.typingTarget.style.display = ""
      this.scrollToBottom()
    }
  }

  handleSubmitEnd(event) {
    if (!event.detail.success) this.markFailed()
  }

  formTargetConnected() {
    this.removePendingBubble()
    this.scrollToBottom()
    if (this.hasInputTarget) this.inputTarget.focus()
    if (this.hasTypingTarget) this.typingTarget.style.display = "none"
  }

  messagesTargetConnected() {
    this.scrollToBottom()
  }

  // ── Error / Resend ───────────────────────────────────────────────────

  markFailed() {
    if (this.hasTypingTarget) this.typingTarget.style.display = "none"

    if (this.pendingBubble) {
      const footer = document.createElement("div")
      footer.className = "flex items-center gap-1 mt-1 cursor-pointer justify-end text-error"
      footer.innerHTML = `
        ${svg("error", "h-4 w-4")}
        <span class="text-xs">${this.sendFailedLabelValue}</span>
      `
      const content = this.lastSentContent
      const files = this.lastSentFiles || []
      footer.addEventListener("click", () => this.resend(content, files))
      this.pendingBubble.appendChild(footer)
      this.pendingBubble = null
    }

    if (this.hasInputTarget) {
      this.inputTarget.disabled = false
      this.inputTarget.focus()
    }
    if (this.hasSubmitBtnTarget) {
      this.submitBtnTarget.disabled = false
      this.submitBtnTarget.innerHTML = svg("send", "h-4 w-4")
    }
  }

  resend(content, files) {
    this.element.querySelector("[data-pending-message]")?.remove()
    if (this.hasInputTarget && this.hasFormTarget) {
      this.inputTarget.value = content
      // Restore files to the file input so the retry includes them
      if (files && files.length > 0) {
        this.pendingFiles = [...files]
        this.syncFileInput()
      }
      this.formTarget.requestSubmit()
    }
  }

  // ── Keyboard ─────────────────────────────────────────────────────────

  handleKeydown(event) {
    if (event.key === "Enter" && !event.shiftKey) {
      event.preventDefault()
      if (this.hasFormTarget) this.formTarget.requestSubmit()
    }
  }

  // ── Textarea Auto-Resize ──────────────────────────────────────────────

  autoResize() {
    if (!this.hasInputTarget) return
    const el = this.inputTarget
    el.style.height = "auto"
    el.style.height = Math.min(el.scrollHeight, 192) + "px"
    this.scrollToBottom()
  }

  resetTextarea() {
    if (!this.hasInputTarget) return
    this.inputTarget.style.height = "auto"
  }

  // ── Helpers ──────────────────────────────────────────────────────────

  removePendingBubble() {
    if (this.pendingBubble) {
      this.pendingBubble.remove()
      this.pendingBubble = null
    }
  }

  isAcceptedFile(file) {
    return ACCEPTED_EXTENSIONS.includes(this.fileExtension(file.name))
  }

  fileExtension(name) {
    return (name.split(".").pop() || "").toLowerCase()
  }

  escapeHtml(text) {
    const div = document.createElement("div")
    div.textContent = text
    return div.innerHTML
  }

  scrollToBottom() {
    if (this.hasMessagesTarget) {
      this.messagesTarget.scrollTop = this.messagesTarget.scrollHeight
    }
  }
}
