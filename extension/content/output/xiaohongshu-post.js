// Dashi Content Bridge — Xiaohongshu (RED) Posting Content Script
//
// Runs on creator.xiaohongshu.com/*. Two-step guided panel flow:
//
//   Step 1: Upload — attach media via file input, user clicks Next
//   Step 2: Description — fill title + body via one button, user clicks Post
//
// Xiaohongshu creator studio uses Vue.js with a TipTap (ProseMirror) rich
// text editor for the description field and a plain <input> for the title.
//
// Shared utilities (sleep, escapeHtml, isVisible, waitForElement, banner UI,
// panel styles, downloadMediaFiles, etc.) are loaded from utils.js via
// manifest before this script runs.

console.log("[Dashi] Xiaohongshu post content script loaded on", window.location.href);

const PLATFORM = "xiaohongshu";

// ── Entry Point ──────────────────────────────────────────────────────────────

chrome.runtime.sendMessage({ type: "get_pending_content", platform: PLATFORM }, async (response) => {
  if (!response?.ok || !response.content) {
    console.log("[Dashi] No pending content for Xiaohongshu");
    return;
  }

  console.log("[Dashi] Found pending content for Xiaohongshu:", response.content);
  const content = response.content;

  // Build description: body + hashtags
  let description = content.text || "";
  if (content.hashtags && content.hashtags.length > 0) {
    const tags = content.hashtags.map((t) => (t.startsWith("#") ? t : `#${t}`));
    description += "\n\n" + tags.join(" ");
  }

  // Title comes from reel_title (reused field from cross-post controller)
  const title = content.reel_title || "";

  try {
    startGuidedMode(content, title, description);
  } catch (err) {
    console.error("[Dashi] Xiaohongshu prefill error:", err);
  }
});

// ══════════════════════════════════════════════════════════════════════════════
// GUIDED MODE — 2-step panel
// ══════════════════════════════════════════════════════════════════════════════

let panel = null;
let currentStep = 0;
let stepFilled = [false, false];
let successObserverStarted = false;
let publishAttempted = false;

function startGuidedMode(content, title, description) {
  console.log("[Dashi] Starting guided Xiaohongshu post mode");
  panel = createPanel(content, title, description);
  document.body.appendChild(panel);
  startPostSuccessObserver(content);
  detectStepLoop(content, title, description);
}

function detectStepLoop(content, title, description) {
  let lastStep = 0;

  const check = () => {
    const step = detectCurrentStep();
    if (step !== lastStep) {
      lastStep = step;
      currentStep = step;
      updatePanelForStep(step, content, title, description);
    }
  };

  check();
  const interval = setInterval(check, 1000);
  const observer = new MutationObserver(() => check());
  observer.observe(document.body, { childList: true, subtree: true });

  // Clean up after 15 minutes
  setTimeout(() => {
    clearInterval(interval);
    observer.disconnect();
  }, 15 * 60 * 1000);
}

// Detect which step of the creator studio we're on.
// Step 1: Upload page — has file input but no title field
// Step 2: Description page — has the title input with placeholder "填写标题会有更多赞哦"
function detectCurrentStep() {
  const titleInput = document.querySelector('input.d-text[placeholder*="填写标题"]');
  if (titleInput && isVisible(titleInput)) return 2;

  const fileInput = document.querySelector('input.upload-input[type="file"]');
  if (fileInput) return 1;

  return 0;
}

function updatePanelForStep(step, content, title, description) {
  console.log("[Dashi] Xiao detected step:", step);

  const stepIndicator = panel.querySelector("#dashi-steps");
  const actionArea = panel.querySelector("#dashi-action");
  const statusEl = panel.querySelector("#dashi-status");

  // Update step dots
  if (stepIndicator) {
    for (let i = 1; i <= 2; i++) {
      const dot = stepIndicator.querySelector(`[data-step="${i}"]`);
      if (!dot) continue;
      if (i < step) dot.style.background = "#22c55e";
      else if (i === step) dot.style.background = "#818cf8";
      else dot.style.background = "#374151";
    }
    const label = stepIndicator.querySelector("#dashi-step-label");
    if (label) label.textContent = step > 0 ? `Step ${step} of 2` : "Waiting...";
  }

  if (!actionArea || !statusEl) return;

  if (publishAttempted) {
    showPublishDetectionState();
    return;
  }

  switch (step) {
    case 1:
      actionArea.innerHTML = stepFilled[0]
        ? `<div style="color:#22c55e;font-size:13px">Media uploaded! Click <b>Next</b> to continue.</div>`
        : `<button id="dashi-fill-btn" style="${btnStyle()}">Upload Media</button>`;
      statusEl.textContent = stepFilled[0] ? 'Click "Next" to continue' : "Ready to upload";
      if (!stepFilled[0]) {
        const btn = actionArea.querySelector("#dashi-fill-btn");
        if (btn) btn.onclick = () => fillStep1(content);
      }
      break;

    case 2:
      if (stepFilled[1]) {
        actionArea.innerHTML = `<div style="color:#22c55e;font-size:13px">All fields filled! Review and click <b>发布</b> (Post) when ready.</div>`;
        statusEl.textContent = "Ready to post";
      } else {
        actionArea.innerHTML = `
          <button id="dashi-fill-content" style="${btnStyle()}">Fill Title & Description</button>`;
        statusEl.textContent = "Fill title and description, then click Post";
        const fillBtn = actionArea.querySelector("#dashi-fill-content");
        if (fillBtn) fillBtn.onclick = () => fillTitleAndDescription(title, description);
      }
      break;

    default:
      actionArea.innerHTML = `
        <div style="color:#818cf8;font-size:13px;line-height:1.6">
          Waiting for Xiaohongshu creator studio to load...
        </div>`;
      statusEl.textContent = "Page loading...";
  }
}

// ── Step Fill Actions ────────────────────────────────────────────────────────

async function fillStep1(content) {
  const btn = panel.querySelector("#dashi-fill-btn");
  if (btn) { btn.disabled = true; btn.textContent = "Working..."; }

  try {
    const mediaUrls = content.media_urls || [];
    if (mediaUrls.length === 0) {
      updatePanelStatus("No media to upload");
      return;
    }

    // Find the file input on the page
    let fileInput = document.querySelector('input.upload-input[type="file"]');
    if (!fileInput) {
      updatePanelStatus("Could not find upload input");
      if (btn) { btn.disabled = false; btn.textContent = "Upload Media"; }
      return;
    }

    // Download all media files using shared utility
    const files = await downloadMediaFiles(mediaUrls, (i, total) => {
      updatePanelStatus(`Downloading media ${i}/${total}...`);
    });

    if (files.length === 0) {
      updatePanelStatus("Failed to download media");
      if (btn) { btn.disabled = false; btn.textContent = "Retry"; }
      return;
    }

    console.log(`[Dashi] Target file input accept: "${fileInput.accept}"`);
    updatePanelStatus("Uploading media...");
    const dt = new DataTransfer();
    for (const file of files) dt.items.add(file);
    fileInput.files = dt.files;
    fileInput.dispatchEvent(new Event("change", { bubbles: true }));

    console.log(`[Dashi] ${files.length} Xiao media file(s) attached`);
    stepFilled[0] = true;
    updatePanelForStep(1, content, "", "");
  } catch (err) {
    console.error("[Dashi] Xiao Step 1 fill error:", err);
    updatePanelStatus("Upload failed: " + err.message);
    if (btn) { btn.disabled = false; btn.textContent = "Retry"; }
  }
}

async function fillTitleAndDescription(title, description) {
  const btn = panel.querySelector("#dashi-fill-content");
  if (btn) { btn.disabled = true; btn.textContent = "Working..."; }

  try {
    updatePanelStatus("Filling title...");
    const titleFilled = await fillTitle(title);
    if (!titleFilled) {
      if (btn) { btn.disabled = false; btn.textContent = "Retry"; }
      return;
    }

    updatePanelStatus("Filling description...");
    const descriptionFilled = await fillDescription(description);
    if (!descriptionFilled) {
      if (btn) { btn.disabled = false; btn.textContent = "Retry"; }
      return;
    }

    stepFilled[1] = true;
    console.log("[Dashi] Title filled:", title);
    console.log("[Dashi] Description filled");
    updatePanelForStep(2, null, title, description);
  } catch (err) {
    console.error("[Dashi] Title and description fill error:", err);
    if (btn) { btn.disabled = false; btn.textContent = "Retry"; }
  }
}

async function fillTitle(title) {
  const titleInput = document.querySelector('input.d-text[placeholder*="填写标题"]');
  if (!titleInput) {
    updatePanelStatus("Could not find title input");
    return false;
  }

  // Vue.js reactive inputs need the native setter to trigger reactivity
  const nativeSetter = Object.getOwnPropertyDescriptor(
    HTMLInputElement.prototype, "value"
  )?.set;

  if (nativeSetter) {
    nativeSetter.call(titleInput, title);
  } else {
    titleInput.value = title;
  }

  titleInput.dispatchEvent(new Event("input", { bubbles: true }));
  titleInput.dispatchEvent(new Event("change", { bubbles: true }));
  return true;
}

async function fillDescription(description) {
  const editor = document.querySelector('div.tiptap.ProseMirror[contenteditable="true"]');
  if (!editor) {
    updatePanelStatus("Could not find description editor");
    return false;
  }

  await prefillTipTapEditor(editor, description);
  return true;
}

// ── TipTap/ProseMirror Text Insertion ────────────────────────────────────────

// TipTap uses ProseMirror under the hood. We try multiple strategies to insert
// text, since ProseMirror manages its own state and ignores direct DOM changes.
async function prefillTipTapEditor(editor, text) {
  const strategies = [
    // Strategy 1: Focus + selectAll + insertText (works on many contenteditable editors)
    async () => {
      editor.focus();
      await sleep(300);
      document.execCommand("selectAll", false, null);
      await sleep(100);
      document.execCommand("insertText", false, text);
    },
    // Strategy 2: Click to activate + insertText
    async () => {
      simulateMouseClick(editor);
      await sleep(400);
      editor.focus();
      await sleep(300);
      document.execCommand("selectAll", false, null);
      await sleep(100);
      document.execCommand("insertText", false, text);
    },
    // Strategy 3: beforeinput InputEvent (ProseMirror listens for this)
    async () => {
      editor.focus();
      await sleep(300);
      document.execCommand("selectAll", false, null);
      await sleep(100);
      editor.dispatchEvent(new InputEvent("beforeinput", {
        inputType: "insertText",
        data: text,
        bubbles: true,
        cancelable: true,
      }));
    },
  ];

  for (let i = 0; i < strategies.length; i++) {
    console.log(`[Dashi] TipTap fill strategy ${i + 1}/${strategies.length}`);
    try {
      await strategies[i]();
      await sleep(300);
      if (editor.textContent.includes(text.substring(0, 20))) {
        console.log("[Dashi] TipTap text prefilled successfully with strategy", i + 1);
        return;
      }
      console.warn(`[Dashi] Strategy ${i + 1} didn't stick`);
    } catch (err) {
      console.warn(`[Dashi] Strategy ${i + 1} threw:`, err);
    }
    await sleep(500);
  }

  // Final fallback: direct DOM manipulation
  console.warn("[Dashi] All TipTap strategies failed, using direct DOM insertion");
  const p = editor.querySelector("p");
  if (p) {
    p.innerHTML = escapeHtml(text).replace(/\n/g, "<br>");
  } else {
    editor.innerHTML = `<p>${escapeHtml(text).replace(/\n/g, "<br>")}</p>`;
  }
  editor.dispatchEvent(new Event("input", { bubbles: true }));
}

// ── Panel UI ─────────────────────────────────────────────────────────────────

function createPanel(content, title, description) {
  const el = document.createElement("div");
  el.id = "dashi-panel";

  const titlePreview = title.length > 30 ? title.substring(0, 30) + "..." : (title || "(no title)");
  const descPreview = description.length > 120 ? description.substring(0, 120) + "..." : description;
  const mediaUrls = content.media_urls || [];
  const mediaLabel = mediaUrls.length > 0
    ? (mediaUrls.some((u) => /\.(mp4|mov|avi|mkv|webm)/i.test(u)) ? "Video" : `${mediaUrls.length} image(s)`) + " ready to upload"
    : "No media";

  el.innerHTML = `
    <div id="dashi-panel-header">
      <span style="font-weight:600;font-size:14px">Dashi</span>
      <span style="display:flex;gap:6px">
        <button id="dashi-minimize" title="Minimize" style="${iconBtnStyle()}">&minus;</button>
        <button id="dashi-close" title="Dismiss" style="${iconBtnStyle()}">&times;</button>
      </span>
    </div>
    <div id="dashi-panel-body">
      <div id="dashi-steps" style="display:flex;align-items:center;gap:8px;padding:10px 14px;border-bottom:1px solid #2a2a3e">
        <span data-step="1" style="width:10px;height:10px;border-radius:50%;background:#374151"></span>
        <span data-step="2" style="width:10px;height:10px;border-radius:50%;background:#374151"></span>
        <span id="dashi-step-label" style="font-size:12px;color:#9ca3af;margin-left:auto">Detecting...</span>
      </div>
      <div style="padding:10px 14px;border-bottom:1px solid #2a2a3e;font-size:12px;max-height:140px;overflow-y:auto">
        <div style="color:#6b7280;font-size:10px;text-transform:uppercase;letter-spacing:0.5px;margin-bottom:3px">Title</div>
        <div style="color:#e0e0e0;margin-bottom:6px">${escapeHtml(titlePreview)}</div>
        <div style="color:#6b7280;font-size:10px;text-transform:uppercase;letter-spacing:0.5px;margin-bottom:3px">Description</div>
        <div style="color:#e0e0e0;margin-bottom:6px">${escapeHtml(descPreview)}</div>
        <div style="color:#6b7280;font-size:10px;text-transform:uppercase;letter-spacing:0.5px;margin-bottom:3px">Media</div>
        <div style="color:#9ca3af">${mediaLabel}</div>
      </div>
      <div id="dashi-action" style="padding:10px 14px">
        <div style="color:#9ca3af;font-size:13px">Waiting for Xiaohongshu creator studio...</div>
      </div>
      <div id="dashi-status" style="padding:6px 14px 10px;font-size:11px;color:#6b7280">
        Loading...
      </div>
    </div>
  `;

  applyPanelStyles(el);

  el.querySelector("#dashi-minimize").onclick = () => toggleMinimize(el);
  el.querySelector("#dashi-close").onclick = () => {
    el.remove();
    panel = null;
  };

  return el;
}

// Update the status line in the panel
function updatePanelStatus(text) {
  if (!panel) return;
  const statusEl = panel.querySelector("#dashi-status");
  if (statusEl) statusEl.textContent = text;
}

function showPublishDetectionState() {
  if (!panel) return;

  const actionArea = panel.querySelector("#dashi-action");
  const statusEl = panel.querySelector("#dashi-status");
  const label = panel.querySelector("#dashi-step-label");

  if (label) label.textContent = "Publishing...";
  if (actionArea) {
    actionArea.innerHTML = `
      <div style="color:#818cf8;font-size:13px;line-height:1.6">
        Waiting for Xiaohongshu to confirm the post...
      </div>`;
  }
  if (statusEl) statusEl.textContent = "Watching for 发布成功 before marking it posted in Dashi";
}

// ── Post Success Detection ───────────────────────────────────────────────────

function startPostSuccessObserver(content) {
  if (successObserverStarted) return;
  successObserverStarted = true;

  const successTexts = ["发布成功", "笔记发布成功", "发布成功啦"];
  const failureTexts = ["发布失败", "发布遇到问题", "发布出错"];

  const markPublishAttempt = (event) => {
    const target = event.target;
    const clickable = target?.closest?.('button, [role="button"], [class*="button"], [class*="btn"]');
    const text = clickable?.innerText?.trim() || target?.innerText?.trim() || "";

    if (currentStep === 2 && text.includes("发布")) {
      publishAttempted = true;
      showPublishDetectionState();
    }
  };

  const detect = () => {
    if (!publishAttempted) return null;

    const text = document.body?.innerText || "";

    if (successTexts.some((term) => text.includes(term))) {
      reportPostComplete(PLATFORM, content, { el: panel });
      return "success";
    }

    if (failureTexts.some((term) => text.includes(term))) {
      updatePanelStatus("Xiaohongshu reported publish failed. Please review the page.");
      return "failure";
    }

    return null;
  };

  const stop = () => {
    clearInterval(interval);
    observer.disconnect();
    document.removeEventListener("click", markPublishAttempt, true);
  };

  const check = () => {
    if (detect() === "success") stop();
  };

  const interval = setInterval(check, 1000);
  const observer = new MutationObserver(check);
  document.addEventListener("click", markPublishAttempt, true);
  observer.observe(document.body, { childList: true, subtree: true, characterData: true });

  check();
  setTimeout(stop, 15 * 60 * 1000);
}
