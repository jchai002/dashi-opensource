// Dashi Content Bridge — Background Service Worker
//
// Routes messages between content scripts and the Dashi server API.
// Handles two message flows:
// 1. Import: user imports their own post → background sends to Dashi API for parsing
// 2. Publish: Dashi webapp sends adapted content → background tells content script to prefill

import { dashiApi } from "./lib/messaging.js";

// ─── Internal messages (from content scripts) ────────────────────────────────

chrome.runtime.onMessage.addListener((msg, sender, sendResponse) => {
  if (msg.type === "extract") {
    handleExtract(msg, sender).then(sendResponse);
    return true; // keep channel open for async response
  }

  if (msg.type === "post_complete") {
    handlePostComplete(msg).then(sendResponse);
    return true;
  }

  if (msg.type === "get_pending_content") {
    // Content script asking if there's content to prefill
    getPendingContent(msg.platform).then(sendResponse);
    return true;
  }

  if (msg.type === "fetch_media") {
    // Content scripts can't fetch cross-origin media — proxy through background
    fetchMedia(msg.url).then(sendResponse);
    return true;
  }
});

// ─── External messages (from Dashi webapp via externally_connectable) ─────────

chrome.runtime.onMessageExternal.addListener((msg, sender, sendResponse) => {
  console.log("[Dashi] External message from", sender.origin, msg);

  if (msg.type === "post") {
    handlePostRequest(msg, sender).then(sendResponse);
    return true;
  }

  if (msg.type === "ping") {
    sendResponse({ ok: true, version: chrome.runtime.getManifest().version });
    return false;
  }
});

// ─── Handlers ─────────────────────────────────────────────────────────────────

// Content script extracted page data — send it to Dashi API for parsing
async function handleExtract(msg, sender) {
  try {
    const result = await dashiApi("POST", "/api/cross_posts/parse", {
      raw_data: msg.data,
      source_url: sender.tab?.url || msg.source_url,
      source_platform: msg.platform,
    });
    console.log("[Dashi] Parse response:", result);
    return { ok: true, item_id: result.id };
  } catch (err) {
    console.error("[Dashi] Parse failed:", err);
    return { ok: false, error: err.message };
  }
}

// Dashi webapp wants to post adapted content — store it for the content script
async function handlePostRequest(msg, sender) {
  try {
    // Resolve relative media URLs using the sender's origin (localhost:3000 or your deployed host)
    const mediaUrls = (msg.media_urls || []).map((url) => {
      if (url && url.startsWith("/")) return sender.origin + url;
      return url;
    });

    // Store the content so the content script can pick it up when the page loads
    await chrome.storage.local.set({
      pending_post: {
        platform: msg.platform,
        text: msg.text,
        hashtags: msg.hashtags,
        media_urls: mediaUrls,
        record_type: msg.record_type || "cross_post",
        cross_post_id: msg.cross_post_id,
        generated_post_id: msg.generated_post_id,
        adaptation_id: msg.adaptation_id,
        item_id: msg.item_id,
        reel_title: msg.reel_title || "",
        timestamp: Date.now(),
      },
    });

    // Open the target platform in a new tab — use the specific page URL if provided
    const url = msg.platform_url || getPlatformUrl(msg.platform);
    if (url) {
      await chrome.tabs.create({ url });
    }

    return { ok: true };
  } catch (err) {
    console.error("[Dashi] Post request failed:", err);
    return { ok: false, error: err.message };
  }
}

// Content script reports that the post was published
async function handlePostComplete(msg) {
  try {
    if (msg.record_type === "generated_post") {
      const id = msg.generated_post_id || msg.item_id;
      await dashiApi("POST", `/api/generated_posts/${id}/posted`, {
        target_platform: msg.platform,
      });
    } else {
      await dashiApi("POST", "/api/cross_posts/posted", {
        id: msg.cross_post_id || msg.item_id,
        adaptation_id: msg.adaptation_id,
        target_platform: msg.platform,
      });
    }
    // Clear the pending post
    await chrome.storage.local.remove("pending_post");
    return { ok: true };
  } catch (err) {
    console.error("[Dashi] Post complete failed:", err);
    return { ok: false, error: err.message };
  }
}

// Content script checks if there's pending content to prefill
async function getPendingContent(platform) {
  const { pending_post } = await chrome.storage.local.get("pending_post");
  if (!pending_post) return { ok: false };

  // Only return content for the matching platform
  if (pending_post.platform !== platform) return { ok: false };

  // Expire after 10 minutes
  if (Date.now() - pending_post.timestamp > 10 * 60 * 1000) {
    await chrome.storage.local.remove("pending_post");
    return { ok: false };
  }

  return { ok: true, content: pending_post };
}

// Fetch media on behalf of content scripts (background has host_permissions)
async function fetchMedia(url) {
  try {
    const res = await fetch(url, { credentials: "include" });
    if (!res.ok) return { ok: false, error: `HTTP ${res.status}` };

    const blob = await res.blob();
    const arrayBuffer = await blob.arrayBuffer();
    const bytes = new Uint8Array(arrayBuffer);

    // Convert to base64 in chunks to avoid stack overflow
    let binary = "";
    const chunkSize = 8192;
    for (let i = 0; i < bytes.length; i += chunkSize) {
      binary += String.fromCharCode.apply(null, bytes.subarray(i, i + chunkSize));
    }
    const base64 = btoa(binary);

    return { ok: true, base64, mimeType: blob.type, size: bytes.length };
  } catch (err) {
    console.error("[Dashi] fetchMedia failed:", err);
    return { ok: false, error: err.message };
  }
}

// ─── Helpers ──────────────────────────────────────────────────────────────────

function getPlatformUrl(platform) {
  switch (platform) {
    case "facebook":
    case "instagram":
      return "https://business.facebook.com/latest/home";
    case "tiktok":
      return "https://www.tiktok.com/tiktokstudio/upload";
    case "xiaohongshu":
      return "https://creator.xiaohongshu.com/publish/publish?source=official&from=tab_switch&target=video";
    default:
      return null;
  }
}
