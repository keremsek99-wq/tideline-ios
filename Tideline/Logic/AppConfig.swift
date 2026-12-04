import Foundation

enum AppConfig {
    /// Supabase project URL, e.g. https://abcd.supabase.co. Empty until the project exists.
    static let supabaseURL = "https://svskntiqbuwqpywcelxu.supabase.co"
    /// Supabase publishable key. Public by design: grants and row level security guard the data.
    static let supabaseAnonKey = "sb_publishable_4QxQHy1FwG3UG0JAcOweeg_TIKdrOsS"

    static var backendConfigured: Bool { !supabaseURL.isEmpty && !supabaseAnonKey.isEmpty }

    static let privacyURL = URL(string: "https://keremsek99-wq.github.io/tideline-ios/privacy.html")!
    static let termsURL = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!
}
