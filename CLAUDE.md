# CarApp — Project Context

A car-focused social app for iOS. Users log a garage of cars, spot cars in the wild
during weekly challenges, add friends, and see a live activity feed.

## Stack
- **iOS / SwiftUI**, Swift concurrency (async/await everywhere — no completion handlers).
- **Supabase** backend: Postgres + Auth + Storage + Realtime.
- Swift SDK: `supabase-swift`. Auth SDK: `GoogleSignIn-iOS`.

## Supabase
- Shared client lives in `SupabaseClient.swift` as a global `supabase`.
- Uses the **publishable** key (`sb_publishable_...`) — safe to ship. The **secret**
  key must NEVER appear in the app. RLS is what protects data, not key secrecy.
- Full database schema is in `schema.sql` (already applied to the project). Treat the
  table/column names there as the source of truth; do not invent new ones.

## Auth (Google, native)
- Native Google Sign In via `GoogleSignIn-iOS`, then
  `supabase.auth.signInWithIdToken(credentials: OpenIDConnectCredentials(provider: .google, idToken:, accessToken:))`.
- `GIDClientID` is set in Info.plist; the reversed client ID is a URL scheme.
- Supabase Google provider has **Skip nonce checks** ON (required for the iOS SDK).
- A DB trigger auto-creates a `profiles` row on first sign-in, pulling name from
  Google metadata. Do not insert into `profiles` manually on signup.

## Auth flow (routing + email/password)
All auth lives in `AuthService` (owns `session`, published) + `Features/Auth/`.
`AuthService` is created once in `StealthStartupApp` and injected into `RootView`.
Sign In and Sign Up are two clearly separate screens (no shared "smart email"
funnel, no account-linking side flow) — `WelcomeView` → `SignUpView` /
`SignInView`, each with its own Google button. The one deep link handled in
this app is the password-reset link (see below); everything else (signup
confirmation) is still a 6-digit emailed code via `verifyOTP`.

- **Routing state machine** is `RootView`, which branches on `AuthService`:
  1. `session == nil` → `WelcomeView` (the auth `NavigationStack`: Create
     Account / Sign In / Continue with Google).
  2. session + `profile.username == nil` → `OnboardingView`; else `RootTabView`.
  `ResetPasswordView` is *not* a branch of this — see below for why it's a
  separate `fullScreenCover`.
- **`isRecoveringPassword`** exists because a password-reset link establishes a
  *real* session on exchange — which would otherwise route straight to Home
  before the user actually sets a new password. Set by
  `handlePasswordRecoveryLink` (before the exchange even starts), cleared by
  `updatePassword` on success (or on a failed exchange).
  - `RootView` does **not** branch directly on this flag the way the old
    `isLinkingPassword` used to. It's presented via
    `.fullScreenCover(isPresented: $showResetPassword)`, where
    `showResetPassword` is local `@State` that an `.onChange(of:
    auth.isRecoveringPassword)` flips to `true` — but never back to `false`
    automatically. Two reasons: (1) the flag flips on *before* `session(from:)`
    resolves, so a plain `if session == nil { WelcomeView } else if
    isRecoveringPassword { ResetPasswordView }` branch would keep showing
    WelcomeView during that gap (or forever, if the exchange fails) because
    `session == nil` is checked first; a cover presents immediately regardless
    of `session`. (2) `updatePassword` clears the flag the instant it succeeds,
    which would yank the screen away before the user sees a confirmation —
    `ResetPasswordView` dismisses itself (via `@Environment(\.dismiss)`) only
    after the user acknowledges a success alert.
- **Sign up**: `SignUpView` collects email + password + confirm password →
  `signUp` → if confirmation required, push `EmailVerificationView` (6-digit
  code, `verifyOTP type: .signup`). An unverified account never reaches Home.
  - **The `.emailInUse` case**: when "Confirm email" is on, Supabase does
    *not* error on `signUp` for an already-registered address — it silently
    returns an obfuscated user with no identities and sends no email, to avoid
    account enumeration. `AuthService.signUp` detects this
    (`user.identities?.isEmpty ?? true`) and returns `.emailInUse` instead of
    `.confirmationRequired`, so `SignUpView` can tell the user to sign in
    instead of leaving them stuck on the OTP screen waiting for a code that's
    never coming. (A real `.emailExists` thrown error — the non-obfuscated
    case — is also handled, separately.)
- **Sign in**: `SignInView` collects email + password → `signIn`. The Google
  edge case: a Google-only account has no password, so a wrong-password
  attempt here comes back as `.invalidCredentials`, identical to a genuine
  typo. On that error, `SignInView` calls `authProviders(for:)` — if the email
  resolves to a Google-only identity, it tells the user to use the Google
  button instead of a generic "wrong password" message.
- **Forgot password is link-based, not OTP** — this is the one place in the
  app with real deep-link handling:
  - `requestPasswordReset` calls `resetPasswordForEmail(email:redirectTo:)`
    with `redirectTo` fixed to `apex://reset-password` (reusing the existing
    `apex://` scheme registered for referral links — see `ReferralService`).
    Supabase's "Reset Password" email template is a clickable link
    (`{{ .ConfirmationURL }}`), unlike signup confirmation — leave that
    template on its default, do NOT switch it to `{{ .Token }}`.
  - `StealthStartupApp`'s `.onOpenURL` calls
    `auth.handlePasswordRecoveryLink(url)` for every incoming URL, alongside
    the existing Google callback and referral-link handling. It matches the
    URL's scheme+host against `apex://reset-password` (the fixed `redirectTo`
    above) — **not** by sniffing a `type=recovery` query param. Supabase's docs
    only confirm that param on the server-side `/verify` link, not on what
    actually lands back on our own `redirectTo`; relying on it silently no-op'd
    this method with the deep link doing nothing visible. Since we chose
    `redirectTo` ourselves, matching against it directly is the one signal
    guaranteed to be there.
  - This project's default auth flow type is **PKCE**, and in PKCE mode
    `session(from:)` only ever emits a `.signedIn` `AuthChangeEvent` — never
    `.passwordRecovery` (that event is implicit-flow only). So
    `handlePasswordRecoveryLink` cannot rely on `authStateChanges` to detect a
    recovery link either.
  - `ResetPasswordView` (New Password + Confirm Password) is presented as soon
    as the redirect is recognized, not once the exchange finishes — see the
    `isRecoveringPassword` bullet above. It calls `updatePassword`.
- **`updatePassword`**: only the actual password write decides success/failure;
  the follow-up `refreshSessionUser()` (`GET /user`) is best-effort (`try?`) and
  must never turn a successful write into a thrown error. On success it clears
  `isRecoveringPassword`; the session from the recovery link is still valid at
  that point, so once `ResetPasswordView` dismisses, `RootView` naturally shows
  onboarding/tabs underneath rather than forcing a fresh sign-in.
- **Supabase dashboard requirement** (not settable from code): the "Confirm
  signup" email template must use `{{ .Token }}` (not `{{ .ConfirmationURL }}`)
  so Supabase emails a numeric code instead of a link. The "Reset Password"
  template is the opposite — leave it on `{{ .ConfirmationURL }}` (the
  default), since the app now handles that one as a real link via
  `apex://reset-password`. Also add `apex://reset-password` to the project's
  Auth → URL Configuration → Redirect URLs allow-list, or `resetPasswordForEmail`'s
  `redirectTo` will be rejected.

## Storage
- Buckets: `avatars`, `car-images`, `spot-images` (all public read).
- Upload path convention: `<userID>/<filename>`. RLS only lets a user write into
  their own `<userID>/` folder — respect this or uploads will be rejected.

## Database tables (see schema.sql for full columns)
- `profiles`     — one per user; `daily_driver_car_id`, `avatar_url`, `created_at` (join date)
- `cars`         — garage + dream cars; `car_type` is 'owned' or 'dream'; `owner_id`
- `car_spots`    — spot events; `spotter_id`, `challenge_id`; leaderboard = COUNT per user
- `drives`       — logged drives; `driver_id`, `car_id`
- `friendships`  — requests + friends in one; `requester_id`, `addressee_id`, `status`
- `groups` / `group_members` — named subsets of friends
- `challenges`   — the weekly challenge; one `is_active` at a time for MVP
- `activities`   — unified feed; `type` in ('car_spotted','car_added','drive_logged'),
                   with the matching `car_id` / `car_spot_id` / `drive_id` set

## Conventions
- Data access goes through a **service layer** (e.g. `AuthService`, `UserService`,
  `GarageService`, `SocialService`), never raw `supabase.from(...)` calls in views.
- Services are actors or classes with async methods that throw. Views call them via
  `.task { }` and handle errors in the UI.
- Model structs are `Codable` and match table columns exactly (snake_case columns →
  use CodingKeys or a snake_case decoder).
- RLS gotcha: a table with RLS enabled but no policy rejects everything. Any NEW table
  needs its policies added in the same migration.

  ## Build & Compilation Restrictions
- DO NOT attempt to run `xcodebuild` or compile the iOS project. 
- You do not have access to the Xcode build environment.
- Focus entirely on editing Swift files, UI layouts, and configuration files.
- If you complete a task, instruct the user to run the build in Xcode to verify.

## Working agreement
- Before editing, read the relevant files, report findings + a short plan, and wait for my OK.
- Implement ONE step at a time; stop after each for review. No multi-file dumps.
- Any new table ships with its RLS policies in the same migration.
- When asked to build in one person's area, do not generate files from another's.