# CarApp — Project Context

iOS car-social app. Garage of cars, weekly spotting challenges, friends, live activity feed.

## Stack
- iOS/SwiftUI, Swift concurrency (async/await only — no completion handlers).
- Supabase: Postgres + Auth + Storage + Realtime. SDK: `supabase-swift`.
- Auth SDK: `GoogleSignIn-iOS`.

## Supabase
- Global client: `supabase` in `SupabaseClient.swift`.
- Uses **publishable** key (`sb_publishable_...`) only. Secret key NEVER in app. RLS protects data, not key secrecy.
- `schema.sql` = source of truth for table/column names. Do not invent new ones.

## Auth — Google (native)
- `GoogleSignIn-iOS` → `supabase.auth.signInWithIdToken(credentials: OpenIDConnectCredentials(provider: .google, idToken:, accessToken:))`.
- `GIDClientID` in Info.plist; reversed client ID = URL scheme.
- Supabase Google provider: **Skip nonce checks ON** (required for iOS SDK).
- DB trigger auto-creates `profiles` row on first sign-in. Never insert into `profiles` manually on signup.

## Auth — routing & email/password
- All logic in `AuthService` (owns `session`, published), created once in `StealthStartupApp`, injected into `RootView`. Views in `Features/Auth/`.
- Sign In / Sign Up are separate screens, no shared funnel, each with own Google button: `WelcomeView` → `SignUpView` / `SignInView`.
- Only deep link handled: password-reset. Signup confirmation = 6-digit OTP via `verifyOTP`.

**RootView routing:**
1. `session == nil` → `WelcomeView`.
2. session + `profile.username == nil` → `OnboardingView`; else `RootTabView`.
3. `ResetPasswordView` NOT a branch — presented via `.fullScreenCover(isPresented: $showResetPassword)`. `showResetPassword` set true by `.onChange(of: auth.isRecoveringPassword)`; never auto-reset false (dismiss is user-ack'd, via `@Environment(\.dismiss)`).

**`isRecoveringPassword` flag:**
- Set by `handlePasswordRecoveryLink` before exchange starts. Cleared by `updatePassword` on success or failed exchange.
- Do NOT branch `RootView` directly on this flag or replace with a simple if/else — the cover-based approach is required (flag flips before session resolves; `session==nil` check would race it).

**Sign up** (`SignUpView` → `signUp` → `EmailVerificationView` OTP):
- `.emailInUse`: Supabase returns obfuscated user + no email for existing addresses (anti-enumeration). Detected via `user.identities?.isEmpty ?? true`. Distinct from a real thrown `.emailExists`.

**Sign in** (`SignInView` → `signIn`):
- Google-only account + wrong password → `.invalidCredentials` (same as real typo). On this error, call `authProviders(for:)`; if Google-only, prompt Google button instead of generic error.

**Forgot password** (link-based, not OTP — only real deep link in app):
- `requestPasswordReset` → `resetPasswordForEmail(email:redirectTo:)`, `redirectTo` fixed to `apex://reset-password` (shares `apex://` scheme with `ReferralService`).
- Supabase "Reset Password" template MUST stay `{{ .ConfirmationURL }}` — do not switch to `{{ .Token }}`.
- `StealthStartupApp.onOpenURL` → `auth.handlePasswordRecoveryLink(url)` for every URL. Matches by scheme+host == `apex://reset-password`, NOT by `type=recovery` param (unreliable on client redirect).
- Flow is **PKCE** — `session(from:)` only emits `.signedIn`, never `.passwordRecovery`. Do not rely on `authStateChanges` to detect recovery links.
- `ResetPasswordView` presents immediately on link recognition (not after exchange completes), calls `updatePassword`.

**`updatePassword`**: only password write determines success/fail. `refreshSessionUser()` is `try?` best-effort, must never fail the call. Clears `isRecoveringPassword` on success.

**Supabase dashboard (manual, not code):**
- "Confirm signup" template → `{{ .Token }}` (numeric code, not link).
- "Reset Password" template → leave `{{ .ConfirmationURL }}` (default).
- Add `apex://reset-password` to Auth → URL Configuration → Redirect URLs allow-list.

## Storage
- Buckets: `avatars`, `car-images`, `spot-images` — all public read.
- Upload path: `<userID>/<filename>`. RLS restricts writes to own `<userID>/` folder.

## Database tables (keep current)
- `profiles` — 1/user; `daily_driver_car_id`, `avatar_url`, `created_at`.
- `cars` — garage + dream; `car_type` = 'owned'|'dream'; `owner_id`.
- `car_spots` — spot events; `spotter_id`, `challenge_id`; leaderboard = COUNT/user.
- `drives` — `driver_id`, `car_id`.
- `friendships` — requests + friends, one table; `requester_id`, `addressee_id`, `status`.
- `groups` / `group_members` — friend subsets.
- `challenges` — weekly; one `is_active` at a time (MVP).
- `activities` — public feed; `type` ∈ {`car_spotted`, `game_won`}; `car_spot_id`/`game_id`.
- `notifications` — per-user inbox; `type` (11-value enum) + `metadata` JSONB.
- `user_settings` — 1/user; all toggles.
- `device_tokens` — APNs tokens for push.

## Notifications & Settings Quick-Ref
- **activities table**: Public feed ONLY (`car_spotted`, `game_won`). Legacy types dropped.
- **notifications table**: Per-user inbox. Uses `type` (Postgres enum of 11 types) + `metadata` JSONB. New enum value = separate migration, committed before use.
- **Routing**: All writes MUST go through `NotificationService.dispatch()`. Never insert directly. Per-type callers: `NotificationService.notifyX(...)`.
- **Unwired type**: `friend_position_change` — no rank-tracking exists yet (see TODO in `NotificationService.swift`). Do not wire without designing the Postgres trigger first.
- **user_settings table**: 1-to-1 with `profiles` (no auto-create trigger). Holds all toggles (`stats_private`, `activity_location_enabled`, `location_sharing_enabled`, and 3 notification categories). Reads use `.first ?? default`, never `.single()`. Writes use `.upsert(..., onConflict: "user_id")`.
- **Joins**: settings read via nested join — `actor:profiles(..., settings:user_settings(activity_location_enabled))`. Flat `profiles(..., activity_location_enabled)` no longer works.
- **Anti-Spam**: 24h dedup on `car_spot_id` for likes/comments (`NotificationService.recentDuplicateExists`). 10m lookback throttle for game invites (`GameService.recentlyInvited`). 500-recipient batch chunking for fan-outs (`NotificationService.dispatch`, `maxBatchSize`). All fail open (lookup error ≠ duplicate).
- **Push (Inert)**: `device_tokens` table active via `PushTokenService`. `send-push` Edge Function scaffolded but awaiting Xcode capability, Apple `.p8` key, and Supabase webhook secrets config (`APNS_KEY`/`APNS_KEY_ID`/`APNS_TEAM_ID`/`APNS_BUNDLE_ID`/`APNS_ENVIRONMENT`/`PUSH_WEBHOOK_SECRET`).

## Conventions
- All DB access via service layer (`AuthService`, `UserService`, `GarageService`, `SocialService`, etc.) — never raw `supabase.from(...)` in views.
- Services = actors/classes, async throws. Views call via `.task { }`, handle errors in UI.
- Models: `Codable`, match columns exactly (snake_case → CodingKeys or snake_case decoder).
- RLS: enabled table + no policy = rejects everything. New table → policies in same migration.

## Image Optimization & Egress (Free Tier — no server-side resize)
- Storage `render/image` Image Transformation is Pro-tier only. On Free Tier it silently 200s with the *original* untransformed file — looks like it works, does nothing.
- `URL+SupabaseThumbnail.swift` = inert pass-through (kept only so `resize:`/`quality:` params don't need ripping out). Do NOT resurrect download-side transforms without confirming Image Transformation is enabled on the dashboard.
- **Only lever = upload-time size.** Every image upload path must downscale + recompress on-device before upload:
  - Avatars: max 200×200px, JPEG q=0.7. → `UserService.uploadAvatar`.
  - Car/spot photos: max 1200px longest edge, JPEG q=0.7. → `StorageService.upload` (`maxUploadDimension = 1200`), used by `CameraSpottingViewModel` + `GarageCarEditorView`.
  - Any new upload path MUST go through one of these two, or add an equivalent downscale step (redraw via fresh `UIGraphicsImageRenderer`, not in-place resize — also strips EXIF/GPS). Never call `supabase.storage.from(...).upload(...)` with raw picker/camera `Data`.
- `ImageProcessors.Resize` on `LazyImage` = client-only memory optimization, does NOT fix egress.
- If upgraded to Pro / Image Transformation add-on purchased: restore `.supabaseThumbnail(...)` to transform-building form (signature/call sites unchanged, designed for this).

## Build & Compilation Restrictions
- DO NOT run `xcodebuild` or attempt to compile. No Xcode environment access.
- Edit Swift files, UI layouts, config only.
- On task completion: instruct user to build in Xcode to verify.

## Working Agreement
- Before editing: read relevant files, report findings + short plan, wait for OK.
- Implement ONE step at a time; stop after each for review. No multi-file dumps.
- New table → RLS policies in same migration.
- Building in one person's area → do not touch/generate files in another's.
