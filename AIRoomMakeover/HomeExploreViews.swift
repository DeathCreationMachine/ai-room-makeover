import SwiftUI
import UIKit

struct HomeView: View {
    @EnvironmentObject var lang: LanguageManager
    @EnvironmentObject var api: APIClient
    @EnvironmentObject var store: DesignStore
    @State private var showCreate = false
    @State private var createStyle: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    header
                    startCard
                    featuredStyles
                    if !store.projects.isEmpty {
                        recentProjects
                    }
                }
                .padding(Theme.pagePadding)
            }
            .background(Theme.background)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Text("AI Room Makeover")
                        .font(.display(20))
                        .foregroundStyle(Theme.ink)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    CreditBadge(credits: api.availableCredits,
                                premium: api.isPremium)
                }
                .bareToolbarItem
            }
            .safeAreaInset(edge: .bottom) { AdBannerSlot() }
            .sheet(isPresented: $showCreate) {
                CreateView(initialStyle: createStyle)
            }
            .task { await api.refreshCredits() }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(lang.t("home.headline"))
                .font(.display(32))
                .foregroundStyle(Theme.ink)
            Text(api.availableCredits > 0
                 ? lang.f("home.subtitleCredits",
                          L.creditsText(api.availableCredits))
                 : lang.t("home.subtitle"))
                .font(.system(size: 14.5))
                .foregroundStyle(Theme.secondary)
        }
    }

    private var startCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 0) {
                ForEach(Array([Color(red: 0.90, green: 0.85, blue: 0.76),
                               Color(red: 0.76, green: 0.62, blue: 0.47),
                               Color(red: 0.55, green: 0.44, blue: 0.35),
                               Color(red: 0.36, green: 0.32, blue: 0.29)].enumerated()),
                        id: \.offset) { _, color in
                    color.frame(maxWidth: .infinity)
                }
            }
            .frame(height: 84)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(alignment: .bottomLeading) {
                Image(systemName: "sofa")
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(Theme.ink)
                    .padding(9)
                    .background(Theme.surface.opacity(0.92))
                    .clipShape(RoundedRectangle(cornerRadius: 9))
                    .padding(12)
            }

            Text(lang.t("home.redesignTitle"))
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Theme.ink)
            Text(lang.t("home.redesignBody"))
                .font(.system(size: 14))
                .foregroundStyle(Theme.secondary)

            Button(lang.t("home.start")) {
                createStyle = nil
                showCreate = true
            }
            .buttonStyle(PrimaryButtonStyle())
        }
        .padding(16)
        .background(Theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius))
        .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius).stroke(Theme.line))
    }

    private var featuredStyles: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(text: lang.t("home.featured"))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(Catalog.styles.prefix(6)) { style in
                        StyleCard(style: style)
                            .frame(width: 190)
                            .onTapGesture {
                                createStyle = style.name
                                showCreate = true
                            }
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    private var recentProjects: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(text: lang.t("home.recent"))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(store.projects.prefix(8)) { project in
                        ProjectThumb(project: project)
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }
}

struct ProjectThumb: View {
    @EnvironmentObject var store: DesignStore
    let project: DesignProject

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let image = store.image(named: project.resultFile) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 150, height: 110)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            } else {
                RoundedRectangle(cornerRadius: 12)
                    .fill(Theme.surfaceMuted)
                    .frame(width: 150, height: 110)
            }
            Text(project.title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
                .frame(width: 150, alignment: .leading)
        }
    }
}

struct ExploreView: View {
    @EnvironmentObject var lang: LanguageManager
    @EnvironmentObject var api: APIClient
    @State private var createStyle: String?
    @State private var showCreate = false
    @State private var exampleStyle = "Scandinavian"

    private let columns = [GridItem(.flexible(), spacing: 12),
                           GridItem(.flexible(), spacing: 12)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(lang.t("explore.headline"))
                        .font(.display(26))
                        .foregroundStyle(Theme.ink)
                    Text(lang.t("explore.body"))
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.secondary)

                    exampleSection

                    LazyVGrid(columns: columns, spacing: 12) {
                        ForEach(Catalog.styles) { style in
                            StyleCard(style: style)
                                .onTapGesture {
                                    createStyle = style.name
                                    showCreate = true
                                }
                        }
                    }
                }
                .padding(Theme.pagePadding)
            }
            .background(Theme.background)
            .navigationTitle(lang.t("tab.explore"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    CreditBadge(credits: api.availableCredits,
                                premium: api.isPremium)
                }
                .bareToolbarItem
            }
            .safeAreaInset(edge: .bottom) { AdBannerSlot() }
            .sheet(isPresented: $showCreate) {
                CreateView(initialStyle: createStyle)
            }
        }
    }

    /// Real generated examples (same input room, live model output,
    /// bundled) — not stock photos and not fake transformations.
    private var exampleSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(text: lang.t("explore.exampleTitle"))
            if let before = UIImage(named: "ExampleBefore"),
               let after = UIImage(named: exampleStyle == "Luxury"
                                    ? "ExampleLuxury" : "ExampleScandinavian") {
                BeforeAfterSlider(before: before, after: after)
                    .aspectRatio(4 / 3, contentMode: .fit)
            }
            Picker("", selection: $exampleStyle) {
                Text(lang.catalog("Scandinavian")).tag("Scandinavian")
                Text(lang.catalog("Luxury")).tag("Luxury")
            }
            .pickerStyle(.segmented)
            Text(lang.t("explore.exampleBody"))
                .font(.system(size: 13))
                .foregroundStyle(Theme.secondary)
            Button(lang.t("explore.tryStyle")) {
                createStyle = exampleStyle
                showCreate = true
            }
            .buttonStyle(PrimaryButtonStyle())
        }
        .padding(14)
        .background(Theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius))
        .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius).stroke(Theme.line))
    }
}
