// Dashi Content Bridge — Shared Messaging Helpers
//
// API client for talking to the Dashi server. Auth uses the browser's
// session cookie (credentials: 'include') — no token config needed.

import { DASHI_SERVER_URL } from "./config.js";

// Make an authenticated request to the Dashi API.
// Throws on non-2xx responses.
export async function dashiApi(method, path, body = null) {
  const url = `${DASHI_SERVER_URL}${path}`;

  const headers = {
    "Content-Type": "application/json",
    Accept: "application/json",
  };

  const opts = { method, headers, credentials: "include" };
  if (body && method !== "GET") {
    opts.body = JSON.stringify(body);
  }

  const res = await fetch(url, opts);

  if (!res.ok) {
    const text = await res.text().catch(() => "");
    throw new Error(`Dashi API ${method} ${path} failed: ${res.status} ${text}`);
  }

  if (res.status === 204) return null;

  return res.json();
}

// Fetch a media blob from Dashi (for prefilling file inputs on target platforms).
// Returns a File object ready to set on an <input type="file">.
export async function fetchMediaAsFile(mediaUrl, filename = "media") {
  const url = mediaUrl.startsWith("http")
    ? mediaUrl
    : `${DASHI_SERVER_URL}${mediaUrl}`;

  const res = await fetch(url, { credentials: "include" });
  if (!res.ok) throw new Error(`Failed to fetch media: ${res.status}`);

  const blob = await res.blob();
  const ext = blob.type.split("/")[1] || "bin";
  return new File([blob], `${filename}.${ext}`, { type: blob.type });
}
