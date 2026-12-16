// Dashi Content Bridge — Facebook Reel Posting (Guided Mode)
//
// Handles video posts on facebook.com, which FB treats as Reels with a
// 4-step wizard:
//   1. Create post — text editor + video upload
//   2. Video armed — video preview visible, click Next
//   3. Edit reel — reel title, trim, captions
//   4. Reel settings — description, audience, Post button
//
// A floating sidebar panel guides the user through each step.
// Loaded after utils.js and facebook-post.js (shares composer helpers).

console.log("[Dashi] Facebook reel script loaded");

// ── State ────────────────────────────────────────────────────────────────────

let _reelPanel = null;
let _reelStep = 0;
let _reelStepFilled = [false, false, false, false];

// ── Entry ────────────────────────────────────────────────────────────────────

function startReelMode(content, postText) {
  console.log("[Dashi] Starting guided reel mode");

  _reelPanel = createReelPanel(content, postText);
  document.body.appendChild(_reelPanel);

  detectReelStepLoop(content, postText);
}

// ── Step Detection ───────────────────────────────────────────────────────────

function detectReelStepLoop(content, postText) {
  observeDOM(
    () => detectReelStep(),
    (step) => {
      _reelStep = step;
      updateReelPanelForStep(step, content, postText);
    }
  );
}

function detectReelStep() {
  // Check headings first — "Edit reel" (step 3) and "Reel settings" (step 4)
  // are mutually exclusive headings that reliably identify the current step.
  // Must check these BEFORE the Create reel form, because the form element
  // can persist in the DOM across both steps 3 and 4.
  const headings = document.querySelectorAll("h2, [role='heading'], span[dir='auto']");
  for (const h of headings) {
    const text = h.textContent.trim().toLowerCase();
    if (text === "reel settings") return 4;
    if (text === "edit reel") return 3;
  }

  // Step 3 fallback: reel title input visible outside the dialog
  const reelTitleInput = document.querySelector('input[placeholder*="title" i], label[for*="reel" i]');
  if (reelTitleInput && !document.querySelector('[role="dialog"]')) return 3;

  // Step 4 fallback: Create reel form visible but no "Edit reel" heading
  const reelForm = document.querySelector('[aria-label="Create reel"][role="form"]');
  if (reelForm && isVisible(reelForm)) return 4;

  // Steps 1-2 happen inside the Create Post dialog.
  const dialog = findComposerDialog();
  if (dialog) {
    const video = dialog.querySelector("video");
    return video ? 2 : 1;
  }

  return 0;
}

// ── Panel Updates ────────────────────────────────────────────────────────────

function updateReelPanelForStep(step, content, postText) {
  console.log("[Dashi] Reel detected step:", step);

  const stepIndicator = _reelPanel.querySelector("#dashi-steps");
  const actionArea = _reelPanel.querySelector("#dashi-action");
  const statusEl = _reelPanel.querySelector("#dashi-status");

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
      actionArea.innerHTML = _reelStepFilled[0]
        ? `<div style="color:#22c55e;font-size:13px">Video uploaded! Click <b>Next</b> to continue.</div>`
        : `<button id="dashi-fill-btn" style="${btnStyle()}">Upload Video</button>`;
      statusEl.textContent = _reelStepFilled[0] ? 'Click "Next" below the post' : "Ready to upload video";
      if (!_reelStepFilled[0]) {
        const btn = actionArea.querySelector("#dashi-fill-btn");
        if (btn) btn.onclick = () => reelFillStep1(content, postText);
      }
      break;

    case 2:
      actionArea.innerHTML = `<div style="color:#818cf8;font-size:13px">Video uploaded! Click Next.</div>`;
      statusEl.textContent = 'Click "Next" to continue to reel editing';
      _reelStepFilled[1] = true;
      break;

    case 3:
      actionArea.innerHTML = _reelStepFilled[2]
        ? `<div style="color:#22c55e;font-size:13px">Title filled! Click <b>Next</b> to continue.</div>`
        : `<button id="dashi-fill-btn" style="${btnStyle()}">Fill Reel Title</button>`;
      statusEl.textContent = _reelStepFilled[2] ? 'Click "Next" to go to settings' : "Ready to fill reel title";
      if (!_reelStepFilled[2]) {
        const btn = actionArea.querySelector("#dashi-fill-btn");
        if (btn) btn.onclick = () => reelFillStep3(content, postText);
      }
      break;

    case 4:
      actionArea.innerHTML = _reelStepFilled[3]
        ? `<div style="color:#22c55e;font-size:13px">Description filled! Review and click <b>Post</b>.</div>`
        : `<button id="dashi-fill-btn" style="${btnStyle()}">Fill Description</button>`;
      statusEl.textContent = _reelStepFilled[3] ? "Ready to publish" : "Ready to fill description";
      if (!_reelStepFilled[3]) {
        const btn = actionArea.querySelector("#dashi-fill-btn");
        if (btn) btn.onclick = () => reelFillStep4(content, postText);
      }
      startReelSuccessObserver(content);
      break;

    default:
      actionArea.innerHTML = `<div style="color:#9ca3af;font-size:13px">Waiting for Facebook post flow...</div>`;
      statusEl.textContent = "Open the Create Post dialog";
  }
}

// ── Step Fill Actions ────────────────────────────────────────────────────────

async function reelFillStep1(content, postText) {
  const btn = _reelPanel.querySelector("#dashi-fill-btn");
  if (btn) { btn.disabled = true; btn.textContent = "Working..."; }

  try {
    // waitForComposer is defined in facebook-post.js (loaded before this file)
    const composer = await waitForComposer(10000);
    if (!composer) {
      if (btn) { btn.disabled = false; btn.textContent = "Retry"; }
      return;
    }

    const mediaUrls = content.media_urls || [];
    if (mediaUrls.length > 0) {
      await attachMedia(mediaUrls[0]);
    }

    _reelStepFilled[0] = true;
    updateReelPanelForStep(1, content, postText);
  } catch (err) {
    console.error("[Dashi] Reel step 1 fill error:", err);
    if (btn) { btn.disabled = false; btn.textContent = "Retry"; }
  }
}

async function reelFillStep3(content, postText) {
  const btn = _reelPanel.querySelector("#dashi-fill-btn");
  if (btn) { btn.disabled = true; btn.textContent = "Working..."; }

  try {
    const titleInput = await findReelTitleInput(5000);

    if (titleInput) {
      const title = content.reel_title
        || (content.text || "").split(/[.!?\n]/)[0].substring(0, 100).trim();

      if (title) {
        titleInput.focus();
        await sleep(200);
        const nativeSetter = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, "value")?.set;
        if (nativeSetter) {
          nativeSetter.call(titleInput, title);
          titleInput.dispatchEvent(new Event("input", { bubbles: true }));
          titleInput.dispatchEvent(new Event("change", { bubbles: true }));
        } else {
          titleInput.value = title;
          titleInput.dispatchEvent(new Event("input", { bubbles: true }));
        }
        console.log("[Dashi] Reel title filled:", title);
      }
    } else {
      console.warn("[Dashi] Could not find reel title input");
    }

    _reelStepFilled[2] = true;
    updateReelPanelForStep(3, content, postText);
  } catch (err) {
    console.error("[Dashi] Reel step 3 fill error:", err);
    if (btn) { btn.disabled = false; btn.textContent = "Retry"; }
  }
}

async function reelFillStep4(content, postText) {
  const btn = _reelPanel.querySelector("#dashi-fill-btn");
  if (btn) { btn.disabled = true; btn.textContent = "Working..."; }

  try {
    const reelForm = await waitForElement('[aria-label="Create reel"][role="form"]', 5000);
    if (!reelForm) {
      console.warn("[Dashi] Could not find Create reel form");
      if (btn) { btn.disabled = false; btn.textContent = "Retry"; }
      return;
    }

    const editors = reelForm.querySelectorAll('[contenteditable="true"][data-lexical-editor="true"]');
    let filledCount = 0;

    for (const editor of editors) {
      if (!isVisible(editor)) continue;
      console.log("[Dashi] Filling reel textbox:", editor.getAttribute("aria-placeholder") || "(no placeholder)");
      await prefillLexicalEditor(editor, postText);
      filledCount++;
    }

    if (filledCount > 0) {
      console.log(`[Dashi] Reel description filled in ${filledCount} textbox(es)`);
    } else {
      console.warn("[Dashi] No visible description fields inside Create reel form");
    }

    _reelStepFilled[3] = true;
    updateReelPanelForStep(4, content, postText);
  } catch (err) {
    console.error("[Dashi] Reel step 4 fill error:", err);
    if (btn) { btn.disabled = false; btn.textContent = "Retry"; }
  }
}

// ── Reel-Specific Helpers ────────────────────────────────────────────────────

// Find the reel title input by locating the "Reel title" label text.
// FB renders it as: <label> → <span>"Reel title"</span> + <input type="text">
// The input has no placeholder or aria-label so we can't select it directly.
async function findReelTitleInput(timeoutMs = 5000) {
  const startTime = Date.now();
  while (Date.now() - startTime < timeoutMs) {
    const spans = document.querySelectorAll("span");
    for (const span of spans) {
      if (span.textContent.trim().toLowerCase() === "reel title") {
        const label = span.closest("label");
        if (label) {
          const input = label.querySelector('input[type="text"]');
          if (input) return input;
        }
      }
    }
    const inputs = document.querySelectorAll('input[type="text"]');
    for (const input of inputs) {
      if (isVisible(input) && input.value === "") return input;
    }
    await sleep(500);
  }
  return null;
}

// ── Panel UI ─────────────────────────────────────────────────────────────────

function createReelPanel(content, postText) {
  const el = document.createElement("div");
  el.id = "dashi-panel";

  const preview = postText.length > 120 ? postText.substring(0, 120) + "..." : postText;
  const hashtagPreview = (content.hashtags || []).slice(0, 5).map((t) => `#${t.replace(/^#/, "")}`).join(" ");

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
        ${content.reel_title ? `<div style="color:#6b7280;font-size:10px;text-transform:uppercase;letter-spacing:0.5px;margin-bottom:3px">Reel title</div><div style="color:#e0e0e0;margin-bottom:6px;font-weight:600">${escapeHtml(content.reel_title)}</div>` : ""}
        <div style="color:#6b7280;font-size:10px;text-transform:uppercase;letter-spacing:0.5px;margin-bottom:3px">Description</div>
        <div style="color:#e0e0e0;margin-bottom:6px">${escapeHtml(preview)}</div>
        ${hashtagPreview ? `<div style="color:#6b7280;font-size:10px;text-transform:uppercase;letter-spacing:0.5px;margin-bottom:3px">Hashtags</div><div style="color:#818cf8;margin-bottom:6px">${escapeHtml(hashtagPreview)}</div>` : ""}
        ${(content.media_urls || []).length > 0 ? `<div style="color:#6b7280;font-size:10px;text-transform:uppercase;letter-spacing:0.5px;margin-bottom:3px">Media</div><div style="color:#9ca3af">${content.media_urls.length} file(s) ready to upload</div>` : ""}
      </div>
      <div id="dashi-action" style="padding:10px 14px">
        <div style="color:#9ca3af;font-size:13px">Waiting for Facebook post flow...</div>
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
    _reelPanel = null;
  };

  return el;
}

// ── Post Success Detection ───────────────────────────────────────────────────

function startReelSuccessObserver(content) {
  observePostSuccess(() => {
    reportPostComplete("facebook", content, { el: _reelPanel });
    _reelPanel = null;
  });
}
