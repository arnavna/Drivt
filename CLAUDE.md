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

## Ownership (stay in your lane)
- **Person 1 — Backend & Auth:** Supabase setup, `schema.sql`, RLS/storage rules,
  `SupabaseClient.swift`, `AuthService`, `UserService`.
- **Person 2 — Garage & Spotting:** garage CRUD, camera, image upload, spot flow,
  writing `activities` rows when a car is spotted/added.
- **Person 3 — Social & Games:** friends/requests, the home feed (reads `activities`),
  weekly challenge, leaderboard, realtime.

When asked to build in one person's area, do not generate files from another's.