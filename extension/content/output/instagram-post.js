// Dashi Content Bridge — Instagram Posting Content Script
//
// Runs on instagram.com/* and business.facebook.com/*. Two flows:
//
// Instagram.com — Guided 4-step panel (same for image and video):
//   1. Create new post — upload media via file input
//   2. Crop — user crops/resizes, clicks Next
//   3. Edit — user picks filter (image) or cover art (video), clicks Next
//   4. Caption — fill text via "Fill Caption" button, user clicks Share
//
// Meta Business Suite — One-shot: find composer, fill text, attach media.
//
// Shared utilities (sleep, escapeHtml, isVisible, waitForElement, banner UI,
// panel styles, downloadMediaFiles, prefillLexicalEditor, reportPostComplete,
// etc.) are loaded from utils.js via manifest before this script runs.

console.log("[Dashi] Instagram post content script loaded on", window.location.href);

const PLATFORM = "instagram";
const IS_INSTAGRAM = window.location.hostname.includes("instagram.com");

// ── Entry Point ──────────────────────────────────────────────────────────────

chrome.runtime.sendMessage({ type: "get_pending_content", platform: PLATFORM }, async (response) => {
  if (!response?.ok || !response.content) {
    console.log("[Dashi] No pending content for Instagram");
    return;
  }

  console.log("[Dashi] Found pending content for Instagram:", response.content);
  const content = response.content;

  // Build full caption: adapted text + hashtags
  let caption = content.text || "";
  if (content.hashtags && content.hashtags.length > 0) {
    const tags = content.hashtags.map((t) => (t.startsWith("#") ? t : `#${t}`));
    caption += "\n\n" + tags.join(" ");
  }

  try {
    if (IS_INSTAGRAM) {
      startGuidedMode(content, caption);
    } else {
      await handleBusinessSuite(content, caption);
    }
  } catch (err) {
    console.error("[Dashi] Instagram prefill error:", err);
  }
});

// ══════════════════════════════════════════════════════════════════════════════
// GUIDED MODE — instagram.com 3-step flow
// ══════════════════════════════════════════════════════════════════════════════

let panel = null;
let currentStep = 0;
let stepFilled = [false, false, false, false];

function startGuidedMode(content, caption) {
  console.log("[Dashi] Starting guided Instagram post mode");
  panel = createPanel(content, caption);
  document.body.appendChild(panel);
  detectStepLoop(content, caption);
}

function detectStepLoop(content, caption) {
  let lastStep = 0;

  const check = () => {
    const step = detectCurrentStep();
    if (step !== lastStep) {
      lastStep = step;
      currentStep = step;
      updatePanelForStep(step, content, caption);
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

function detectCurrentStep() {
  const dialog = document.querySelector('[role="dialog"]');
  if (!dialog) return 0;

  // Check for step 4 FIRST — "Create new post" heading appears on both
  // step 1 and step 4, so we need the caption field or location input
  // to distinguish. These elements only exist on step 4.
  const captionField = dialog.querySelector(
    'div[contenteditable="true"][aria-label*="caption" i], div[contenteditable="true"][aria-placeholder*="caption" i]'
  );
  if (captionField && isVisible(captionField)) return 4;

  const locationInput = dialog.querySelector('input[placeholder="Add location"]');
  if (locationInput && isVisible(locationInput)) return 4;

  // Detect step by dialog heading text
  const headings = dialog.querySelectorAll('[role="heading"], h1, h2');
  for (const h of headings) {
    const text = h.textContent.trim().toLowerCase();
    if (text === "create new post") return 1;
    if (text === "crop") return 2;
    if (text === "edit") return 3;
    if (text === "new reel") return 4;
  }

  return 0;
}

// Check if the dialog contains a video (for tailored step guidance)
function isVideoPost() {
  const dialog = document.querySelector('[role="dialog"]');
  if (!dialog) return false;
  return !!dialog.querySelector("video");
}

function updatePanelForStep(step, content, caption) {
  console.log("[Dashi] IG detected step:", step);

  const stepIndicator = panel.querySelector("#dashi-steps");
  const actionArea = panel.querySelector("#dashi-action");
  const statusEl = panel.querySelector("#dashi-status");

  // Update step dots
  if (stepIndicator) {
    for (let i = 1; i <= 4; i++) {
      const dot = stepIndicator.querySelector(`[data-step="${i}"]`);
      if (!dot) continue;
      if (i < step) dot.style.background = "#22c55e";
      else if (i === step) dot.style.background = "#818cf8";
      else dot.style.background = "#374151";
    }
    const label = stepIndicator.querySelector("#dashi-step-label");
    if (label) label.textContent = step > 0 ? `Step ${step} of 4` : "Waiting...";
  }

  if (!actionArea || !statusEl) return;

  switch (step) {
    case 1:
      actionArea.innerHTML = stepFilled[0]
        ? `<div style="color:#22c55e;font-size:13px">Media uploaded! Click <b>Next</b> to continue.</div>`
        : `<button id="dashi-fill-btn" style="${btnStyle()}">Upload Media</button>`;
      statusEl.textContent = stepFilled[0] ? 'Click "Next" to continue' : "Ready to upload";
      if (!stepFilled[0]) {
        const btn = actionArea.querySelector("#dashi-fill-btn");
        if (btn) btn.onclick = () => fillStep1(content, caption);
      }
      break;

    case 2:
      actionArea.innerHTML = `
        <div style="color:#818cf8;font-size:13px;line-height:1.6">
          Crop or resize as needed, then click <b>Next</b>.
        </div>`;
      statusEl.textContent = "We'll fill the caption at the end";
      stepFilled[1] = true;
      break;

    case 3:
      if (isVideoPost()) {
        actionArea.innerHTML = `
          <div style="color:#818cf8;font-size:13px;line-height:1.6">
            Choose a <b>cover image</b> and trim the video if needed, then click <b>Next</b>.
          </div>`;
      } else {
        actionArea.innerHTML = `
          <div style="color:#818cf8;font-size:13px;line-height:1.6">
            Select a <b>filter</b> if you'd like, then click <b>Next</b>.
          </div>`;
      }
      statusEl.textContent = "We'll fill the caption in the next step";
      stepFilled[2] = true;
      break;

    case 4:
      actionArea.innerHTML = stepFilled[3]
        ? `<div style="color:#22c55e;font-size:13px">Caption filled! Click <b>Share</b> to post.</div>`
        : `<button id="dashi-fill-btn" style="${btnStyle()}">Fill Caption</button>`;
      statusEl.textContent = stepFilled[3] ? 'Click "Share" to publish' : "Ready to fill caption";
      if (!stepFilled[3]) {
        const btn = actionArea.querySelector("#dashi-fill-btn");
        if (btn) btn.onclick = () => fillStep4(content, caption);
      }
      observePostSuccess(content);
      break;

    default:
      actionArea.innerHTML = `
        <div style="color:#818cf8;font-size:13px;line-height:1.6">
          <b>1.</b> Click <b>Create</b> (+) in the left menu<br>
          <b>2.</b> Select <b>Post</b> from the dropdown
        </div>`;
      statusEl.textContent = "Open the post creator to get started";
  }
}

// ── Step Fill Actions ────────────────────────────────────────────────────────

async function fillStep1(content, caption) {
  const btn = panel.querySelector("#dashi-fill-btn");
  if (btn) { btn.disabled = true; btn.textContent = "Working..."; }

  try {
    const mediaUrls = content.media_urls || [];
    if (mediaUrls.length === 0) {
      updatePanelStatus("No media to upload");
      return;
    }

    // Make sure the upload dialog is actually open before downloading media.
    // IG has multiple file inputs (stories, profile photo, etc.).
    let fileInput = findPostFileInput();
    if (!fileInput) {
      updatePanelStatus("Open the post creator first (click + → Post)");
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

    console.log(`[Dashi] ${files.length} IG media file(s) attached`);
    stepFilled[0] = true;
    // Don't force-update to step 1 — let the detection loop handle it,
    // since IG may have already transitioned to the crop/edit screen (step 2).
  } catch (err) {
    console.error("[Dashi] IG Step 1 fill error:", err);
    updatePanelStatus("Upload failed: " + err.message);
    if (btn) { btn.disabled = false; btn.textContent = "Retry"; }
  }
}

async function fillStep4(content, caption) {
  const btn = panel.querySelector("#dashi-fill-btn");
  if (btn) { btn.disabled = true; btn.textContent = "Working..."; }

  try {
    // Find the caption field — it's a Lexical contenteditable on IG web
    const captionField = await waitForElement(
      'div[contenteditable="true"][aria-label*="caption" i], div[contenteditable="true"][aria-placeholder*="caption" i]',
      5000
    );

    if (!captionField) {
      updatePanelStatus("Could not find caption field");
      if (btn) { btn.disabled = false; btn.textContent = "Retry"; }
      return;
    }

    await prefillLexicalEditor(captionField, caption);

    stepFilled[3] = true;
    updatePanelForStep(4, content, caption);
  } catch (err) {
    console.error("[Dashi] IG Step 3 fill error:", err);
    if (btn) { btn.disabled = false; btn.textContent = "Retry"; }
  }
}

// ── Panel UI ─────────────────────────────────────────────────────────────────

function createPanel(content, caption) {
  const el = document.createElement("div");
  el.id = "dashi-panel";

  const preview = caption.length > 120 ? caption.substring(0, 120) + "..." : caption;
  const hashtagPreview = (content.hashtags || []).slice(0, 5).map((t) => `#${t.replace(/^#/, "")}`).join(" ");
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
        <span data-step="3" style="width:10px;height:10px;border-radius:50%;background:#374151"></span>
        <span data-step="4" style="width:10px;height:10px;border-radius:50%;background:#374151"></span>
        <span id="dashi-step-label" style="font-size:12px;color:#9ca3af;margin-left:auto">Detecting...</span>
      </div>
      <div style="padding:10px 14px;border-bottom:1px solid #2a2a3e;font-size:12px;max-height:140px;overflow-y:auto">
        <div style="color:#6b7280;font-size:10px;text-transform:uppercase;letter-spacing:0.5px;margin-bottom:3px">Caption</div>
        <div style="color:#e0e0e0;margin-bottom:6px">${escapeHtml(preview)}</div>
        ${hashtagPreview ? `<div style="color:#6b7280;font-size:10px;text-transform:uppercase;letter-spacing:0.5px;margin-bottom:3px">Hashtags</div><div style="color:#818cf8;margin-bottom:6px">${escapeHtml(hashtagPreview)}</div>` : ""}
        <div style="color:#6b7280;font-size:10px;text-transform:uppercase;letter-spacing:0.5px;margin-bottom:3px">Media</div>
        <div style="color:#9ca3af">${mediaLabel}</div>
      </div>
      <div id="dashi-action" style="padding:10px 14px">
        <div style="color:#9ca3af;font-size:13px">Waiting for Instagram post flow...</div>
      </div>
      <div id="dashi-status" style="padding:6px 14px 10px;font-size:11px;color:#6b7280">
        Click "+" to create a new post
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

// ══════════════════════════════════════════════════════════════════════════════
// META BUSINESS SUITE — one-shot flow (unchanged)
// ══════════════════════════════════════════════════════════════════════════════

async function handleBusinessSuite(content, caption) {
  showDashiBanner("Preparing your Instagram post...");

  const composer = await waitForComposer();
  if (!composer) {
    updateBanner("Could not find the composer. Please open it manually.", true);
    return;
  }

  // Attach media first (can reset text)
  const mediaUrls = content.media_urls || [];
  if (mediaUrls.length > 0) {
    // Business Suite only supports single media upload
    await attachMediaBusinessSuite(mediaUrls[0]);
    await sleep(1000);
  }

  await prefillTextBusinessSuite(composer, caption);
  updateBanner("Post ready for review! Edit if needed, then click Publish.", false);
  observePostSuccess(content);
}

async function waitForComposer(timeoutMs = 15000) {
  const startTime = Date.now();
  while (Date.now() - startTime < timeoutMs) {
    const el = document.querySelector('div[contenteditable="true"][role="combobox"]');
    if (el && isVisible(el)) return el;

    const pagelet = document.querySelector('[data-pagelet="BusinessComposerTextEditor"]');
    if (pagelet) {
      const editable = pagelet.querySelector('[contenteditable="true"]');
      if (editable && isVisible(editable)) return editable;
    }

    const generic = document.querySelector('div[contenteditable="true"][aria-autocomplete="list"]');
    if (generic && isVisible(generic)) return generic;

    await sleep(500);
  }
  return null;
}

async function prefillTextBusinessSuite(composer, text) {
  composer.focus();
  await sleep(300);

  const existingText = composer.querySelector('[data-text="true"]');
  if (existingText && existingText.tagName !== "BR") {
    document.execCommand("selectAll", false, null);
    await sleep(100);
  }

  document.execCommand("insertText", false, text);

  await sleep(200);
  if (!composer.textContent.includes(text.substring(0, 20))) {
    const textSpan = composer.querySelector('[data-text="true"]');
    if (textSpan) {
      textSpan.textContent = text;
    } else {
      composer.textContent = text;
    }
    composer.dispatchEvent(new Event("input", { bubbles: true }));
  }
}

async function attachMediaBusinessSuite(mediaUrl) {
  try {
    const addMediaEl = findAddMediaElement();
    if (addMediaEl) {
      addMediaEl.click();
      await sleep(1000);
    }

    const startTime = Date.now();
    let fileInput = null;
    while (Date.now() - startTime < 5000) {
      fileInput = document.querySelector(
        'input[type="file"][accept*="image"], input[type="file"][accept*="video"], input[type="file"]'
      );
      if (fileInput) break;
      await sleep(500);
    }
    if (!fileInput) return;

    const mediaResponse = await new Promise((resolve) => {
      chrome.runtime.sendMessage({ type: "fetch_media", url: mediaUrl }, resolve);
    });
    if (!mediaResponse?.ok) throw new Error(mediaResponse?.error || "Failed to fetch media");

    const binary = atob(mediaResponse.base64);
    const bytes = new Uint8Array(binary.length);
    for (let i = 0; i < binary.length; i++) bytes[i] = binary.charCodeAt(i);
    const ext = mimeToExtension(mediaResponse.mimeType);
    const file = new File([bytes], `media.${ext}`, { type: mediaResponse.mimeType, lastModified: Date.now() });

    const dt = new DataTransfer();
    dt.items.add(file);
    fileInput.files = dt.files;
    fileInput.dispatchEvent(new Event("change", { bubbles: true }));
    await sleep(1000);
  } catch (err) {
    console.warn("[Dashi] IG Business Suite media attachment failed:", err);
  }
}

function findAddMediaElement() {
  const allElements = document.querySelectorAll("div, span, a, [role='button']");
  for (const el of allElements) {
    const text = el.textContent.trim().toLowerCase();
    if (text === "add photo/video" || text === "add photos/videos") {
      return el.closest('[role="button"], a, button') || el;
    }
  }
  return null;
}

// ── Shared Helpers ───────────────────────────────────────────────────────────

// Find the correct file input for the "Create new post" dialog.
// IG has multiple file inputs on the page (story, profile photo, etc.).
// The post creator input accepts both images AND video (video/mp4, video/quicktime).
function findPostFileInput() {
  const inputs = document.querySelectorAll('input[type="file"]');
  // Prefer the one inside a dialog (the post creation modal)
  const dialog = document.querySelector('[role="dialog"]');
  if (dialog) {
    const dialogInput = dialog.querySelector('input[type="file"]');
    if (dialogInput) return dialogInput;
  }
  // Otherwise, prefer the one that accepts video (the post input, not story/profile)
  for (const input of inputs) {
    const accept = (input.accept || "").toLowerCase();
    if (accept.includes("video/")) return input;
  }
  // Last resort: return any file input that has the multiple attribute (post allows multi)
  for (const input of inputs) {
    if (input.multiple) return input;
  }
  return inputs[0] || null;
}

// Click the "+" / "New post" button on IG web
async function clickCreateButton() {
  const plusSvg = document.querySelector('svg[aria-label="Plus icon"], svg[aria-label="New post"]');
  if (plusSvg) {
    const btn = plusSvg.closest('[role="button"], a, button, [tabindex="0"]');
    if (btn) {
      console.log("[Dashi] Clicking Plus icon button");
      btn.click();
      await sleep(1000);
      return;
    }
  }

  const buttons = document.querySelectorAll('[role="button"], a, button');
  for (const el of buttons) {
    const text = el.textContent.trim().toLowerCase();
    if (text === "new" || text === "create") {
      console.log("[Dashi] Clicking create button:", text);
      el.click();
      await sleep(1000);
      return;
    }
  }
}

function findButtonByText(texts, container = document) {
  const buttons = container.querySelectorAll('[role="button"], button, div[tabindex="0"]');
  for (const btn of buttons) {
    const btnText = btn.textContent.trim().toLowerCase();
    if (texts.some((t) => btnText === t)) return btn;
  }
  return null;
}

// Update the status line in the panel (local version references the local panel variable)
function updatePanelStatus(text) {
  if (!panel) return;
  const statusEl = panel.querySelector("#dashi-status");
  if (statusEl) statusEl.textContent = text;
}

// ── Post Success Detection ───────────────────────────────────────────────────

function observePostSuccess(content) {
  let hadDialog = !!document.querySelector('[role="dialog"]');

  const observer = new MutationObserver(() => {
    const alerts = document.querySelectorAll('[role="alert"], [class*="toast"]');
    for (const el of alerts) {
      const text = el.textContent.toLowerCase();
      if (text.includes("published") || text.includes("shared") || text.includes("posted")) {
        reportPostComplete(PLATFORM, content, { el: panel });
        observer.disconnect();
        return;
      }
    }

    // Instagram web: dialog closes after sharing
    if (IS_INSTAGRAM && hadDialog && !document.querySelector('[role="dialog"]')) {
      reportPostComplete(PLATFORM, content, { el: panel });
      observer.disconnect();
    }

    if (document.querySelector('[role="dialog"]')) hadDialog = true;
  });

  observer.observe(document.body, { childList: true, subtree: true });
  setTimeout(() => observer.disconnect(), 10 * 60 * 1000);
}
