import Foundation

enum AppConfig {
    /// Supabase project URL, e.g. https://abcd.supabase.co. Empty until the project exists.
    static let supabaseURL = ""
    /// Supabase anon (public) key. Safe to ship: row level security guards the data.
    static let supabaseAnonKey = ""

    static var backendConfigured: Bool { !supabaseURL.isEmpty && !supabaseAnonKey.isEmpty }

    static let privacyURL = URL(string: "https://keremsek99-wq.github.io/tideline-ios/privacy.html")!
    static let termsURL = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!
    static let supportEmail = "support@tideline.app"
}
