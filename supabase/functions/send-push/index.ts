// Follow this setup guide to integrate the Deno language server with your editor:
// https://deno.land/manual/getting_started/setup_your_environment
import "@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "@supabase/supabase-js";
import { importPKCS8, SignJWT } from "jose";

// Turns a `notifications` INSERT into an APNs push. NOT wired to anything
// yet — this is scaffolding. To activate:
//
//   1. Xcode: enable Push Notifications capability + Background Modes →
//      Remote notifications (can't be done from this repo).
//   2. Apple Developer portal: create an APNs Auth Key (.p8), note its Key
//      ID and your Team ID.
//   3. `supabase secrets set APNS_KEY="$(cat AuthKey_XXXX.p8)" \
//        APNS_KEY_ID=XXXX APNS_TEAM_ID=YYYY APNS_BUNDLE_ID=com.you.app \
//        APNS_ENVIRONMENT=production PUSH_WEBHOOK_SECRET=<random string>`
//   4. Supabase dashboard → Database → Webhooks: new webhook on
//      `notifications`, event INSERT, target this function's URL, with an
//      HTTP header `x-webhook-secret: <same random string as above>` (the
//      dashboard's webhook caller has no built-in auth otherwise — this
//      header is this function's only defense against being called by
//      anyone who finds the URL).
//
// None of steps 1–4 can be done or verified from this repo — this file is
// only the code that runs once all four are in place.

interface NotificationRow {
  id: string;
  user_id: string;
  actor_id: string | null;
  type: string;
  metadata: Record<string, unknown>;
  is_read: boolean;
  created_at: string;
}

interface WebhookPayload {
  type: "INSERT" | "UPDATE" | "DELETE";
  table: string;
  record: NotificationRow;
}

interface DeviceTokenRow {
  token: string;
}

interface ActorProfile {
  display_name: string | null;
  username: string | null;
}

function actorLabel(actor: ActorProfile | null): string {
  return actor?.display_name ?? actor?.username ?? "Someone";
}

/// Mirrors `NotificationService`'s metadata shapes on the Swift side —
/// see `Models/AppNotification.swift` for the source of truth on which
/// keys each type populates.
function buildAlert(row: NotificationRow, actor: ActorProfile | null): { title: string; body: string } {
  const name = actorLabel(actor);
  switch (row.type) {
    case "car_spotted":
      return { title: "New spot", body: `${name} spotted a car` };
    case "game_won":
      return { title: "Game over", body: `${name} won the game` };
    case "friend_position_change": {
      const position = row.metadata.new_position;
      return { title: "Leaderboard update", body: `You're now #${position} on the leaderboard` };
    }
    case "friend_request":
      return { title: "Friend request", body: `${name} sent you a friend request` };
    case "friend_request_accepted":
      return { title: "Friend request accepted", body: `${name} accepted your friend request` };
    case "group_invite":
      return { title: "Group invite", body: `${name} invited you to a group` };
    case "group_request_accepted":
      return { title: "Group request accepted", body: `${name} accepted your group request` };
    case "game_invite":
      return { title: "Game invite", body: `${name} invited you to a game` };
    case "game_invite_accepted":
      return { title: "Game invite accepted", body: `${name} accepted your game invite` };
    case "spot_liked":
      return { title: "New like", body: `${name} liked your spot` };
    case "spot_commented":
      return { title: "New comment", body: `${name} commented on your spot` };
    default:
      return { title: "New notification", body: "You have a new notification" };
  }
}

async function signApnsJWT(): Promise<string> {
  const key = Deno.env.get("APNS_KEY");
  const keyID = Deno.env.get("APNS_KEY_ID");
  const teamID = Deno.env.get("APNS_TEAM_ID");
  if (!key || !keyID || !teamID) {
    throw new Error("APNS_KEY / APNS_KEY_ID / APNS_TEAM_ID not configured");
  }
  const privateKey = await importPKCS8(key, "ES256");
  return await new SignJWT({})
    .setProtectedHeader({ alg: "ES256", kid: keyID })
    .setIssuedAt()
    .setIssuer(teamID)
    .sign(privateKey);
}

async function pushToDevice(token: string, jwt: string, alert: { title: string; body: string }, row: NotificationRow) {
  const bundleID = Deno.env.get("APNS_BUNDLE_ID");
  const environment = Deno.env.get("APNS_ENVIRONMENT") === "sandbox" ? "sandbox" : "production";
  const host = environment === "sandbox" ? "api.sandbox.push.apple.com" : "api.push.apple.com";

  const response = await fetch(`https://${host}/3/device/${token}`, {
    method: "POST",
    headers: {
      "authorization": `bearer ${jwt}`,
      "apns-topic": bundleID ?? "",
      "apns-push-type": "alert",
      "apns-priority": "10",
    },
    body: JSON.stringify({
      aps: { alert, sound: "default" },
      // Lets the app deep-link straight to the relevant entity on tap —
      // matches `AppNotification.metadata`'s shape, same keys.
      notification_id: row.id,
      notification_type: row.type,
      metadata: row.metadata,
    }),
  });

  // BadDeviceToken / Unregistered means the token is dead (app uninstalled,
  // reinstalled with a new token, etc.) — clean it up so future pushes
  // don't keep paying for a doomed request.
  if (response.status === 400 || response.status === 410) {
    return { token, shouldDelete: true };
  }
  return { token, shouldDelete: false };
}

Deno.serve(async (req) => {
  if (req.method !== "POST") {
    return Response.json({ error: "Method not allowed" }, { status: 405 });
  }

  const expectedSecret = Deno.env.get("PUSH_WEBHOOK_SECRET");
  if (!expectedSecret || req.headers.get("x-webhook-secret") !== expectedSecret) {
    return Response.json({ error: "Unauthorized" }, { status: 401 });
  }

  let payload: WebhookPayload;
  try {
    payload = await req.json();
  } catch {
    return Response.json({ error: "Invalid JSON body" }, { status: 400 });
  }

  if (payload.type !== "INSERT" || payload.table !== "notifications") {
    return Response.json({ ok: true, skipped: "not a notifications insert" });
  }
  const row = payload.record;

  const supabaseURL = Deno.env.get("SUPABASE_URL");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!supabaseURL || !serviceRoleKey) {
    console.error("send-push: SUPABASE_URL / SUPABASE_SERVICE_ROLE_KEY not configured");
    return Response.json({ error: "Server misconfigured" }, { status: 500 });
  }
  // service_role bypasses RLS — required here since this needs to read
  // *other* users' device_tokens rows to push to them, which their own
  // "read own" policy (see the device_tokens migration) never allows.
  const admin = createClient(supabaseURL, serviceRoleKey);

  const { data: tokenRows } = await admin
    .from("device_tokens")
    .select("token")
    .eq("user_id", row.user_id)
    .returns<DeviceTokenRow[]>();
  if (!tokenRows || tokenRows.length === 0) {
    return Response.json({ ok: true, skipped: "no device tokens for user" });
  }

  let actor: ActorProfile | null = null;
  if (row.actor_id) {
    const { data } = await admin
      .from("profiles")
      .select("display_name, username")
      .eq("id", row.actor_id)
      .single<ActorProfile>();
    actor = data ?? null;
  }
  const alert = buildAlert(row, actor);

  try {
    const jwt = await signApnsJWT();
    const results = await Promise.all(tokenRows.map((t) => pushToDevice(t.token, jwt, alert, row)));

    const deadTokens = results.filter((r) => r.shouldDelete).map((r) => r.token);
    if (deadTokens.length > 0) {
      await admin.from("device_tokens").delete().in("token", deadTokens);
    }

    return Response.json({ ok: true, pushed: results.length, removed: deadTokens.length });
  } catch (error) {
    console.error("send-push: failed to deliver", error);
    return Response.json({ error: "Push delivery failed" }, { status: 500 });
  }
});
