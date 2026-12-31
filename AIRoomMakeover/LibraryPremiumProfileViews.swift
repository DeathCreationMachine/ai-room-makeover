import SwiftUI
import UIKit

// MARK: - My Designs

struct LibraryView: View {
    @EnvironmentObject var lang: LanguageManager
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
                        Text(lang.t("library.emptyTitle"))
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(Theme.ink)
                        Text(lang.t("library.emptyBody"))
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
            .navigationTitle(lang.t("tab.myDesigns"))
            .navigationBarTitleDisplayMode(.inline)
            .sheet(item: $selected) { project in
                ProjectDetailView(project: project)
            }
        }
    }
}

struct ProjectDetailView: View {
    @EnvironmentObject var lang: LanguageManager
    @EnvironmentObject var store: DesignStore
    @EnvironmentObject var api: APIClient
    @EnvironmentObject var monetization: MonetizationManager
    @Environment(\.dismiss) private var dismiss
    let project: DesignProject
    @State private var title: String = ""
    @State private var confirmDelete = false
    @State private var shareItem: CreateView.ShareItem?
    @State private var showReport = false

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
                    Text(lang.f("library.subtitle",
                                lang.catalog(project.style),
                                lang.catalog(project.roomType)))
                        .font(.system(size: 13.5))
                        .foregroundStyle(Theme.secondary)

                    TextField(lang.t("library.designName"), text: $title)
                        .padding(12)
                        .background(Theme.surface)
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.line))
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                    Button(lang.t("library.rename")) {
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
                            Label(lang.t("common.saveImage"), systemImage: "square.and.arrow.down")
                        }
                        .buttonStyle(PrimaryButtonStyle())
                        Button {
                            if let after = store.image(named: project.resultFile) {
                                shareItem = CreateView.ShareItem(
                                    image: ImageExport.watermarked(
                                        after, premium: api.isPremium || monetization.isPremium))
                            }
                        } label: {
                            Label(lang.t("common.share"), systemImage: "square.and.arrow.up")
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
                        Label(lang.t("common.shareCard"),
                              systemImage: "rectangle.on.rectangle")
                    }
                    .buttonStyle(SecondaryButtonStyle())

                    ShopThisLookView(roomType: project.roomType,
                                     style: project.style)

                    Button {
                        showReport = true
                    } label: {
                        Label(lang.t("common.reportDesign"), systemImage: "flag")
                    }
                    .font(.system(size: 14.5, weight: .medium))
                    .frame(maxWidth: .infinity)

                    Button(role: .destructive) {
                        confirmDelete = true
                    } label: {
                        Label(lang.t("library.deleteDesign"), systemImage: "trash")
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
                    Button(lang.t("common.close")) { dismiss() }
                }
            }
            .onAppear { title = project.title }
            .confirmationDialog(lang.t("library.deleteConfirm"),
                                isPresented: $confirmDelete,
                                titleVisibility: .visible) {
                Button(lang.t("common.delete"), role: .destructive) {
                    store.delete(project)
                    dismiss()
                }
                Button(lang.t("common.cancel"), role: .cancel) {}
            }
            .sheet(item: $shareItem) { item in
                ShareSheet(image: item.image)
            }
            .sheet(isPresented: $showReport) {
                ReportDesignView(roomType: project.roomType,
                                 style: project.style)
            }
        }
    }
}

// MARK: - Premium

struct PremiumView: View {
    @EnvironmentObject var lang: LanguageManager
    @EnvironmentObject var api: APIClient
    @EnvironmentObject var monetization: MonetizationManager
    @EnvironmentObject var ads: AdsManager

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(lang.t("premium.title"))
                        .font(.display(28))
                        .foregroundStyle(Theme.ink)
                    Text(lang.t("premium.body"))
                        .font(.system(size: 14.5))
                        .foregroundStyle(Theme.secondary)
                    CreditBadge(credits: api.availableCredits,
                                premium: api.isPremium || monetization.isPremium)
                        .padding(.top, 4)
                    VStack(alignment: .leading, spacing: 7) {
                        ForEach(["premium.benefit1", "premium.benefit2",
                                 "premium.benefit3"], id: \.self) { key in
                            Label(lang.t(key), systemImage: "checkmark.circle.fill")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(Theme.ink)
                        }
                    }
                    .padding(.top, 6)
                }

                planCard(
                    productID: ProductID.premiumYearly,
                    title: lang.t("premium.yearly"),
                    detail: yearlyDetail,
                    badge: monetization.yearlySavingsPercent().map {
                        lang.f("premium.save", "\($0)")
                    } ?? lang.t("premium.bestValue"))
                planCard(
                    productID: ProductID.premiumMonthly,
                    title: lang.t("premium.monthly"),
                    detail: lang.t("premium.detailMonthly"),
                    badge: nil)

                Text(lang.t("premium.renewal"))
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.muted)

                VStack(alignment: .leading, spacing: 12) {
                    SectionTitle(text: lang.t("premium.creditPacks"))
                    Text(lang.t("premium.packsBody"))
                        .font(.system(size: 13.5))
                        .foregroundStyle(Theme.secondary)
                    packRow(productID: ProductID.credits20, title: lang.t("premium.pack20"), credits: 20)
                    packRow(productID: ProductID.credits100, title: lang.t("premium.pack100"), credits: 100, popular: true)
                    if ads.adsEnabled {
                        Button {
                            ads.showRewarded {
                                Task { await api.claimRewardedCredit() }
                            }
                        } label: {
                            Label(lang.t("create.watchAd"),
                                  systemImage: "play.rectangle")
                        }
                        .buttonStyle(SecondaryButtonStyle())
                        .disabled(!ads.rewardedReady)
                        .opacity(ads.rewardedReady ? 1 : 0.45)
                    }
                }

                supportSection

                Button(lang.t("common.restorePurchases")) {
                    Task { await monetization.restore() }
                }
                .buttonStyle(SecondaryButtonStyle())

                HStack(spacing: 20) {
                    Link(lang.t("common.terms"), destination: AppConfig.termsURL)
                    Link(lang.t("common.privacy"), destination: AppConfig.privacyURL)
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
        .navigationTitle(lang.t("tab.premium"))
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await api.refreshCredits()
            await monetization.loadProducts()
        }
    }

    private var yearlyDetail: String {
        if let equivalent = monetization.yearlyMonthlyEquivalentText() {
            return lang.f("premium.yearlyEquivalent", equivalent)
        }
        return lang.t("premium.detailYearly")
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
                         ? lang.t("premium.perYear") : lang.t("premium.perMonth"))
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

    private func packRow(productID: String, title: String, credits: Int, popular: Bool = false) -> some View {
        Button {
            Task { await monetization.purchase(productID) }
        } label: {
            HStack {
                Image(systemName: "sparkles")
                    .foregroundStyle(Theme.accent)
                    .frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 7) {
                        Text(title)
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(Theme.ink)
                        if popular {
                            Text(lang.t("premium.mostPopular"))
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(Color.white)
                                .padding(.horizontal, 6)
                                .frame(height: 18)
                                .background(Theme.accent)
                                .clipShape(RoundedRectangle(cornerRadius: 5))
                        }
                    }
                    if let per = monetization.perCreditText(for: productID, credits: credits) {
                        Text(lang.f("premium.perCredit", per))
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.secondary)
                    }
                }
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
            SectionTitle(text: lang.t("premium.supportTitle"))
            Text(lang.t("premium.supportBody"))
                .font(.system(size: 13.5))
                .foregroundStyle(Theme.secondary)
            HStack(spacing: 12) {
                supportCard(productID: ProductID.supportSmall, title: lang.t("premium.small"))
                supportCard(productID: ProductID.supportMedium, title: lang.t("premium.medium"))
                supportCard(productID: ProductID.supportBig, title: lang.t("premium.big"))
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
    @EnvironmentObject var lang: LanguageManager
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
                            Text(lang.t("profile.guestTitle"))
                                .font(.system(size: 16, weight: .semibold))
                            Text(lang.t("profile.guestBody"))
                                .font(.system(size: 13))
                                .foregroundStyle(Theme.secondary)
                            Button(lang.t("common.signIn")) { showAuth = true }
                                .buttonStyle(PrimaryButtonStyle())
                        }
                        .padding(.vertical, 4)
                    }
                }

                Section(lang.t("profile.yourPlan")) {
                    HStack {
                        Text(lang.t("profile.credits"))
                        Spacer()
                        Text("\(api.availableCredits)")
                            .foregroundStyle(Theme.secondary)
                    }
                    HStack {
                        Text(lang.t("tab.premium"))
                        Spacer()
                        Text(api.isPremium || monetization.isPremium ? lang.t("common.active") : lang.t("common.notActive"))
                            .foregroundStyle(Theme.secondary)
                    }
                    Button(lang.t("common.restorePurchases")) {
                        Task { await monetization.restore() }
                    }
                    Link(lang.t("common.manageSubscription"),
                         destination: URL(string:
                            "https://apps.apple.com/account/subscriptions")!)
                }

                Section(lang.t("profile.appearance")) {
                    Picker(lang.t("profile.appearance"), selection: $appearanceRaw) {
                        ForEach(Appearance.allCases) { option in
                            Text(option.label).tag(option.rawValue)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }

                Section(lang.t("profile.language")) {
                    Picker(lang.t("profile.language"),
                           selection: $lang.pref) {
                        ForEach(LanguagePref.allCases) { option in
                            Text(option.label).tag(option)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }

                Section(lang.t("profile.help")) {
                    NavigationLink(lang.t("profile.helpSupport")) { HelpView() }
                    Link(lang.t("common.privacy"), destination: AppConfig.privacyURL)
                    Link(lang.t("common.terms"), destination: AppConfig.termsURL)
                }

                if auth.user != nil {
                    Section {
                        Button(lang.t("profile.signOut")) { auth.signOut() }
                        Button(lang.t("profile.deleteAccount"), role: .destructive) {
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
            .navigationTitle(lang.t("tab.profile"))
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $showAuth) { AuthSheet() }
            .confirmationDialog(
                lang.t("profile.deleteConfirm"),
                isPresented: $confirmDelete, titleVisibility: .visible) {
                Button(lang.t("profile.deleteAccount"), role: .destructive) {
                    Task { _ = await auth.deleteAccount() }
                }
                Button(lang.t("common.cancel"), role: .cancel) {}
            }
            .task { await api.refreshCredits() }
        }
    }
}

struct HelpView: View {
    @EnvironmentObject var lang: LanguageManager
    @EnvironmentObject var monetization: MonetizationManager

    /// (question key, answer key)
    private let faqs: [(String, String)] = [
        ("faq1.q", "faq1.a"), ("faq2.q", "faq2.a"),
        ("faq3.q", "faq3.a"), ("faq4.q", "faq4.a"),
        ("faq5.q", "faq5.a"), ("faq6.q", "faq6.a"),
        ("faq7.q", "faq7.a"),
    ]

    var body: some View {
        List {
            Section(lang.t("help.faq")) {
                ForEach(faqs, id: \.0) { faq in
                    DisclosureGroup(lang.t(faq.0)) {
                        Text(lang.t(faq.1))
                            .font(.system(size: 14))
                            .foregroundStyle(Theme.secondary)
                    }
                }
            }
            Section(lang.t("help.contact")) {
                Link(lang.t("help.emailSupport"),
                     destination: URL(string: "mailto:\(AppConfig.supportEmail)")!)
                Link(lang.t("help.supportPage"), destination: AppConfig.supportURL)
                Button(lang.t("common.restorePurchases")) {
                    Task { await monetization.restore() }
                }
                Link(lang.t("common.manageSubscription"),
                     destination: URL(string:
                        "https://apps.apple.com/account/subscriptions")!)
            }
            Section(lang.t("help.legal")) {
                Link(lang.t("common.privacy"), destination: AppConfig.privacyURL)
                Link(lang.t("common.terms"), destination: AppConfig.termsURL)
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle(lang.t("profile.helpSupport"))
        .navigationBarTitleDisplayMode(.inline)
    }
}
