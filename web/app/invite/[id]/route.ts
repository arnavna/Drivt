import { NextRequest, NextResponse } from "next/server";

// Same fallback as /profile/[id]: only reached when the app isn't installed,
// so this is a straight App Store redirect. The referrer id does NOT survive
// a fresh install (iOS strips query params; no deferred deep-linking service
// is wired up) — referrer capture only works when the app is already
// installed and the universal link opens it directly.
const APP_STORE_URL = "https://apps.apple.com/app/id1234567890";

export async function GET(_req: NextRequest, { params }: { params: { id: string } }) {
  return NextResponse.redirect(APP_STORE_URL, { status: 302 });
}
