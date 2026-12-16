// Shared utilities for Dashi content scripts (FB, IG, TikTok).
// Loaded before each platform-specific script via manifest content_scripts.
// All functions are global — no module system in content scripts.

// ── Core Helpers ────────────────────────────────────────────────────────────

function sleep(ms) {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

function escapeHtml(str) {
  const div = document.createElement("div");
  div.textContent = str;
  return div.innerHTML;
}

function isVisible(el) {
  // offsetParent is null for elements inside position:fixed containers
  // (like FB/IG modal dialogs), so fall back to getBoundingClientRect.
  if (el.offsetParent !== null && el.offsetHeight > 0) return true;
  const rect = el.getBoundingClientRect();
  return rect.width > 0 && rect.height > 0;
}

function mimeToExtension(mime) {
  const map = {
    "video/mp4": "mp4", "video/quicktime": "mov", "video/x-matroska": "mkv",
    "video/webm": "webm", "video/x-m4v": "m4v", "video/avi": "avi",
    "image/jpeg": "jpg", "image/png": "png", "image/webp": "webp",
    "image/gif": "gif", "image/heic": "heic", "image/avif": "avif",
  };
  return map[mime] || mime.split("/")[1] || "bin";
}

// ── DOM Observation ─────────────────────────────────────────────────────────

// Shared detection loop: polls + MutationObserver to call detectFn repeatedly.
// When detectFn returns a value !== the previous one, onChangeFn fires.
// Returns a stop() function. Auto-stops after 15 minutes.
function observeDOM(detectFn, onChangeFn) {
  let lastValue = null;

  const check = () => {
    const value = detectFn();
    if (value !== lastValue) {
      lastValue = value;
      onChangeFn(value);
    }
  };

  check();
  const interval = setInterval(check, 1000);
  const observer = new MutationObserver(() => check());
  observer.observe(document.body, { childList: true, subtree: true });

  const stop = () => {
    clearInterval(interval);
    observer.disconnect();
  };
  setTimeout(stop, 15 * 60 * 1000);
  return stop;
}

// Find the Facebook Create Post / Create Reel composer dialog.
// FB often has multiple [role="dialog"] elements (messenger, notifications).
// This checks aria-label and heading text to find the right one.
function findComposerDialog() {
  const dialogs = document.querySelectorAll('[role="dialog"]');

  // First pass: look for composer-specific signals (reliable)
  for (const dialog of dialogs) {
    const ariaLabel = (dialog.getAttribute("aria-label") || "").toLowerCase();
    if (ariaLabel.includes("create post") || ariaLabel.includes("create a post") || ariaLabel.includes("create reel")) {
      return dialog;
    }
    const headings = dialog.querySelectorAll('h2, [role="heading"]');
    for (const h of headings) {
      const text = h.textContent.trim().toLowerCase();
      if (text === "create post" || text === "create reel") return dialog;
    }
  }

  // Second pass: dialog with a Lexical editor (more specific than any contenteditable)
  for (const dialog of dialogs) {
    if (dialog.querySelector('div[contenteditable="true"][data-lexical-editor="true"]')) return dialog;
  }

  // Last resort: dialog with any contenteditable that also has a "post" button
  for (const dialog of dialogs) {
    if (!dialog.querySelector('[contenteditable="true"]')) continue;
    const buttons = dialog.querySelectorAll('[role="button"], button');
    for (const btn of buttons) {
      const label = (btn.getAttribute("aria-label") || btn.textContent || "").toLowerCase().trim();
      if (label === "post" || label === "publish" || label === "share") return dialog;
    }
  }

  return null;
}

// ── DOM Helpers ─────────────────────────────────────────────────────────────

// Poll for an element matching a CSS selector until it appears and is visible.
async function waitForElement(selector, timeoutMs = 5000) {
  const startTime = Date.now();
  while (Date.now() - startTime < timeoutMs) {
    const el = document.querySelector(selector);
    if (el && isVisible(el)) return el;
    await sleep(500);
  }
  return null;
}

// Place the browser cursor inside an editor's <p> element using Selection API.
// Needed because Lexical/Draft.js ignore .focus() without a real selection.
function placeCursorInEditor(editor) {
  editor.focus();
  const p = editor.querySelector("p");
  const target = p || editor;
  const range = document.createRange();
  range.selectNodeContents(target);
  range.collapse(false); // collapse to end
  const sel = window.getSelection();
  sel.removeAllRanges();
  sel.addRange(range);
}

// Dispatch realistic mouse events at the center of an element.
function simulateMouseClick(el) {
  const rect = el.getBoundingClientRect();
  const x = rect.left + rect.width / 2;
  const y = rect.top + rect.height / 2;
  const opts = { bubbles: true, cancelable: true, clientX: x, clientY: y, view: window };
  el.dispatchEvent(new MouseEvent("mousedown", opts));
  el.dispatchEvent(new MouseEvent("mouseup", opts));
  el.dispatchEvent(new MouseEvent("click", opts));
}

// ── Media Helpers ───────────────────────────────────────────────────────────

// Convert WebP image bytes to JPEG using the browser's Canvas API.
// Some platforms (Instagram, Facebook) reject WebP uploads.
async function convertWebpToJpeg(webpBytes, quality = 0.92) {
  const blob = new Blob([webpBytes], { type: "image/webp" });
  const url = URL.createObjectURL(blob);
  try {
    const img = new Image();
    await new Promise((resolve, reject) => {
      img.onload = resolve;
      img.onerror = reject;
      img.src = url;
    });
    const canvas = document.createElement("canvas");
    canvas.width = img.naturalWidth;
    canvas.height = img.naturalHeight;
    canvas.getContext("2d").drawImage(img, 0, 0);
    const jpegBlob = await new Promise((resolve) => canvas.toBlob(resolve, "image/jpeg", quality));
    const buffer = await jpegBlob.arrayBuffer();
    return { bytes: new Uint8Array(buffer) };
  } finally {
    URL.revokeObjectURL(url);
  }
}

// Download a media file via the background script (content scripts can't
// cross-origin fetch). Returns { bytes, mimeType, filename } or null.
async function downloadMedia(url, index = 0) {
  const mediaResponse = await new Promise((resolve) => {
    chrome.runtime.sendMessage({ type: "fetch_media", url }, resolve);
  });
  if (!mediaResponse?.ok) {
    console.warn(`[Dashi] Failed to download media:`, mediaResponse?.error);
    return null;
  }

  let binary = atob(mediaResponse.base64);
  let bytes = new Uint8Array(binary.length);
  for (let j = 0; j < binary.length; j++) bytes[j] = binary.charCodeAt(j);
  let mimeType = mediaResponse.mimeType;
  let ext = mimeToExtension(mimeType);

  // Convert WebP to JPEG for broader platform compatibility
  if (mimeType === "image/webp") {
    const converted = await convertWebpToJpeg(bytes);
    bytes = converted.bytes;
    mimeType = "image/jpeg";
    ext = "jpg";
    console.log(`[Dashi] Converted WebP → JPEG (${bytes.length} bytes)`);
  }

  const urlFilename = url.split("/").pop()?.split("?")[0];
  let filename = urlFilename && /\.\w+$/.test(urlFilename) ? urlFilename : `media-${Date.now()}-${index}.${ext}`;
  // Fix extension if we converted
  if (mimeType === "image/jpeg" && !filename.match(/\.jpe?g$/i)) {
    filename = filename.replace(/\.\w+$/, ".jpg");
  }

  return { bytes, mimeType, filename };
}

// Download multiple media URLs and return an array of File objects.
async function downloadMediaFiles(urls, onProgress) {
  const files = [];
  for (let i = 0; i < urls.length; i++) {
    if (onProgress) onProgress(i + 1, urls.length);
    const result = await downloadMedia(urls[i], i);
    if (!result) continue;
    files.push(new File([result.bytes], result.filename, {
      type: result.mimeType, lastModified: Date.now()
    }));
    console.log(`[Dashi] Downloaded ${result.filename} (${result.bytes.length} bytes)`);
  }
  return files;
}

// ── Banner UI ───────────────────────────────────────────────────────────────
// Simple floating notification bar for one-shot flows (no step panel).

let _bannerEl = null;

function showDashiBanner(text) {
  _bannerEl = document.createElement("div");
  _bannerEl.id = "dashi-banner";
  _bannerEl.style.cssText = `
    position: fixed; top: 12px; right: 12px; z-index: 99999;
    background: #1a1a2e; color: #e0e0e0; padding: 12px 20px;
    border-radius: 10px; font-size: 14px; font-family: system-ui, sans-serif;
    box-shadow: 0 4px 20px rgba(0,0,0,0.3); max-width: 360px;
    display: flex; align-items: center; gap: 10px;
  `;
  _bannerEl.innerHTML = `<span style="font-size:18px">📋</span> <span>${text}</span>`;
  document.body.appendChild(_bannerEl);
}

function updateBanner(text, isError = false) {
  if (!_bannerEl) return;
  _bannerEl.querySelector("span:last-child").textContent = text;
  _bannerEl.querySelector("span:first-child").textContent = isError ? "⚠️" : "✅";
  if (isError) _bannerEl.style.background = "#2e1a1a";
}

function removeBanner() {
  _bannerEl?.remove();
  _bannerEl = null;
}

// ── Panel UI ────────────────────────────────────────────────────────────────
// Floating sidebar panel for guided multi-step flows (FB reels, IG posts).

function btnStyle() {
  return `
    display:block;width:100%;padding:8px 12px;border:none;border-radius:8px;
    background:#4f46e5;color:#fff;font-size:13px;font-weight:500;cursor:pointer;
    font-family:inherit;
  `.replace(/\n/g, "");
}

function iconBtnStyle() {
  return `
    background:none;border:none;color:#9ca3af;cursor:pointer;font-size:16px;
    padding:2px 4px;line-height:1;font-family:inherit;
  `.replace(/\n/g, "");
}

function applyPanelStyles(el) {
  el.style.cssText = `
    position: fixed; top: 80px; right: 16px; z-index: 99999;
    width: 280px; background: #1a1a2e; color: #e0e0e0;
    border-radius: 12px; font-family: system-ui, -apple-system, sans-serif;
    box-shadow: 0 8px 32px rgba(0,0,0,0.4); overflow: hidden;
    transition: all 0.2s ease;
  `;
  const header = el.querySelector("#dashi-panel-header");
  if (header) {
    header.style.cssText = `
      display: flex; justify-content: space-between; align-items: center;
      padding: 10px 14px; background: #12122a; border-bottom: 1px solid #2a2a3e;
    `;
  }
}

function toggleMinimize(el) {
  const body = el.querySelector("#dashi-panel-body");
  const btn = el.querySelector("#dashi-minimize");
  if (body.style.display === "none") {
    body.style.display = "block";
    btn.textContent = "\u2212";
    el.style.width = "280px";
  } else {
    body.style.display = "none";
    btn.textContent = "+";
    el.style.width = "140px";
  }
}

// ── Post Success ────────────────────────────────────────────────────────────

// Watch for Facebook/IG post success signals (alert text, URL change).
// Calls onSuccess() once detected, then stops observing.
function observePostSuccess(onSuccess) {
  const observer = new MutationObserver(() => {
    const alerts = document.querySelectorAll('[role="alert"], [class*="toast"]');
    for (const el of alerts) {
      const text = el.textContent.toLowerCase();
      if (text.includes("published") || text.includes("shared") || text.includes("posted")) {
        onSuccess();
        observer.disconnect();
        return;
      }
    }

    if (window.location.href.includes("/latest/home") && !document.querySelector('[contenteditable="true"]')) {
      onSuccess();
      observer.disconnect();
    }
  });

  observer.observe(document.body, { childList: true, subtree: true });
  setTimeout(() => observer.disconnect(), 10 * 60 * 1000);
}

function reportPostComplete(platform, content, panelRef, cleanupFn) {
  console.log(`[Dashi] ${platform} post appears successful, reporting to background`);
  chrome.runtime.sendMessage({
    type: "post_complete",
    platform: platform,
    record_type: content.record_type,
    cross_post_id: content.cross_post_id,
    generated_post_id: content.generated_post_id,
    item_id: content.item_id,
    adaptation_id: content.adaptation_id,
  });

  if (panelRef && panelRef.el) {
    const actionArea = panelRef.el.querySelector("#dashi-action");
    const statusEl = panelRef.el.querySelector("#dashi-status");
    if (actionArea) actionArea.innerHTML = `<div style="color:#22c55e;font-size:14px;font-weight:600">Posted successfully!</div>`;
    if (statusEl) statusEl.textContent = "Dashi has recorded this post.";
    setTimeout(() => { panelRef.el?.remove(); panelRef.el = null; }, 5000);
  } else {
    updateBanner(`Posted to ${platform}! Dashi has recorded it.`, false);
    setTimeout(() => removeBanner(), 5000);
  }
}

// ── Text Prefill ────────────────────────────────────────────────────────────
// Multi-strategy text insertion for Lexical/Draft.js editors.

async function prefillLexicalEditor(editor, text) {
  const strategies = [
    // Strategy 1: Selection API + insertText
    async () => {
      placeCursorInEditor(editor);
      await sleep(300);
      document.execCommand("selectAll", false, null);
      await sleep(100);
      document.execCommand("insertText", false, text);
    },
    // Strategy 2: Simulate mouse click + insertText
    async () => {
      simulateMouseClick(editor);
      await sleep(400);
      editor.focus();
      await sleep(300);
      document.execCommand("selectAll", false, null);
      await sleep(100);
      document.execCommand("insertText", false, text);
    },
    // Strategy 3: beforeinput InputEvent (Lexical listens for this)
    async () => {
      placeCursorInEditor(editor);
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
    console.log(`[Dashi] Text fill strategy ${i + 1}/${strategies.length}`);
    try {
      await strategies[i]();
      await sleep(300);
      if (editor.textContent.includes(text.substring(0, 20))) {
        console.log("[Dashi] Text prefilled successfully with strategy", i + 1);
        return;
      }
      console.warn(`[Dashi] Strategy ${i + 1} didn't stick`);
    } catch (err) {
      console.warn(`[Dashi] Strategy ${i + 1} threw:`, err);
    }
    await sleep(500);
  }

  // Final fallback: direct DOM manipulation
  console.warn("[Dashi] All strategies failed, using direct DOM insertion");
  const p = editor.querySelector("p");
  if (p) {
    p.innerHTML = `<span data-lexical-text="true">${escapeHtml(text)}</span>`;
  } else {
    editor.textContent = text;
  }
  editor.dispatchEvent(new Event("input", { bubbles: true }));
}
