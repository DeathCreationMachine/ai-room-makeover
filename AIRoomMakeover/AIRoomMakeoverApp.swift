import SwiftUI

#if canImport(GoogleSignIn)
import GoogleSignIn
#endif

@main
struct AIRoomMakeoverApp: App {
    @StateObject private var auth = AuthManager()
    @StateObject private var api = APIClient()
    @StateObject private var store = DesignStore()
    @StateObject private var monetization = MonetizationManager()
    @StateObject private var ads = AdsManager()
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("appearance") private var appearanceRaw = Appearance.system.rawValue

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(auth)
                .environmentObject(api)
                .environmentObject(store)
                .environmentObject(monetization)
                .environmentObject(ads)
                .tint(Theme.accent)
                .preferredColorScheme(
                    Appearance(rawValue: appearanceRaw)?.colorScheme)
                .onOpenURL { url in
                    #if canImport(GoogleSignIn)
                    GIDSignIn.sharedInstance.handle(url)
                    #endif
                }
                .task {
                    api.tokenProvider = { [weak auth] in auth?.sessionToken }
                    monetization.onTransaction = { [weak api] productID, transactionID in
                        Task { await api?.claimPurchase(
                            productID: productID, transactionID: transactionID) }
                    }
                    auth.onSignedIn = { [weak api] in
                        Task { await api?.refreshCredits() }
                    }
                    await api.refreshCredits()
                    ads.isPremium = api.isPremium || monetization.isPremium
                    ads.start()
                }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active {
                        Task {
                            await api.refreshCredits()
                            ads.isPremium = api.isPremium || monetization.isPremium
                        }
                    }
                }
                .onChange(of: monetization.isPremium) { _, premium in
                    ads.isPremium = premium || api.isPremium
                }
                .onChange(of: api.credits) { _, _ in
                    ads.isPremium = api.isPremium || monetization.isPremium
                }
        }
    }
}

struct RootView: View {
    var body: some View {
        TabView {
            HomeView()
                .tabItem { Label("Home", systemImage: "house") }
            ExploreView()
                .tabItem { Label("Explore", systemImage: "safari") }
            LibraryView()
                .tabItem { Label("My Designs", systemImage: "photo.stack") }
            NavigationStack { PremiumView() }
                .tabItem { Label("Premium", systemImage: "crown") }
            ProfileView()
                .tabItem { Label("Profile", systemImage: "person.crop.circle") }
        }
    }
}
