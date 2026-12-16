// Dashi Content Bridge — Popup Script
//
// Shows connection/auth status and provides a manual "Import my post"
// button. Auth uses the browser's Dashi session cookie — no config needed.

import { DASHI_SERVER_URL } from "../lib/config.js";

const $ = (sel) => document.querySelector(sel);

document.addEventListener("DOMContentLoaded", async () => {
  // Show version
  const manifest = chrome.runtime.getManifest();
  $("#version").textContent = `v${manifest.version}`;

  // Check connection + auth
  await checkStatus();

  // Login button — opens Dashi login page
  $("#loginBtn").addEventListener("click", async () => {
    await chrome.tabs.create({ url: `${DASHI_SERVER_URL}/login` });
    window.close();
  });

  // Import current page's content
  $("#importBtn").addEventListener("click", async () => {
    const [tab] = await chrome.tabs.query({ active: true, currentWindow: true });
    if (!tab) return;

    try {
      const response = await chrome.tabs.sendMessage(tab.id, { type: "extract_page" });

      if (response?.ok) {
        showMsg("#importMsg", "Content sent to Dashi!", "success");
      } else {
        showMsg("#importMsg", response?.error || "No importable content found on this page", "error");
      }
    } catch {
      showMsg("#importMsg", "No content found on this page. Navigate to your Xiaohongshu post first.", "error");
    }
  });
});

async function checkStatus() {
  try {
    // Hit the cross-posts index — returns 200 if logged in, 302 redirect to /login if not
    const res = await fetch(`${DASHI_SERVER_URL}/cross-posts`, {
      credentials: "include",
      redirect: "manual",
    });

    if (res.status === 200) {
      setStatus(true, "Connected");
      showLogin(true);
    } else {
      // opaqueredirect or other non-200 = not logged in
      setStatus(false, "Not logged in");
      showLogin(false);
    }
  } catch {
    setStatus(false, "Cannot reach server");
    showLogin(false);
  }
}

function showLogin(loggedIn) {
  $("#loginSection").classList.toggle("hidden", loggedIn);
  $("#importSection").classList.toggle("hidden", !loggedIn);
}

function setStatus(connected, text) {
  const dot = $("#statusDot");
  dot.className = `status-dot ${connected ? "connected" : "disconnected"}`;
  $("#statusText").textContent = text;
}

function showMsg(sel, text, type) {
  const el = $(sel);
  el.textContent = text;
  el.className = `msg msg-${type}`;
  setTimeout(() => (el.className = "msg hidden"), 3000);
}
