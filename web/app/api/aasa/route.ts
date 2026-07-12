import { NextResponse } from "next/server";

// Fill in after step 3 confirms these values:
//   TEAM_ID     — Apple Developer Team ID (Membership tab, developer.apple.com)
//   BUNDLE_ID   — the app's bundle identifier (Xcode target's Signing & Capabilities)
const TEAM_ID = "REPLACE_WITH_TEAM_ID";
const BUNDLE_ID = "REPLACE_WITH_BUNDLE_ID";
const APP_ID = `${TEAM_ID}.${BUNDLE_ID}`;

export async function GET() {
  const body = {
    applinks: {
      apps: [],
      details: [
        {
          appID: APP_ID,
          paths: ["/profile/*", "/invite/*"],
        },
      ],
    },
  };

  // Must be served as application/json with no redirects — iOS fetches this
  // over HTTPS at install/launch time to validate the Associated Domains
  // entitlement, unauthenticated and without following redirects.
  return NextResponse.json(body, {
    headers: { "Content-Type": "application/json" },
  });
}
