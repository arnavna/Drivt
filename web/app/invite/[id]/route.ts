import { NextRequest, NextResponse } from "next/server";

// Same fallback as /profile/[id]: only reached when the app isn't installed.
// The referrer id (`id`) is on the App Store URL as `ref` so it survives the
// store round-trip; ReferralService reads it from the first `apex://` open
// after install (see step 3/5).
const APP_STORE_BASE = "https://apps.apple.com/app/idREPLACE_WITH_APP_STORE_ID";

export async function GET(_req: NextRequest, { params }: { params: { id: string } }) {
  const url = `${APP_STORE_BASE}?ct=invite&pt=REPLACE&mt=8&ref=${encodeURIComponent(params.id)}`;
  return NextResponse.redirect(url, { status: 302 });
}
