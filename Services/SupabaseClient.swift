import Foundation
import Supabase
import Combine

/// Shared Supabase client for the whole app.
///
/// Uses the **publishable** key (`sb_publishable_...`), which is safe to ship in the
/// binary — Row Level Security is what protects data, not key secrecy. The **secret**
/// key must NEVER appear here.
///
/// Access it anywhere as the global `supabase`, and always go through the service
/// layer (AuthService, UserService, …) rather than calling `supabase.from(...)` in views.
let supabase = SupabaseClient(
    // Project URL — Supabase dashboard → Project Settings → Data API → "Project URL".
    // Looks like https://<project-ref>.supabase.co
    supabaseURL: URL(string: "https://qsavrujozvdlqkdfcahn.supabase.co")!,

    // Publishable key — Supabase dashboard → Project Settings → API Keys.
    // Starts with "sb_publishable_". Safe to commit/ship. Do NOT paste the secret key.
    supabaseKey: "sb_publishable_EVamXEdFe41SKTzmZs1kQQ_JBDsgF8Q"
)
