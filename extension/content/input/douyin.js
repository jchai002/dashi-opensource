// Dashi Content Bridge — Douyin Content Script (stub)
//
// Runs on douyin.com/video/* pages. Extracts post data from the DOM.
// Full extraction logic will be implemented in milestone E3.

console.log("[Dashi] Douyin content script loaded on", window.location.href);

chrome.runtime.onMessage.addListener((msg, sender, sendResponse) => {
  if (msg.type === "extract_page") {
    sendResponse({ ok: false, error: "Douyin extraction not yet implemented" });
  }
});
