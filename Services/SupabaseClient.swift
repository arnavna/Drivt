import Supabase
import Foundation

// Add via Xcode → File → Add Package Dependencies:
// https://github.com/supabase/supabase-swift  (Up to Next Major: 2.0.0)

let supabase = SupabaseClient(
    supabaseURL: URL(string: "YOUR_SUPABASE_URL")!,
    supabaseKey: "YOUR_SUPABASE_ANON_KEY"
)
