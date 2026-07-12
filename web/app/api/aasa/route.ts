import { NextResponse } from "next/server";

const TEAM_ID = "4P49TR7S6M";
const BUNDLE_ID = "CarSocial.StealthStartup";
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
