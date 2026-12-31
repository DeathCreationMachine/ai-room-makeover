import Foundation
import UIKit

enum APIError: LocalizedError {
    case server(String)
    case network
    case insufficientCredits

    var errorDescription: String? {
        switch self {
        case .insufficientCredits:
            return L.t("error.outOfCredits")
        case .network:
            return L.t("error.network")
        case .server(let code):
            switch code {
            case "ai_capacity":
                return L.t("error.capacity")
            case "ai_failure":
                return L.t("error.aiFailure")
            case "prompt_blocked":
                return L.t("error.promptBlocked")
            case "rate_limited":
                return L.t("error.rateLimited")
            case "rewarded_cap_reached":
                return L.t("error.rewardedCap")
            case "already_completed":
                return L.t("error.alreadyCompleted")
            case "generation_in_progress":
                return L.t("error.inProgress")
            default:
                return L.t("error.generic")
            }
        }
    }
}

private struct ErrorBody: Decodable {
    let error: String?
    let balance: Int?
    let available: Int?
    let premium: Bool?
    let premiumUntil: String?
}

private struct GenerateResponse: Decodable {
    let ok: Bool
    let generationId: String
    let image_base64: String
    let balance: Int
    let available: Int
    let premium: Bool
    let premiumUntil: String?
}

private struct GrantResponse: Decodable {
    let ok: Bool
    let granted: Int
    let balance: Int
    let available: Int
    let premium: Bool
    let premiumUntil: String?
}

struct DesignPreferences {
    /// "redesign" restyles a furnished space; "staging" furnishes an
    /// empty one (virtual staging for listings).
    var mode = "redesign"
    var roomType = "Living room"
    var style = "Scandinavian"
    var palette = Catalog.palettes[0]
    var lighting = Catalog.lighting[0]
    var furniture = Catalog.furniture[0]
    var decorLevel = Catalog.decorLevels[1]
    var mood = Catalog.moods[1]
    var intensity = Catalog.intensities[1]
    var userText = ""
}

/// Credits + generation against ai-room-makeover-api. The session token comes
/// from AuthManager; guests are identified by the device id, which
/// also carries their one free generation.
@MainActor
final class APIClient: ObservableObject {
    @Published private(set) var credits: CreditState?
    @Published private(set) var isGenerating = false
    @Published var message: String?

    var tokenProvider: () -> String? = { nil }
    private let session: URLSession

    init() {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 120
        session = URLSession(configuration: config)
    }

    var availableCredits: Int { credits?.available ?? 0 }
    var isPremium: Bool { credits?.premium ?? false }

    func refreshCredits() async {
        do {
            let state: CreditState = try await request(
                "/credits", method: "GET", body: nil)
            credits = state
        } catch {
            // Keep the last known balance offline.
        }
    }

    /// Generate a redesign. The photo is resized below 512px (the AI
    /// model's input limit) before upload; output targets 1024px.
    func generate(image: UIImage, preferences: DesignPreferences) async throws -> UIImage {
        guard let upload = image.resizedForAIUpload(),
              let jpeg = upload.jpegData(compressionQuality: 0.85)
        else { throw APIError.server("bad_image") }

        let outputSize = image.outputSizeForAI()
        let body: [String: Any] = [
            "device": DeviceIdentity.id,
            "idempotencyKey": UUID().uuidString,
            "image_base64": jpeg.base64EncodedString(),
            "roomType": preferences.roomType,
            "style": preferences.style,
            "palette": preferences.palette,
            "lighting": preferences.lighting,
            "furniture": preferences.furniture,
            "decorLevel": preferences.decorLevel,
            "mood": preferences.mood,
            "intensity": preferences.intensity,
            "userText": preferences.userText,
            "mode": preferences.mode,
            "width": Int(outputSize.width),
            "height": Int(outputSize.height),
        ]
        isGenerating = true
        defer { isGenerating = false }
        let response: GenerateResponse = try await request(
            "/generate", method: "POST", body: body)
        credits = CreditState(balance: response.balance,
                              available: response.available,
                              premium: response.premium,
                              premiumUntil: response.premiumUntil)
        guard let data = Data(base64Encoded: response.image_base64),
              let result = UIImage(data: data)
        else { throw APIError.server("ai_failure") }
        return result
    }

    /// Report a StoreKit-verified transaction so the backend grants
    /// its credits. Idempotent server-side by transaction id.
    func claimPurchase(productID: String, transactionID: UInt64) async {
        let body: [String: Any] = [
            "device": DeviceIdentity.id,
            "productId": productID,
            "transactionId": String(transactionID),
        ]
        do {
            let response: GrantResponse = try await request(
                "/credits/purchase", method: "POST", body: body)
            credits = CreditState(balance: response.balance,
                                  available: response.available,
                                  premium: response.premium,
                                  premiumUntil: response.premiumUntil)
        } catch {
            await refreshCredits()
        }
    }

    func claimRewardedCredit() async {
        do {
            let response: GrantResponse = try await request(
                "/credits/rewarded", method: "POST",
                body: ["device": DeviceIdentity.id])
            credits = CreditState(balance: response.balance,
                                  available: response.available,
                                  premium: response.premium,
                                  premiumUntil: response.premiumUntil)
            message = L.t("api.creditAdded")
        } catch let error as APIError {
            message = error.errorDescription
        } catch {
            message = APIError.network.errorDescription
        }
    }

    /// Similar real products for a design, routed by country on the
    /// server. Returns nil offline; an unavailable response means no
    /// store feed exists for the user's country yet.
    func fetchShop(roomType: String, style: String) async -> ShopResponse? {
        var components = URLComponents(string: AppConfig.apiBaseURL + "/shop")
        var query = [
            URLQueryItem(name: "roomType", value: roomType),
            URLQueryItem(name: "style", value: style),
        ]
        if let region = Locale.current.region?.identifier {
            query.append(URLQueryItem(name: "country", value: region))
        }
        components?.queryItems = query
        guard let url = components?.url else { return nil }
        do {
            let (data, response) = try await session.data(from: url)
            guard let http = response as? HTTPURLResponse,
                  (200...299).contains(http.statusCode) else { return nil }
            return try JSONDecoder().decode(ShopResponse.self, from: data)
        } catch {
            return nil
        }
    }

    /// Report a generated design for developer review (Guideline 1.2).
    /// No photo is sent with a report. Returns true when the server
    /// stored the report.
    func reportDesign(reason: String, details: String,
                      roomType: String, style: String) async -> Bool {
        struct ReportResponse: Decodable { let ok: Bool; let reportId: String? }
        let body: [String: Any] = [
            "device": DeviceIdentity.id,
            "reason": reason,
            "details": details,
            "roomType": roomType,
            "style": style,
        ]
        do {
            let response: ReportResponse = try await request(
                "/report", method: "POST", body: body)
            return response.ok
        } catch {
            return false
        }
    }

    // MARK: Plumbing

    private func request<T: Decodable>(
        _ path: String, method: String, body: [String: Any]?
    ) async throws -> T {
        guard let url = URL(string: AppConfig.apiBaseURL + path) else {
            throw APIError.network
        }
        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = method
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.setValue(DeviceIdentity.id, forHTTPHeaderField: "X-Device-Id")
        if let token = tokenProvider() {
            urlRequest.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        if let body {
            urlRequest.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: urlRequest)
        } catch {
            throw APIError.network
        }
        guard let http = response as? HTTPURLResponse else { throw APIError.network }
        guard (200...299).contains(http.statusCode) else {
            let errorBody = try? JSONDecoder().decode(ErrorBody.self, from: data)
            if let balance = errorBody?.balance, let available = errorBody?.available {
                credits = CreditState(balance: balance, available: available,
                                      premium: errorBody?.premium ?? false,
                                      premiumUntil: errorBody?.premiumUntil)
            }
            if http.statusCode == 402 { throw APIError.insufficientCredits }
            throw APIError.server(errorBody?.error ?? "http_\(http.statusCode)")
        }
        return try JSONDecoder().decode(T.self, from: data)
    }
}

extension UIImage {
    /// AI input must be smaller than 512x512.
    func resizedForAIUpload() -> UIImage? {
        let maxSide: CGFloat = 511
        let longest = max(size.width, size.height)
        guard longest > maxSide else { return self }
        let scale = maxSide / longest
        let newSize = CGSize(width: floor(size.width * scale),
                             height: floor(size.height * scale))
        let renderer = UIGraphicsImageRenderer(size: newSize)
        return renderer.image { _ in
            draw(in: CGRect(origin: .zero, size: newSize))
        }
    }

    /// Output keeps the photo's aspect, longest side 1024.
    func outputSizeForAI() -> CGSize {
        let longest = max(size.width, size.height)
        guard longest > 0 else { return CGSize(width: 1024, height: 768) }
        let scale = 1024 / longest
        return CGSize(width: max(256, (size.width * scale).rounded()),
                      height: max(256, (size.height * scale).rounded()))
    }
}
