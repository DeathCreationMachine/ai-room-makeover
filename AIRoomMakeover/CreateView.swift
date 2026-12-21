import PhotosUI
import SwiftUI
import UIKit

/// The core flow: photo -> room + style + preferences -> generate ->
/// before/after result with save, share and another design.
struct CreateView: View {
    @EnvironmentObject var api: APIClient
    @EnvironmentObject var store: DesignStore
    @EnvironmentObject var ads: AdsManager
    @EnvironmentObject var monetization: MonetizationManager
    @Environment(\.dismiss) private var dismiss

    var initialStyle: String?

    @State private var photo: UIImage?
    @State private var pickerItem: PhotosPickerItem?
    @State private var showCamera = false
    @State private var preferences = DesignPreferences()
    @State private var result: UIImage?
    @State private var errorMessage: String?
    @State private var showPaywall = false
    @State private var savedProject: DesignProject?
    @State private var shareItem: ShareItem?

    struct ShareItem: Identifiable {
        let id = UUID()
        let image: UIImage
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if let result, let photo {
                        resultSection(photo: photo, result: result)
                    } else if let photo {
                        preferencesSection(photo: photo)
                    } else {
                        photoSection
                    }
                    if let errorMessage {
                        Text(errorMessage)
                            .font(.system(size: 14))
                            .foregroundStyle(Theme.danger)
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Theme.surface)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                }
                .padding(Theme.pagePadding)
            }
            .background(Theme.background)
            .navigationTitle(result == nil ? "Design a room" : "Your design")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    CreditBadge(credits: api.availableCredits, premium: api.isPremium || monetization.isPremium)
                }
            }
            .sheet(isPresented: $showCamera) {
                CameraPicker { image in photo = image }
                    .ignoresSafeArea()
            }
            .sheet(isPresented: $showPaywall) {
                NavigationStack { PremiumView() }
            }
            .sheet(item: $shareItem) { item in
                ShareSheet(image: item.image)
            }
            .onAppear {
                if let initialStyle { preferences.style = initialStyle }
                Task { await api.refreshCredits() }
            }
        }
    }

    // MARK: Photo

    private var photoSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Start with a photo of your room")
                .font(.display(26))
                .foregroundStyle(Theme.ink)
            Text("A straight-on photo with the whole room in frame works best. "
                 + "Your first design is free.")
                .font(.system(size: 14.5))
                .foregroundStyle(Theme.secondary)

            PhotosPicker(selection: $pickerItem, matching: .images) {
                Label("Choose a photo", systemImage: "photo.on.rectangle")
            }
            .buttonStyle(PrimaryButtonStyle())
            .onChange(of: pickerItem) { _, item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self),
                       let image = UIImage(data: data) {
                        photo = image
                        errorMessage = nil
                    } else {
                        errorMessage = "That photo could not be loaded. Try another photo."
                    }
                }
            }

            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                Button {
                    showCamera = true
                } label: {
                    Label("Take a photo", systemImage: "camera")
                }
                .buttonStyle(SecondaryButtonStyle())
            }
        }
    }

    // MARK: Preferences

    private func preferencesSection(photo: UIImage) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            Image(uiImage: photo)
                .resizable()
                .scaledToFill()
                .frame(maxWidth: .infinity)
                .frame(height: 220)
                .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius))
                .overlay(alignment: .topTrailing) {
                    Button {
                        self.photo = nil
                        pickerItem = nil
                    } label: {
                        Label("Change", systemImage: "arrow.triangle.2.circlepath")
                            .font(.system(size: 12.5, weight: .semibold))
                            .padding(.horizontal, 10)
                            .frame(height: 30)
                            .background(Theme.surface.opacity(0.92))
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                    .padding(10)
                }

            VStack(alignment: .leading, spacing: 8) {
                Text("What do you need?")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                Picker("Mode", selection: $preferences.mode) {
                    Text("Redesign").tag("redesign")
                    Text("Virtual staging").tag("staging")
                }
                .pickerStyle(.segmented)
                Text(preferences.mode == "staging"
                     ? "For empty rooms: we furnish the space so it looks lived-in — handy for rental and sale listings."
                     : "Restyle a furnished space in a new look.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.secondary)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Room type")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())],
                          spacing: 8) {
                    ForEach(Catalog.roomTypes) { room in
                        Button {
                            preferences.roomType = room.name
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: room.symbol)
                                    .frame(width: 20)
                                Text(room.name)
                                    .font(.system(size: 13.5,
                                                  weight: preferences.roomType == room.name
                                                    ? .semibold : .regular))
                                    .lineLimit(1)
                                Spacer()
                            }
                            .foregroundStyle(preferences.roomType == room.name
                                             ? Color.white : Theme.ink)
                            .padding(.horizontal, 12)
                            .frame(height: 42)
                            .background(preferences.roomType == room.name
                                        ? Theme.accent : Theme.surface)
                            .overlay(RoundedRectangle(cornerRadius: 10)
                                .stroke(Theme.line, lineWidth: 1))
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Style")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(Catalog.styles) { style in
                            StyleCard(style: style,
                                      selected: preferences.style == style.name)
                                .frame(width: 170)
                                .onTapGesture { preferences.style = style.name }
                        }
                    }
                    .padding(.vertical, 2)
                }
            }

            OptionPicker(title: "Color palette", options: Catalog.palettes,
                         selection: $preferences.palette)
            OptionPicker(title: "Lighting", options: Catalog.lighting,
                         selection: $preferences.lighting)
            OptionPicker(title: "Furniture", options: Catalog.furniture,
                         selection: $preferences.furniture)
            OptionPicker(title: "Decoration level", options: Catalog.decorLevels,
                         selection: $preferences.decorLevel)
            OptionPicker(title: "Mood", options: Catalog.moods,
                         selection: $preferences.mood)
            OptionPicker(title: "Change level", options: Catalog.intensities,
                         selection: $preferences.intensity)

            VStack(alignment: .leading, spacing: 8) {
                Text("Anything specific")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                TextField("Cream furniture, warm lighting, wooden details",
                          text: $preferences.userText, axis: .vertical)
                    .lineLimit(2...4)
                    .padding(12)
                    .background(Theme.surface)
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.line))
                    .clipShape(RoundedRectangle(cornerRadius: 10))
            }

            if api.isGenerating {
                VStack(spacing: 10) {
                    ProgressView()
                    Text("Designing your \(preferences.roomType.lowercased())")
                        .font(.system(size: 14.5, weight: .medium))
                        .foregroundStyle(Theme.secondary)
                    Text("This usually takes under half a minute.")
                        .font(.system(size: 12.5))
                        .foregroundStyle(Theme.muted)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
            } else {
                Button {
                    generate()
                } label: {
                    Text(api.availableCredits > 0
                         ? "Generate design · 1 credit"
                         : "Generate design")
                }
                .buttonStyle(PrimaryButtonStyle())
            }

            if api.availableCredits == 0 && !api.isGenerating {
                outOfCredits
            }
        }
    }

    private var outOfCredits: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("You are out of credits")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.ink)
            Text("Premium includes 50 credits a month and no ads. "
                 + "Credit packs never expire.")
                .font(.system(size: 13.5))
                .foregroundStyle(Theme.secondary)
            Button("See Premium and credits") { showPaywall = true }
                .buttonStyle(SecondaryButtonStyle())
            if ads.adsEnabled {
                Button {
                    ads.showRewarded {
                        Task { await api.claimRewardedCredit() }
                    }
                } label: {
                    Label("Watch an ad for 1 credit", systemImage: "play.rectangle")
                }
                .buttonStyle(SecondaryButtonStyle())
                .disabled(!ads.rewardedReady)
                .opacity(ads.rewardedReady ? 1 : 0.45)
            }
        }
        .padding(16)
        .background(Theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius))
        .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius).stroke(Theme.line))
    }

    private func generate() {
        guard let photo, !api.isGenerating else { return }
        errorMessage = nil
        Task {
            do {
                let image = try await api.generate(
                    image: photo, preferences: preferences)
                result = image
                savedProject = store.save(
                    original: photo, result: image,
                    roomType: preferences.roomType, style: preferences.style)
            } catch APIError.insufficientCredits {
                errorMessage = APIError.insufficientCredits.errorDescription
            } catch let error as APIError {
                errorMessage = error.errorDescription
            } catch {
                errorMessage = APIError.network.errorDescription
            }
        }
    }

    // MARK: Result

    private func resultSection(photo: UIImage, result: UIImage) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            BeforeAfterSlider(before: photo, after: result)
                .aspectRatio(photo.size.width / max(photo.size.height, 1),
                             contentMode: .fit)
                .frame(maxHeight: 460)

            Text("\(preferences.style) \(preferences.roomType.lowercased())"
                 + (savedProject == nil ? "" : " · saved to My Designs"))
                .font(.system(size: 13.5))
                .foregroundStyle(Theme.secondary)

            HStack(spacing: 12) {
                Button {
                    saveToPhotos(ImageExport.watermarked(
                        result, premium: api.isPremium || monetization.isPremium))
                } label: {
                    Label("Save image", systemImage: "square.and.arrow.down")
                }
                .buttonStyle(PrimaryButtonStyle())

                Button {
                    shareItem = ShareItem(image: ImageExport.watermarked(
                        result, premium: api.isPremium || monetization.isPremium))
                } label: {
                    Label("Share", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(SecondaryButtonStyle())
            }

            Button {
                shareItem = ShareItem(image: ImageExport.shareCard(
                    before: photo, after: result,
                    style: preferences.style, roomType: preferences.roomType,
                    premium: api.isPremium || monetization.isPremium))
            } label: {
                Label("Share before / after card", systemImage: "rectangle.on.rectangle")
            }
            .buttonStyle(SecondaryButtonStyle())

            if !api.isPremium && !monetization.isPremium {
                Text("Free exports carry a small AI Room Makeover mark. "
                     + "Premium removes it.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.muted)
            }

            ShopThisLookView(roomType: preferences.roomType,
                             style: preferences.style)

            Button("Generate another design") {
                self.result = nil
                savedProject = nil
            }
            .buttonStyle(SecondaryButtonStyle())

            Button("Design a different room") {
                self.result = nil
                self.photo = nil
                pickerItem = nil
                savedProject = nil
            }
            .font(.system(size: 14.5, weight: .medium))
            .foregroundStyle(Theme.accentDark)
            .frame(maxWidth: .infinity)
        }
    }

    private func saveToPhotos(_ image: UIImage) {
        UIImageWriteToSavedPhotosAlbum(image, nil, nil, nil)
        errorMessage = nil
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let image: UIImage

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [image], applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController,
                                context: Context) {}
}
