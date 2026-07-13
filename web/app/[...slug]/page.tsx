"use client";

import { useEffect } from "react";

// Reached only when iOS did NOT intercept the link as a Universal Link —
// i.e. the app isn't installed. Best-effort clipboard handoff so the app
// can pick the target back up on first launch (see
// ReferralService.consumeClipboardHandoff) — then redirect regardless of
// whether the clipboard write succeeded (iOS Safari may block a clipboard
// write that isn't triggered by a user gesture).
const APP_STORE_URL = "https://apps.apple.com/app/id1234567890";

export default function DeepLinkFallback({ params }: { params: { slug: string[] } }) {
  useEffect(() => {
    const [kind, id] = params.slug;
    if ((kind === "profile" || kind === "invite") && id) {
      navigator.clipboard?.writeText(`${kind}:${id}`).catch(() => {});
    }
    window.location.replace(APP_STORE_URL);
  }, [params.slug]);

  return null;
}
