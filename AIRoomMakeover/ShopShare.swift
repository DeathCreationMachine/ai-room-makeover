import SwiftUI
import UIKit

// MARK: - Shop this look

/// One affiliate product from the backend feed. Prices and links only
/// ever come from a real store feed — the app invents neither.
struct ShopItem: Identifiable, Decodable, Equatable {
    let id: String
    let title: String
    let price: Double
    let currency: String
    let store: String
    let imageURL: String
    let linkURL: String
    let category: String?

    var priceText: String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = currency
        formatter.maximumFractionDigits = price.truncatingRemainder(dividingBy: 1) == 0 ? 0 : 2
        return formatter.string(from: NSNumber(value: price))
            ?? "\(currency) \(Int(price))"
    }
}

struct ShopResponse: Decodable {
    let available: Bool
    let country: String?
    let currency: String?
    let items: [ShopItem]
    let total: Double?
    let disclosure: String

    var totalText: String? {
        guard let total, let currency else { return nil }
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = currency
        formatter.maximumFractionDigits = total.truncatingRemainder(dividingBy: 1) == 0 ? 0 : 2
        return formatter.string(from: NSNumber(value: total))
    }
}

/// Similar real products for a finished design, routed by the user's
/// country on the server. Until a store feed exists for that country
/// the section says so plainly instead of showing fake products.
struct ShopThisLookView: View {
    @EnvironmentObject var api: APIClient
    let roomType: String
    let style: String
    @State private var shop: ShopResponse?
    @State private var loaded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(text: "Shop this look")
            if let shop, shop.available, !shop.items.isEmpty {
                Text("Similar pieces to the ones in your design.")
                    .font(.system(size: 13.5))
                    .foregroundStyle(Theme.secondary)
                ForEach(shop.items) { item in
                    if let url = URL(string: item.linkURL) {
                        Link(destination: url) { row(item) }
                            .buttonStyle(.plain)
                    }
                }
                if let totalText = shop.totalText {
                    HStack {
                        Text("Estimated total for this look")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Theme.ink)
                        Spacer()
                        Text(totalText)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Theme.accentDark)
                    }
                    .padding(.top, 2)
                }
                Text(shop.disclosure)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.muted)
            } else if loaded {
                Text("Shopping for this look is coming soon in your country. "
                     + "We are setting up local stores so prices and delivery "
                     + "match where you live.")
                    .font(.system(size: 13.5))
                    .foregroundStyle(Theme.secondary)
            } else {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("Finding similar pieces near you…")
                        .font(.system(size: 13.5))
                        .foregroundStyle(Theme.secondary)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius))
        .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius).stroke(Theme.line))
        .task {
            shop = await api.fetchShop(roomType: roomType, style: style)
            loaded = true
        }
    }

    private func row(_ item: ShopItem) -> some View {
        HStack(spacing: 12) {
            AsyncImage(url: URL(string: item.imageURL)) { phase in
                if let image = phase.image {
                    image.resizable().scaledToFill()
                } else {
                    Theme.surfaceMuted
                }
            }
            .frame(width: 56, height: 56)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Text(item.store)
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.muted)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(item.priceText)
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.accent)
            }
        }
        .padding(.vertical, 4)
    }
}

// MARK: - Watermark + share card

enum ImageExport {
    /// Free exports carry a small "AI Room Makeover" mark in the corner;
    /// Premium exports are clean.
    static func watermarked(_ image: UIImage, premium: Bool) -> UIImage {
        guard !premium else { return image }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: image.size, format: format)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: image.size))
            drawMark(in: CGRect(origin: .zero, size: image.size))
        }
    }

    /// 4:5 before/after card for sharing: before on top, after below,
    /// style + room caption and the app name on a cream footer.
    static func shareCard(before: UIImage, after: UIImage,
                          style: String, roomType: String,
                          premium: Bool) -> UIImage {
        let size = CGSize(width: 1080, height: 1350)
        let footer: CGFloat = 150
        let half = (size.height - footer) / 2
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        return renderer.image { context in
            UIColor(red: 0.973, green: 0.957, blue: 0.929, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            drawAspectFill(before, in: CGRect(x: 0, y: 0, width: size.width, height: half))
            drawAspectFill(after, in: CGRect(x: 0, y: half, width: size.width, height: half))
            drawTag("Before", at: CGPoint(x: 28, y: 28))
            drawTag("After", at: CGPoint(x: 28, y: half + 28))

            let ink = UIColor(red: 0.161, green: 0.141, blue: 0.122, alpha: 1)
            let clay = UIColor(red: 0.596, green: 0.357, blue: 0.247, alpha: 1)
            let title = "\(style) \(roomType.lowercased())"
            title.draw(at: CGPoint(x: 40, y: size.height - footer + 34),
                       withAttributes: [
                           .font: UIFont.systemFont(ofSize: 44, weight: .semibold),
                           .foregroundColor: ink,
                       ])
            let brand = premium
                ? "Designed with AI Room Makeover"
                : "AI Room Makeover"
            brand.draw(at: CGPoint(x: 40, y: size.height - footer + 92),
                       withAttributes: [
                           .font: UIFont.systemFont(ofSize: 30, weight: .medium),
                           .foregroundColor: clay,
                       ])
        }
    }

    private static func drawMark(in rect: CGRect) {
        let text = "AI Room Makeover"
        let fontSize = max(13, rect.width * 0.028)
        let attributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: fontSize, weight: .semibold),
            .foregroundColor: UIColor(red: 0.161, green: 0.141, blue: 0.122, alpha: 0.92),
        ]
        let textSize = (text as NSString).size(withAttributes: attributes)
        let padX = fontSize * 0.7
        let padY = fontSize * 0.42
        let box = CGRect(x: rect.maxX - textSize.width - padX * 2 - 14,
                         y: rect.maxY - textSize.height - padY * 2 - 14,
                         width: textSize.width + padX * 2,
                         height: textSize.height + padY * 2)
        UIColor(red: 0.973, green: 0.957, blue: 0.929, alpha: 0.88).setFill()
        UIBezierPath(roundedRect: box, cornerRadius: box.height * 0.32).fill()
        (text as NSString).draw(
            at: CGPoint(x: box.minX + padX, y: box.minY + padY),
            withAttributes: attributes)
    }

    private static func drawTag(_ text: String, at origin: CGPoint) {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 30, weight: .semibold),
            .foregroundColor: UIColor.white,
        ]
        let textSize = (text as NSString).size(withAttributes: attributes)
        let box = CGRect(x: origin.x, y: origin.y,
                         width: textSize.width + 36, height: textSize.height + 20)
        UIColor.black.withAlphaComponent(0.45).setFill()
        UIBezierPath(roundedRect: box, cornerRadius: 12).fill()
        (text as NSString).draw(
            at: CGPoint(x: box.minX + 18, y: box.minY + 10),
            withAttributes: attributes)
    }

    private static func drawAspectFill(_ image: UIImage, in rect: CGRect) {
        let scale = max(rect.width / max(image.size.width, 1),
                        rect.height / max(image.size.height, 1))
        let drawn = CGSize(width: image.size.width * scale,
                           height: image.size.height * scale)
        let origin = CGPoint(x: rect.midX - drawn.width / 2,
                             y: rect.midY - drawn.height / 2)
        UIGraphicsGetCurrentContext()?.saveGState()
        UIBezierPath(rect: rect).addClip()
        image.draw(in: CGRect(origin: origin, size: drawn))
        UIGraphicsGetCurrentContext()?.restoreGState()
    }
}
