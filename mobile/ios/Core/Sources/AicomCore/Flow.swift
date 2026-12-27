import Foundation

/// What a store screen shows for each lifecycle state. Same split as the web workspace
/// (web/src/app/app/stores/[id]/store-workspace.tsx, `CenterStage`).
public enum StoreStage: Equatable, Sendable {
    /// Draft / Onboarding: the conversation that shapes the brief.
    case chat
    /// Researching or building: job progress, polled.
    case working(building: Bool)
    /// Research or build failed and can be retried.
    case failed(building: Bool)
    /// Research done: the owner picks products to approve.
    case reviewProducts
    /// Products approved: the owner starts the build.
    case readyToBuild
    /// A storefront exists: preview, change by chat, approve.
    case storefront(awaitingApproval: Bool)
    case cancelled
    case other

    static let building: Set<StoreStatus> = [.importing, .generatingContent, .buildingStorefront]
    static let designing: Set<StoreStatus> = [.previewReady, .awaitingApproval, .financialSetup, .domainSetup, .verifying, .readyToLaunch, .live, .paused]

    public init(status: StoreStatus, resume: StoreStatus?) {
        switch status {
        case .draft, .onboarding: self = .chat
        case .researching: self = .working(building: false)
        case let s where StoreStage.building.contains(s): self = .working(building: true)
        case .productsRecommended: self = .reviewProducts
        case .productsApproved: self = .readyToBuild
        case .previewReady, .awaitingApproval: self = .storefront(awaitingApproval: true)
        case let s where StoreStage.designing.contains(s): self = .storefront(awaitingApproval: false)
        case .cancelled: self = .cancelled
        case .failed, .recoveryRequired:
            if resume == .researching { self = .failed(building: false) }
            else if let r = resume, StoreStage.building.contains(r) { self = .failed(building: true) }
            else if let r = resume, StoreStage.designing.contains(r) { self = .storefront(awaitingApproval: false) }
            else { self = .other }
        default: self = .other
        }
    }

    /// The screen polls while AICOM is working (the web app polls every 2 to 3 seconds).
    public var polls: Bool { if case .working = self { return true } else { return false } }
}

public extension StoreStatus {
    /// Background work is moving this store forward (StoreLifecycle.WorkingStates).
    var isWorking: Bool { [.researching, .importing, .generatingContent, .buildingStorefront, .verifying].contains(self) }
    /// A storefront exists, so the preview page has something to show.
    var hasStorefront: Bool { StoreStage.designing.contains(self) }
    /// Products have been imported, so the catalog has rows.
    var hasCatalog: Bool { StoreStage.designing.contains(self) || [.generatingContent, .buildingStorefront].contains(self) }
    /// The owner's decision is what the store waits for.
    var waitsForOwner: Bool { [.productsRecommended, .productsApproved, .previewReady, .awaitingApproval].contains(self) }
}

/// The server address the owner types at sign-in, normalised to an https origin.
public enum ServerAddress {
    public static func normalize(_ text: String) -> URL? {
        var t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, !t.contains(" ") else { return nil }
        if t.lowercased().hasPrefix("http://") { return nil } // the session cookie is Secure: plain http never signs in
        if !t.lowercased().hasPrefix("https://") { t = "https://" + t }
        guard var c = URLComponents(string: t), let host = c.host, host.contains("."), !host.hasPrefix("."), !host.hasSuffix(".") else { return nil }
        c.path = ""
        c.query = nil
        c.fragment = nil
        c.user = nil
        c.password = nil
        return c.url
    }
}

/// Client-side checks on the request-access form, matching RegisterRequestValidator and PasswordPolicy's length bounds.
/// The server still decides; these only save a round trip.
public enum AccessRequestForm {
    /// PasswordPolicy.MinLength on the server.
    public static let minPasswordLength = 15

    public static func problem(email: String, name: String, password: String) -> String? {
        let e = email.trimmingCharacters(in: .whitespaces)
        if e.isEmpty { return "Enter your email address." }
        let parts = e.split(separator: "@")
        if parts.count != 2 || !parts[1].contains(".") || e.count > 254 { return "Enter a valid email address." }
        if name.trimmingCharacters(in: .whitespaces).isEmpty { return "Enter your name." }
        if name.count > 120 { return "Use at most 120 characters for your name." }
        if password.isEmpty { return "Choose a password." }
        if password.count < minPasswordLength { return "Use at least \(minPasswordLength) characters. A short sentence works well." }
        if password.count > 128 { return "Use at most 128 characters." }
        return nil
    }
}
