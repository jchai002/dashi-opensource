// Dashi Content Bridge — Facebook Posting Content Script
//
// Runs on facebook.com/* and business.facebook.com/*. Two modes:
//
// Simple mode (text-only, text+image):
//   Guided panel: waits for user to open composer, then shows a button to
//   upload images and fill text. After images are uploaded, uses our file
//   names (alt="media-...") as anchors to find the correct textbox.
//
// Reel mode (video):
//   Delegated to facebook-reel.js (loaded after this file).
//   This file provides shared composer helpers that both modes use.

console.log("[Dashi] Facebook post content script loaded on", window.location.href);

const PLATFORM = "facebook";

// ── Entry Point ──────────────────────────────────────────────────────────────

chrome.runtime.sendMessage({ type: "get_pending_content", platform: PLATFORM }, async (response) => {
  if (!response?.ok || !response.content) {
    console.log("[Dashi] No pending content for Facebook");
    return;
  }

  console.log("[Dashi] Found pending content for Facebook:", response.content);
  const content = response.content;

  // Build full post text: adapted text + hashtags
  let postText = content.text || "";
  if (content.hashtags && content.hashtags.length > 0) {
    const tags = content.hashtags.map((t) => (t.startsWith("#") ? t : `#${t}`));
    postText += "\n\n" + tags.join(" ");
  }

  // Detect if this is a video post based on any media URL looking like video
  const mediaUrls = content.media_urls || [];
  const looksLikeVideo = mediaUrls.some(
    (url) => /\.(mp4|mov|avi|mkv|webm)/i.test(url) || url.includes("video")
  );

  if (mediaUrls.length > 0 && looksLikeVideo) {
    // Reel mode — handled by facebook-reel.js
    startReelMode(content, postText);
  } else {
    startSimpleMode(content, postText);
  }
});

// ══════════════════════════════════════════════════════════════════════════════
// SIMPLE MODE — guided panel for text-only and text+image posts
// ══════════════════════════════════════════════════════════════════════════════

let _postPanel = null;
let _postFilled = false;

function startSimpleMode(content, postText) {
  console.log("[Dashi] Starting guided simple post mode");

  _postPanel = createPostPanel(content, postText);
  document.body.appendChild(_postPanel);

  detectComposerLoop(content, postText);
}

// Poll for the Create Post dialog to appear. Once detected, show the
// "Fill Post" button. This lets the user open the composer themselves.
function detectComposerLoop(content, postText) {
  observeDOM(
    () => {
      if (_postFilled) return "filled";
      const dialog = findComposerDialog();
      return dialog && dialog.querySelector('[contenteditable="true"]') ? "ready" : "waiting";
    },
    (state) => {
      if (state !== "filled") updatePostPanel(state === "ready", content, postText);
    }
  );
}

function updatePostPanel(composerDetected, content, postText) {
  if (!_postPanel) return;
  const actionArea = _postPanel.querySelector("#dashi-action");
  const statusEl = _postPanel.querySelector("#dashi-status");
  if (!actionArea || !statusEl) return;

  const mediaUrls = content.media_urls || [];
  const hasMedia = mediaUrls.length > 0;

  if (_postFilled) {
    actionArea.innerHTML = `<div style="color:#22c55e;font-size:13px">Post filled! Review and click <b>Post</b>.</div>`;
    statusEl.textContent = "Ready to publish";
  } else if (composerDetected) {
    const label = hasMedia ? "Upload Images & Fill Text" : "Fill Text";
    actionArea.innerHTML = `<button id="dashi-fill-btn" style="${btnStyle()}">${label}</button>`;
    statusEl.textContent = "Composer detected — click the button above";
    const btn = actionArea.querySelector("#dashi-fill-btn");
    if (btn) btn.onclick = () => fillPost(content, postText);
  } else {
    actionArea.innerHTML = `<div style="color:#9ca3af;font-size:13px">Open the <b>Create Post</b> dialog to get started.</div>`;
    statusEl.textContent = 'Click "What\'s on your mind?" on Facebook';
  }
}

async function fillPost(content, postText) {
  const btn = _postPanel?.querySelector("#dashi-fill-btn");
  if (btn) { btn.disabled = true; btn.textContent = "Working..."; }

  const statusEl = _postPanel?.querySelector("#dashi-status");

  try {
    const mediaUrls = content.media_urls || [];

    // Step 1: Upload images if any
    if (mediaUrls.length > 0) {
      if (statusEl) statusEl.textContent = "Uploading images...";
      await attachMultipleMedia(mediaUrls);
      await sleep(1500);
    }

    // Step 2: Find the right textbox and fill text.
    // After images are uploaded, FB may show multiple contenteditable divs.
    // Use our uploaded images (alt="media-...") as anchor to find the
    // textbox that's a sibling of the media container.
    if (statusEl) statusEl.textContent = "Filling text...";
    const editor = await findPostEditor(mediaUrls.length > 0);
    if (!editor) {
      if (btn) { btn.disabled = false; btn.textContent = "Retry"; }
      if (statusEl) statusEl.textContent = "Could not find the text editor — try again";
      return;
    }

    await prefillLexicalEditor(editor, postText);

    _postFilled = true;
    updatePostPanel(true, content, postText);
    startPostSuccessObserver(content);
  } catch (err) {
    console.error("[Dashi] Fill post error:", err);
    if (btn) { btn.disabled = false; btn.textContent = "Retry"; }
    if (statusEl) statusEl.textContent = "Something went wrong — try again";
  }
}

// Find the correct textbox after images have been uploaded.
// Uses our uploaded image filenames (alt="media-...") to anchor the search.
async function findPostEditor(hasImages, timeoutMs = 8000) {
  const startTime = Date.now();

  while (Date.now() - startTime < timeoutMs) {
    const dialogEl = findComposerDialog();
    if (!dialogEl) { await sleep(500); continue; }

    if (hasImages) {
      const mediaGroup = dialogEl.querySelector('[aria-label="Attached media"]');
      if (mediaGroup) {
        const parent = mediaGroup.parentElement;
        if (parent) {
          const editor = parent.querySelector('div[contenteditable="true"][data-lexical-editor="true"]');
          if (editor && isVisible(editor)) {
            console.log("[Dashi] Found editor as sibling of Attached media");
            return editor;
          }
        }
      }
    }

    // Fallback: Lexical editor inside dialog
    const lexical = dialogEl.querySelector('div[contenteditable="true"][data-lexical-editor="true"]');
    if (lexical && isVisible(lexical)) return lexical;

    // Fallback: role="textbox"
    const textbox = dialogEl.querySelector('div[contenteditable="true"][role="textbox"]');
    if (textbox && isVisible(textbox)) return textbox;

    // Last resort: any contenteditable
    const any = dialogEl.querySelector('div[contenteditable="true"]');
    if (any && isVisible(any)) return any;

    await sleep(500);
  }

  console.warn("[Dashi] Post editor not found after timeout");
  return null;
}

// ── Post Panel UI ────────────────────────────────────────────────────────────

function createPostPanel(content, postText) {
  const el = document.createElement("div");
  el.id = "dashi-panel";

  const preview = postText.length > 120 ? postText.substring(0, 120) + "..." : postText;
  const hashtagPreview = (content.hashtags || []).slice(0, 5).map((t) => `#${t.replace(/^#/, "")}`).join(" ");
  const mediaUrls = content.media_urls || [];

  el.innerHTML = `
    <div id="dashi-panel-header">
      <span style="font-weight:600;font-size:14px">Dashi</span>
      <span style="display:flex;gap:6px">
        <button id="dashi-minimize" title="Minimize" style="${iconBtnStyle()}">&minus;</button>
        <button id="dashi-close" title="Dismiss" style="${iconBtnStyle()}">&times;</button>
      </span>
    </div>
    <div id="dashi-panel-body">
      <div style="padding:10px 14px;border-bottom:1px solid #2a2a3e;font-size:12px;max-height:140px;overflow-y:auto">
        <div style="color:#6b7280;font-size:10px;text-transform:uppercase;letter-spacing:0.5px;margin-bottom:3px">Post text</div>
        <div style="color:#e0e0e0;margin-bottom:6px">${escapeHtml(preview)}</div>
        ${hashtagPreview ? `<div style="color:#6b7280;font-size:10px;text-transform:uppercase;letter-spacing:0.5px;margin-bottom:3px">Hashtags</div><div style="color:#818cf8;margin-bottom:6px">${escapeHtml(hashtagPreview)}</div>` : ""}
        ${mediaUrls.length > 0 ? `<div style="color:#6b7280;font-size:10px;text-transform:uppercase;letter-spacing:0.5px;margin-bottom:3px">Media</div><div style="color:#9ca3af">${mediaUrls.length} image(s) ready to upload</div>` : ""}
      </div>
      <div id="dashi-action" style="padding:10px 14px">
        <div style="color:#9ca3af;font-size:13px">Detecting composer...</div>
      </div>
      <div id="dashi-status" style="padding:6px 14px 10px;font-size:11px;color:#6b7280">
        Open the Create Post dialog
      </div>
    </div>
  `;

  applyPanelStyles(el);

  el.querySelector("#dashi-minimize").onclick = () => toggleMinimize(el);
  el.querySelector("#dashi-close").onclick = () => {
    el.remove();
    _postPanel = null;
  };

  return el;
}

// ── Post Success Detection ───────────────────────────────────────────────────

function startPostSuccessObserver(content) {
  observePostSuccess(() => {
    reportPostComplete(PLATFORM, content, { el: _postPanel });
    _postPanel = null;
  });
}

// ══════════════════════════════════════════════════════════════════════════════
// SHARED COMPOSER HELPERS — used by both simple mode and facebook-reel.js
// ══════════════════════════════════════════════════════════════════════════════

// Wait for a composer editor to appear. Used by reel mode (step 1).
// Returns the contenteditable element, or null on timeout.
async function waitForComposer(timeoutMs = 20000) {
  const startTime = Date.now();

  while (Date.now() - startTime < timeoutMs) {
    const dialog = findComposerDialog();
    if (dialog) {
      const editor = dialog.querySelector('div[contenteditable="true"][data-lexical-editor="true"]')
        || dialog.querySelector('div[contenteditable="true"][role="textbox"]')
        || dialog.querySelector('div[contenteditable="true"]');
      if (editor && isVisible(editor)) return editor;
    }

    // Meta Business Suite composer (no dialog wrapper)
    const combobox = document.querySelector('div[contenteditable="true"][role="combobox"]');
    if (combobox && isVisible(combobox)) return combobox;

    const pagelet = document.querySelector('[data-pagelet="BusinessComposerTextEditor"]');
    if (pagelet) {
      const editable = pagelet.querySelector('[contenteditable="true"]');
      if (editable && isVisible(editable)) return editable;
    }

    await sleep(500);
  }

  console.warn("[Dashi] Composer not found after timeout");
  return null;
}

// ── Media Attachment ─────────────────────────────────────────────────────────

// Attach a single media file to the composer. Used by both simple mode
// (image posts) and reel mode (video upload in step 1).
// Returns true on success, false on failure.
async function attachMedia(mediaUrl) {
  try {
    console.log("[Dashi] Downloading media:", mediaUrl);

    const result = await downloadMedia(mediaUrl);
    if (!result) throw new Error("Failed to download media");

    const isVideo = result.mimeType.startsWith("video/");
    const file = new File([result.bytes], result.filename, { type: result.mimeType, lastModified: Date.now() });
    console.log(`[Dashi] Media file: ${result.filename}, type: ${result.mimeType}, size: ${result.bytes.length} bytes`);

    // Try finding file input already in the DOM before clicking anything.
    let fileInput = findFileInput(isVideo);
    if (!fileInput) {
      fileInput = findComposerFileInput();
    }
    if (!fileInput) {
      // Last resort: click Photo/Video to reveal the hidden file input
      const addMediaEl = findAddMediaElement();
      if (addMediaEl) {
        console.log("[Dashi] Clicking media button to reveal file input");
        addMediaEl.click();
        await sleep(1000);
      }
      fileInput = await waitForFileInput(isVideo);
    }

    if (!fileInput) {
      console.warn("[Dashi] No file input found for media attachment");
      return false;
    }

    console.log("[Dashi] Using file input with accept:", fileInput.getAttribute("accept"));

    const dt = new DataTransfer();
    dt.items.add(file);
    fileInput.files = dt.files;
    fileInput.dispatchEvent(new Event("change", { bubbles: true }));
    fileInput.dispatchEvent(new Event("input", { bubbles: true }));

    console.log("[Dashi] Media attached");
    await sleep(1000);
    return true;
  } catch (err) {
    console.warn("[Dashi] Media attachment failed:", err);
    return false;
  }
}

async function attachMultipleMedia(urls) {
  if (!urls || urls.length === 0) return;

  if (urls.length === 1) {
    await attachMedia(urls[0]);
    return;
  }

  try {
    const statusEl = _postPanel?.querySelector("#dashi-status");

    const files = await downloadMediaFiles(urls, (current, total) => {
      if (statusEl) statusEl.textContent = `Downloading image ${current}/${total}...`;
    });

    if (files.length === 0) {
      console.warn("[Dashi] No media files downloaded");
      return;
    }

    // Try to find the file input already in the DOM before clicking anything.
    // Clicking Photo/Video opens FB's media picker UI which we want to avoid.
    let fileInput = findComposerFileInput();
    if (!fileInput) {
      fileInput = findFileInput(false);
    }
    if (!fileInput) {
      // Last resort: click Photo/Video to reveal the hidden file input
      const addMediaEl = findAddMediaElement();
      if (addMediaEl) {
        console.log("[Dashi] Clicking Photo/Video button to reveal file input");
        addMediaEl.click();
        await sleep(1500);
      }
      fileInput = findComposerFileInput() || await waitForFileInput(false);
    }
    if (!fileInput) {
      console.warn("[Dashi] No file input found for multi-image upload");
      return;
    }

    console.log(`[Dashi] Using file input: accept="${fileInput.accept}", multiple=${fileInput.multiple}`);

    const dt = new DataTransfer();
    for (const file of files) dt.items.add(file);
    fileInput.files = dt.files;
    fileInput.dispatchEvent(new Event("change", { bubbles: true }));
    fileInput.dispatchEvent(new Event("input", { bubbles: true }));

    console.log(`[Dashi] ${files.length} media files attached via file input`);

    // Fallback: if file input didn't work, try drag-and-drop on the composer
    await sleep(2000);
    const dialog = findComposerDialog();
    const hasMedia = dialog && (dialog.querySelector('img[src*="blob:"]') || dialog.querySelector('video'));
    if (!hasMedia && dialog) {
      console.log("[Dashi] File input didn't trigger upload, trying drag-and-drop");
      const dropTarget = dialog.querySelector('[role="presentation"]') || dialog;
      const dropDt = new DataTransfer();
      for (const file of files) dropDt.items.add(file);

      dropTarget.dispatchEvent(new DragEvent("dragenter", { bubbles: true, dataTransfer: dropDt }));
      dropTarget.dispatchEvent(new DragEvent("dragover", { bubbles: true, dataTransfer: dropDt }));
      dropTarget.dispatchEvent(new DragEvent("drop", { bubbles: true, dataTransfer: dropDt }));
      await sleep(1000);
    }

    if (statusEl) statusEl.textContent = `${files.length} images uploaded`;
    await sleep(1000);
  } catch (err) {
    console.warn("[Dashi] Multi-media attachment failed:", err);
  }
}

function findFileInput(needsVideo) {
  if (needsVideo) {
    return document.querySelector('input[type="file"][accept*="video"]');
  }
  return document.querySelector('input[type="file"][accept*="image"]');
}

// Find the file input scoped to the composer dialog — avoids grabbing
// unrelated file inputs (profile photo, cover photo, etc.)
function findComposerFileInput() {
  const dialog = findComposerDialog();
  if (dialog) {
    const input = dialog.querySelector('input[type="file"]');
    if (input) return input;
  }
  const inputs = document.querySelectorAll('input[type="file"]');
  for (const input of inputs) {
    const accept = (input.accept || "").toLowerCase();
    if (accept.includes("image") && accept.includes("video")) return input;
  }
  return null;
}

function findAddMediaElement() {
  const buttons = document.querySelectorAll('[role="button"]');
  for (const el of buttons) {
    const ariaLabel = (el.getAttribute("aria-label") || "").toLowerCase();
    if (
      ariaLabel === "photo/video" ||
      ariaLabel === "add photo/video" ||
      ariaLabel === "add photos/videos"
    ) {
      return el;
    }
  }

  const allElements = document.querySelectorAll("div, span, a, [role='button']");
  for (const el of allElements) {
    const text = el.textContent.trim().toLowerCase();
    if (
      text === "add photo/video" ||
      text === "add photos/videos" ||
      text === "photo/video"
    ) {
      return el.closest('[role="button"], a, button') || el;
    }
  }
  return null;
}

async function waitForFileInput(needsVideo, timeoutMs = 5000) {
  const startTime = Date.now();
  while (Date.now() - startTime < timeoutMs) {
    const input = findFileInput(needsVideo);
    if (input) return input;
    await sleep(500);
  }
  return null;
}
