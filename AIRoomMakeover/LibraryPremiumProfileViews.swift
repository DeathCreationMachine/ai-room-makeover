import SwiftUI
import UIKit

// MARK: - My Designs

struct LibraryView: View {
    @EnvironmentObject var store: DesignStore
    @State private var selected: DesignProject?

    private let columns = [GridItem(.flexible(), spacing: 12),
                           GridItem(.flexible(), spacing: 12)]

    var body: some View {
        NavigationStack {
            Group {
                if store.projects.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "photo.stack")
                            .font(.system(size: 34, weight: .light))
                            .foregroundStyle(Theme.muted)
                        Text("No designs yet")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(Theme.ink)
                        Text("Your redesigned rooms will live here, "
                             + "with the original photo beside each one.")
                            .font(.system(size: 14))
                            .foregroundStyle(Theme.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 32)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVGrid(columns: columns, spacing: 16) {
                            ForEach(store.projects) { project in
                                Button {
                                    selected = project
                                } label: {
                                    ProjectThumb(project: project)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(Theme.pagePadding)
                    }
                }
            }
            .background(Theme.background)
            .navigationTitle("My Designs")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(item: $selected) { project in
                ProjectDetailView(project: project)
            }
        }
    }
}

struct ProjectDetailView: View {
    @EnvironmentObject var store: DesignStore
    @EnvironmentObject var api: APIClient
    @EnvironmentObject var monetization: MonetizationManager
    @Environment(\.dismiss) private var dismiss
    let project: DesignProject
    @State private var title: String = ""
    @State private var confirmDelete = false
    @State private var shareItem: CreateView.ShareItem?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let before = store.image(named: project.originalFile),
                       let after = store.image(named: project.resultFile) {
                        BeforeAfterSlider(before: before, after: after)
                            .aspectRatio(before.size.width / max(before.size.height, 1),
                                         contentMode: .fit)
                            .frame(maxHeight: 440)
                    }
                    Text("\(project.style) · \(project.roomType)")
                        .font(.system(size: 13.5))
                        .foregroundStyle(Theme.secondary)

                    TextField("Design name", text: $title)
                        .padding(12)
                        .background(Theme.surface)
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.line))
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                    Button("Rename") {
                        store.rename(project, to: title)
                    }
                    .buttonStyle(SecondaryButtonStyle())
                    .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty
                              || title == project.title)

                    HStack(spacing: 12) {
                        Button {
                            if let after = store.image(named: project.resultFile) {
                                UIImageWriteToSavedPhotosAlbum(
                                    ImageExport.watermarked(after, premium: api.isPremium || monetization.isPremium),
                                    nil, nil, nil)
                            }
                        } label: {
                            Label("Save image", systemImage: "square.and.arrow.down")
                        }
                        .buttonStyle(PrimaryButtonStyle())
                        Button {
                            if let after = store.image(named: project.resultFile) {
                                shareItem = CreateView.ShareItem(
                                    image: ImageExport.watermarked(
                                        after, premium: api.isPremium || monetization.isPremium))
                            }
                        } label: {
                            Label("Share", systemImage: "square.and.arrow.up")
                        }
                        .buttonStyle(SecondaryButtonStyle())
                    }

                    Button {
                        if let before = store.image(named: project.originalFile),
                           let after = store.image(named: project.resultFile) {
                            shareItem = CreateView.ShareItem(
                                image: ImageExport.shareCard(
                                    before: before, after: after,
                                    style: project.style,
                                    roomType: project.roomType,
                                    premium: api.isPremium || monetization.isPremium))
                        }
                    } label: {
                        Label("Share before / after card",
                              systemImage: "rectangle.on.rectangle")
                    }
                    .buttonStyle(SecondaryButtonStyle())

                    ShopThisLookView(roomType: project.roomType,
                                     style: project.style)

                    Button(role: .destructive) {
                        confirmDelete = true
                    } label: {
                        Label("Delete design", systemImage: "trash")
                    }
                    .font(.system(size: 14.5, weight: .medium))
                    .frame(maxWidth: .infinity)
                    .padding(.top, 4)
                }
                .padding(Theme.pagePadding)
            }
            .background(Theme.background)
            .navigationTitle(project.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
            .onAppear { title = project.title }
            .confirmationDialog("Delete this design?",
                                isPresented: $confirmDelete,
                                titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    store.delete(project)
                    dismiss()
                }
                Button("Cancel", role: .cancel) {}
            }
            .sheet(item: $shareItem) { item in
                ShareSheet(image: item.image)
            }
        }
    }
}

// MARK: - Premium

struct PremiumView: View {
    @EnvironmentObject var api: APIClient
    @EnvironmentObject var monetization: MonetizationManager
    @EnvironmentObject var ads: AdsManager

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("AI Room Makeover Premium")
                        .font(.display(28))
                        .foregroundStyle(Theme.ink)
                    Text("50 design credits every month, every style, "
                         + "downloads with no watermark and no ads.")
                        .font(.system(size: 14.5))
                        .foregroundStyle(Theme.secondary)
                    CreditBadge(credits: api.availableCredits,
                                premium: api.isPremium || monetization.isPremium)
                        .padding(.top, 4)
                }

                planCard(
                    productID: ProductID.premiumYearly,
                    title: "Yearly",
                    detail: "50 credits a month · best value",
                    badge: "Best value")
                planCard(
                    productID: ProductID.premiumMonthly,
                    title: "Monthly",
                    detail: "50 credits a month",
                    badge: nil)

                Text("Subscriptions renew automatically unless cancelled at "
                     + "least 24 hours before the period ends. Manage or cancel "
                     + "anytime in your Apple Account subscription settings. "
                     + "Payment is charged to your Apple Account.")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.muted)

                VStack(alignment: .leading, spacing: 12) {
                    SectionTitle(text: "Credit packs")
                    Text("One credit per design. Packs never expire and "
                         + "work with or without Premium.")
                        .font(.system(size: 13.5))
                        .foregroundStyle(Theme.secondary)
                    packRow(productID: ProductID.credits20, title: "20 credits")
                    packRow(productID: ProductID.credits100, title: "100 credits")
                    if ads.adsEnabled {
                        Button {
                            ads.showRewarded {
                                Task { await api.claimRewardedCredit() }
                            }
                        } label: {
                            Label("Watch an ad for 1 credit",
                                  systemImage: "play.rectangle")
                        }
                        .buttonStyle(SecondaryButtonStyle())
                        .disabled(!ads.rewardedReady)
                        .opacity(ads.rewardedReady ? 1 : 0.45)
                    }
                }

                supportSection

                Button("Restore purchases") {
                    Task { await monetization.restore() }
                }
                .buttonStyle(SecondaryButtonStyle())

                HStack(spacing: 20) {
                    Link("Terms of Use", destination: AppConfig.termsURL)
                    Link("Privacy Policy", destination: AppConfig.privacyURL)
                }
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Theme.accentDark)
                .frame(maxWidth: .infinity)

                if let message = monetization.message ?? api.message {
                    Text(message)
                        .font(.system(size: 13.5))
                        .foregroundStyle(Theme.secondary)
                        .frame(maxWidth: .infinity, alignment: .center)
                }
                if monetization.isWorking {
                    ProgressView().frame(maxWidth: .infinity)
                }
            }
            .padding(Theme.pagePadding)
        }
        .background(Theme.background)
        .navigationTitle("Premium")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await api.refreshCredits()
            await monetization.loadProducts()
        }
    }

    private func planCard(productID: String, title: String,
                          detail: String, badge: String?) -> some View {
        Button {
            Task { await monetization.purchase(productID) }
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Text(title)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(Theme.ink)
                        if let badge {
                            Text(badge)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Color.white)
                                .padding(.horizontal, 7)
                                .frame(height: 20)
                                .background(Theme.accent)
                                .clipShape(RoundedRectangle(cornerRadius: 6))
                        }
                    }
                    Text(detail)
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.secondary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text(monetization.priceText(for: productID))
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Theme.ink)
                    Text(productID == ProductID.premiumYearly
                         ? "per year" : "per month")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.muted)
                }
            }
            .padding(16)
            .background(Theme.surface)
            .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.cardRadius)
                    .stroke(badge == nil ? Theme.line : Theme.accent,
                            lineWidth: badge == nil ? 1 : 2)
            )
        }
        .buttonStyle(.plain)
        .disabled(monetization.isWorking)
    }

    private func packRow(productID: String, title: String) -> some View {
        Button {
            Task { await monetization.purchase(productID) }
        } label: {
            HStack {
                Image(systemName: "sparkles")
                    .foregroundStyle(Theme.accent)
                    .frame(width: 24)
                Text(title)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Theme.ink)
                Spacer()
                Text(monetization.priceText(for: productID))
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.ink)
            }
            .padding(14)
            .background(Theme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.line))
        }
        .buttonStyle(.plain)
        .disabled(monetization.isWorking)
    }

    private var supportSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(text: "Support AI Room Makeover")
            Text("Enjoying AI Room Makeover? Support our journey and help us make "
                 + "interior design more accessible to everyone. Support "
                 + "purchases are voluntary and separate from Premium.")
                .font(.system(size: 13.5))
                .foregroundStyle(Theme.secondary)
            HStack(spacing: 12) {
                supportCard(productID: ProductID.supportSmall, title: "Small")
                supportCard(productID: ProductID.supportMedium, title: "Medium")
                supportCard(productID: ProductID.supportBig, title: "Big")
            }
        }
    }

    private func supportCard(productID: String, title: String) -> some View {
        Button {
            Task { await monetization.purchase(productID) }
        } label: {
            VStack(spacing: 6) {
                Image(systemName: "heart")
                    .font(.system(size: 17))
                    .foregroundStyle(Theme.accent)
                Text(title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                Text(monetization.priceText(for: productID))
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background(Theme.surface)
            .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius))
            .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius).stroke(Theme.line))
        }
        .buttonStyle(.plain)
        .disabled(monetization.isWorking)
    }
}

// MARK: - Profile + Help

struct ProfileView: View {
    @EnvironmentObject var auth: AuthManager
    @EnvironmentObject var api: APIClient
    @EnvironmentObject var monetization: MonetizationManager
    @State private var showAuth = false
    @State private var confirmDelete = false
    @AppStorage("appearance") private var appearanceRaw = Appearance.system.rawValue

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if let user = auth.user {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(user.label)
                                .font(.system(size: 16, weight: .semibold))
                            Text(user.providerLabel)
                                .font(.system(size: 13))
                                .foregroundStyle(Theme.secondary)
                        }
                        .padding(.vertical, 4)
                    } else {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Designing as a guest")
                                .font(.system(size: 16, weight: .semibold))
                            Text("Sign in to keep credits and Premium "
                                 + "attached to your account.")
                                .font(.system(size: 13))
                                .foregroundStyle(Theme.secondary)
                            Button("Sign in") { showAuth = true }
                                .buttonStyle(PrimaryButtonStyle())
                        }
                        .padding(.vertical, 4)
                    }
                }

                Section("Your plan") {
                    HStack {
                        Text("Credits")
                        Spacer()
                        Text("\(api.availableCredits)")
                            .foregroundStyle(Theme.secondary)
                    }
                    HStack {
                        Text("Premium")
                        Spacer()
                        Text(api.isPremium || monetization.isPremium ? "Active" : "Not active")
                            .foregroundStyle(Theme.secondary)
                    }
                    Button("Restore purchases") {
                        Task { await monetization.restore() }
                    }
                    Link("Manage subscription",
                         destination: URL(string:
                            "https://apps.apple.com/account/subscriptions")!)
                }

                Section("Appearance") {
                    Picker("Appearance", selection: $appearanceRaw) {
                        ForEach(Appearance.allCases) { option in
                            Text(option.label).tag(option.rawValue)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }

                Section("Help") {
                    NavigationLink("Help and support") { HelpView() }
                    Link("Privacy Policy", destination: AppConfig.privacyURL)
                    Link("Terms of Use", destination: AppConfig.termsURL)
                }

                if auth.user != nil {
                    Section {
                        Button("Sign out") { auth.signOut() }
                        Button("Delete account", role: .destructive) {
                            confirmDelete = true
                        }
                    }
                }

                if let message = auth.message ?? monetization.message {
                    Section {
                        Text(message)
                            .font(.system(size: 13.5))
                            .foregroundStyle(Theme.secondary)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Profile")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $showAuth) { AuthSheet() }
            .confirmationDialog(
                "Delete your account? Credits, Premium status on our "
                + "server and generation history are removed. Saved "
                + "designs on this device stay.",
                isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete account", role: .destructive) {
                    Task { _ = await auth.deleteAccount() }
                }
                Button("Cancel", role: .cancel) {}
            }
            .task { await api.refreshCredits() }
        }
    }
}

struct HelpView: View {
    @EnvironmentObject var monetization: MonetizationManager

    private let faqs: [(String, String)] = [
        ("How many credits does a design cost?",
         "One credit per generated design. A credit is only used when "
         + "the design finishes successfully — failed designs are free."),
        ("What do I get for free?",
         "Every new user gets one free design. After that, Premium "
         + "includes 50 credits a month and credit packs add more."),
        ("Will the AI keep my room's layout?",
         "The AI is instructed to preserve walls, windows, doors and "
         + "camera perspective, and restyle furniture, colors and light. "
         + "Results are design inspiration, not architectural plans."),
        ("Where are my photos stored?",
         "Your original and redesigned images stay on your device. "
         + "The photo you submit is sent to our design service to "
         + "generate the redesign and is not stored on the server."),
        ("How do subscriptions renew?",
         "Premium renews automatically unless cancelled at least 24 "
         + "hours before the period ends. Manage or cancel in your "
         + "Apple Account subscription settings."),
        ("How do refunds work?",
         "Purchases are handled by Apple. Request a refund at "
         + "reportaproblem.apple.com."),
    ]

    var body: some View {
        List {
            Section("Frequently asked questions") {
                ForEach(faqs, id: \.0) { faq in
                    DisclosureGroup(faq.0) {
                        Text(faq.1)
                            .font(.system(size: 14))
                            .foregroundStyle(Theme.secondary)
                    }
                }
            }
            Section("Contact") {
                Link("Email support",
                     destination: URL(string: "mailto:\(AppConfig.supportEmail)")!)
                Link("Support page", destination: AppConfig.supportURL)
                Button("Restore purchases") {
                    Task { await monetization.restore() }
                }
                Link("Manage subscription",
                     destination: URL(string:
                        "https://apps.apple.com/account/subscriptions")!)
            }
            Section("Legal") {
                Link("Privacy Policy", destination: AppConfig.privacyURL)
                Link("Terms of Use", destination: AppConfig.termsURL)
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("Help and support")
        .navigationBarTitleDisplayMode(.inline)
    }
}
