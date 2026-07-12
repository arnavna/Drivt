import { NextRequest, NextResponse } from "next/server";

// Reached only when iOS did NOT intercept the link as a Universal Link —
// i.e. the app isn't installed (or this is a non-Apple device). Set after
// the App Store listing exists.
const APP_STORE_URL = "https://apps.apple.com/app/idREPLACE_WITH_APP_STORE_ID";

export async function GET(_req: NextRequest, { params }: { params: { id: string } }) {
  return NextResponse.redirect(APP_STORE_URL, { status: 302 });
}
