import Foundation

/// One place for every value filled in outside the code. The app
/// compiles with placeholders; affected features say honestly that
/// they are not set up yet instead of failing silently.
enum AppConfig {
    static let apiBaseURL = "https://ai-room-makeover-api.abdulrahman-apps.workers.dev"

    // TODO(main-agent): Google iOS OAuth client for
    // com.abdulrahman.airoommakeover; reversed ID goes in Info.plist and the
    // same ID in the backend GOOGLE_CLIENT_IDS var.
    static let googleIOSClientID = "TODO_GOOGLE_IOS_CLIENT_ID"

    // TODO(main-agent): Appodeal app key for the AI Room Makeover iOS app.
    static let appodealAppKey = "TODO_APPODEAL_APP_KEY"

    static let supportEmail = "squidsaifsupport@gmail.com"
    static let privacyURL = URL(string: "https://deathcreationmachine.github.io/ai-room-makeover/privacy.html")!
    static let termsURL = URL(string: "https://deathcreationmachine.github.io/ai-room-makeover/terms.html")!
    static let supportURL = URL(string: "https://deathcreationmachine.github.io/ai-room-makeover/")!

    static var googleConfigured: Bool { !googleIOSClientID.hasPrefix("TODO") }
    static var adsConfigured: Bool { !appodealAppKey.hasPrefix("TODO") }
}

/// Product catalogue. Prices shown in the app come from StoreKit;
/// fallbacks are only for before products load / ASC setup.
enum ProductID {
    static let premiumMonthly = "com.abdulrahman.airoommakeover.premium.monthly"
    static let premiumYearly = "com.abdulrahman.airoommakeover.premium.yearly"
    static let credits20 = "com.abdulrahman.airoommakeover.credits.20"
    static let credits100 = "com.abdulrahman.airoommakeover.credits.100"
    static let supportSmall = "com.abdulrahman.airoommakeover.support.small"
    static let supportMedium = "com.abdulrahman.airoommakeover.support.medium"
    static let supportBig = "com.abdulrahman.airoommakeover.support.big"

    static let all = [premiumMonthly, premiumYearly, credits20, credits100,
                      supportSmall, supportMedium, supportBig]
    static let subscriptions = [premiumMonthly, premiumYearly]

    static let fallbackPrice: [String: String] = [
        premiumMonthly: "$5.99",
        premiumYearly: "$39.99",
        credits20: "$2.99",
        credits100: "$9.99",
        supportSmall: "$5.99",
        supportMedium: "$9.99",
        supportBig: "$15.99",
    ]
}
