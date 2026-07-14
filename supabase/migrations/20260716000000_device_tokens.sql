-- ============================================================
--  DEVICE TOKENS
--
--  APNs device tokens, one row per (user, device). A user's token
--  changes on reinstall/restore, and the same physical device can end up
--  registered under a different user after a sign-out/sign-in — `token`
--  is UNIQUE (not (user_id, token)) so re-registering the same device
--  under a new user overwrites the old owner's row via upsert, rather
--  than leaving a stale row that would wrongly push a signed-out user.
--
--  Written by the client right after `registerForRemoteNotifications`
--  succeeds (see `PushTokenService.swift`); read by the `send-push` Edge
--  Function to resolve a `notifications` row's recipient to actual APNs
--  targets.
-- ============================================================

CREATE TABLE IF NOT EXISTS device_tokens (
    id         UUID        PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id    UUID        NOT NULL REFERENCES profiles(id) ON DELETE CASCADE,
    token      TEXT        NOT NULL UNIQUE,
    platform   TEXT        NOT NULL DEFAULT 'ios' CHECK (platform IN ('ios')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS device_tokens_user_id_idx ON device_tokens (user_id);

ALTER TABLE device_tokens ENABLE ROW LEVEL SECURITY;

-- Read/write own rows only. The Edge Function does NOT go through this
-- policy — it uses the service_role key (bypasses RLS entirely), which is
-- the only way it can resolve *other* users' tokens to push to them.
CREATE POLICY "device_tokens: read own" ON device_tokens
    FOR SELECT TO authenticated USING (user_id = auth.uid());

CREATE POLICY "device_tokens: insert own" ON device_tokens
    FOR INSERT TO authenticated WITH CHECK (user_id = auth.uid());

CREATE POLICY "device_tokens: update own" ON device_tokens
    FOR UPDATE TO authenticated USING (user_id = auth.uid()) WITH CHECK (user_id = auth.uid());

CREATE POLICY "device_tokens: delete own" ON device_tokens
    FOR DELETE TO authenticated USING (user_id = auth.uid());
