import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// An answer the API refused, worded like the web app words it (web/src/lib/api.ts).
public struct APIError: Error, Equatable, Sendable, LocalizedError {
    public var status: Int
    public var code: String
    public var message: String

    public init(status: Int, code: String, message: String) {
        self.status = status; self.code = code; self.message = message
    }

    public var errorDescription: String? { message }
    public var isUnauthorized: Bool { status == 401 }
    /// Signed in with the right password, but the account can't use AICOM yet (or any more).
    public var isAccountBlocked: Bool { ["pending_approval", "account_suspended", "account_not_approved"].contains(code) }

    public static let network = APIError(status: 0, code: "network", message: "Can't reach AICOM. Check your connection and try again.")

    static func defaultMessage(_ status: Int) -> String {
        switch status {
        case 401: return "Your session ended. Sign in again."
        case 403: return "You don't have access to that."
        case 404: return "We couldn't find that."
        case 409: return "Something changed in the meantime. Refresh and try again."
        case 429: return "Too many requests. Give it a moment."
        case 500...: return "Something went wrong on our side. Try again in a moment."
        default: return "The request could not be completed."
        }
    }

    /// RFC 7807 problem details from ASP.NET (`title`, `detail`, `code`, `status`), or the CSRF guard's `{ title, code }`.
    static func from(status: Int, body: Data) -> APIError {
        struct Problem: Decodable { var title: String?; var detail: String?; var code: String?; var status: Int? }
        let p = try? JSONDecoder().decode(Problem.self, from: body)
        let message: String
        if let detail = p?.detail, !detail.isEmpty, p?.title != nil, p?.status != 500 {
            message = detail
        } else {
            message = p?.title ?? defaultMessage(status)
        }
        return APIError(status: status, code: p?.code ?? String(status), message: message)
    }
}

/// The AICOM JSON API under `<server>/api`. The session is the `aicom_session` cookie the server sets at sign-in;
/// the system cookie store keeps it between launches (90 days with "Remember me"). Every state-changing request carries
/// `X-AICOM-Request: 1`, the API's CSRF guard (backend/src/Aicom.Api/Infrastructure/ApiSetup.cs).
public struct API: Sendable {
    public typealias Transport = @Sendable (URLRequest) async throws -> (Data, Int)
    public static let csrfHeader = "X-AICOM-Request"

    public let base: URL
    private let transport: Transport

    public init(base: URL, transport: @escaping Transport) {
        self.base = base
        self.transport = transport
    }

    public init(base: URL, session: URLSession = .shared) {
        self.init(base: base) { request in
            let (data, response) = try await session.data(for: request)
            return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
        }
    }

    // MARK: Plumbing

    func request(_ method: String, _ path: String, query: [String: String?] = [:], body: (any Encodable & Sendable)? = nil) throws -> URLRequest {
        var components = URLComponents(url: base.appendingPathComponent("api"), resolvingAgainstBaseURL: false)!
        components.path += path.hasPrefix("/") ? path : "/" + path
        let items = query.compactMap { k, v in v.map { URLQueryItem(name: k, value: $0) } }.sorted { $0.name < $1.name }
        if !items.isEmpty { components.queryItems = items }
        var r = URLRequest(url: components.url!)
        r.httpMethod = method
        r.timeoutInterval = 30
        r.setValue("application/json", forHTTPHeaderField: "Accept")
        if method != "GET" { r.setValue("1", forHTTPHeaderField: API.csrfHeader) }
        if let body {
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
            r.httpBody = try JSONEncoder().encode(body)
        }
        return r
    }

    func call<T: Decodable>(_ method: String, _ path: String, query: [String: String?] = [:], body: (any Encodable & Sendable)? = nil, as type: T.Type = T.self) async throws -> T {
        let r = try request(method, path, query: query, body: body)
        let data: Data, status: Int
        do {
            (data, status) = try await transport(r)
        } catch is CancellationError {
            throw CancellationError()
        } catch let e as APIError {
            throw e
        } catch {
            throw APIError.network
        }
        guard (200..<300).contains(status) else { throw APIError.from(status: status, body: data) }
        if T.self == Ignored.self { return Ignored() as! T }
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw APIError(status: status, code: "decode", message: "AICOM answered in a way this app version doesn't understand. Update the app.")
        }
    }

    private struct Body: Encodable, Sendable {
        let values: [String: JSONValue]
        func encode(to encoder: Encoder) throws { try values.encode(to: encoder) }
    }

    private func body(_ values: [String: JSONValue]) -> Body { Body(values: values) }

    // MARK: Auth (AuthEndpoints.cs)

    public func login(email: String, password: String, remember: Bool = true) async throws -> Me {
        try await call("POST", "/auth/login", body: body(["email": .string(email), "password": .string(password), "remember": .bool(remember)]))
    }

    public func login(token: String, remember: Bool = true) async throws -> Me {
        try await call("POST", "/auth/login/token", body: body(["token": .string(token), "remember": .bool(remember)]))
    }

    /// Request access. One answer for every case (the form never reveals who has an account); an admin approves it.
    public func register(email: String, displayName: String, password: String) async throws -> String {
        struct Answer: Decodable { var message: String? }
        let a = try await call("POST", "/auth/register", body: body(["email": .string(email), "displayName": .string(displayName), "password": .string(password)]), as: Answer.self)
        return a.message ?? "Request received. An admin reviews every new account."
    }

    public func logout() async throws { _ = try await call("POST", "/auth/logout", as: Ignored.self) }
    public func me() async throws -> Me { try await call("GET", "/auth/me") }

    // MARK: Stores and creation by chat (StoreEndpoints.cs, StorefrontEndpoints.cs)

    public func stores() async throws -> [StoreSummary] { try await call("GET", "/stores") }
    public func createStore() async throws -> OnboardingState { try await call("POST", "/stores") }
    public func store(_ id: String) async throws -> StoreDetail { try await call("GET", "/stores/\(id)") }
    public func onboarding(_ id: String) async throws -> OnboardingState { try await call("GET", "/stores/\(id)/onboarding") }
    public func sendMessage(_ id: String, text: String) async throws -> OnboardingState {
        try await call("POST", "/stores/\(id)/messages", body: body(["text": .string(text)]))
    }
    public func revise(_ id: String) async throws -> OnboardingState { try await call("POST", "/stores/\(id)/revise") }
    public func startResearch(_ id: String) async throws -> JobSummary { try await call("POST", "/stores/\(id)/research") }
    public func retryResearch(_ id: String) async throws -> JobSummary { try await call("POST", "/stores/\(id)/research/retry") }
    public func cancelStore(_ id: String) async throws -> StoreTransition { try await call("POST", "/stores/\(id)/cancel") }
    public func chooseName(_ id: String, name: String) async throws { _ = try await call("PUT", "/stores/\(id)/name", body: body(["name": .string(name)]), as: Ignored.self) }
    public func recommendations(_ id: String, sort: String = "score") async throws -> [Recommendation] {
        try await call("GET", "/stores/\(id)/recommendations", query: ["sort": sort])
    }
    public func approveProducts(_ id: String, recommendationIds: [String]) async throws -> StoreTransition {
        try await call("POST", "/stores/\(id)/products/approve", body: body(["recommendationIds": .array(recommendationIds.map { .string($0) })]))
    }
    public func activity(_ id: String, after: Int64? = nil) async throws -> ActivityResponse {
        try await call("GET", "/stores/\(id)/activity", query: ["after": after.map(String.init)])
    }
    public func launchReadiness(_ id: String) async throws -> LaunchReadiness { try await call("GET", "/stores/\(id)/launch-readiness") }
    public func build(_ id: String) async throws -> JobSummary { try await call("POST", "/stores/\(id)/build") }
    public func retryBuild(_ id: String) async throws -> JobSummary { try await call("POST", "/stores/\(id)/build/retry") }
    public func storefront(_ id: String) async throws -> StorefrontSummary { try await call("GET", "/stores/\(id)/storefront") }
    public func editStorefront(_ id: String, text: String) async throws -> StorefrontEditResult {
        try await call("POST", "/stores/\(id)/storefront/edit", body: body(["text": .string(text)]))
    }
    public func approveStorefront(_ id: String) async throws -> StoreTransition { try await call("POST", "/stores/\(id)/storefront/approve") }
    public func reopenStorefront(_ id: String) async throws -> StoreTransition { try await call("POST", "/stores/\(id)/storefront/reopen") }

    /// The owner-only preview page of the web app. It needs the session cookie, which the app hands to its web view.
    public func previewURL(_ id: String) -> URL { base.appendingPathComponent("preview").appendingPathComponent(id) }

    // MARK: Products (CatalogEndpoints.cs)

    public func products(_ storeId: String) async throws -> [AdminProduct] { try await call("GET", "/stores/\(storeId)/catalog/products") }
    public func setSoldOut(_ storeId: String, productId: String, soldOut: Bool) async throws -> AdminProduct {
        try await call("PUT", "/stores/\(storeId)/catalog/products/\(productId)/sold-out", body: body(["soldOut": .bool(soldOut)]))
    }

    // MARK: Jobs (OperationsEndpoints.cs)

    public func jobs(status: String? = nil, limit: Int = 50) async throws -> [JobListItem] {
        try await call("GET", "/jobs", query: ["status": status, "limit": String(limit)])
    }
    public func job(_ id: String) async throws -> JobDetail { try await call("GET", "/jobs/\(id)") }
    public func cancelJob(_ id: String) async throws -> JobCommandResult { try await call("POST", "/jobs/\(id)/cancel") }
    public func retryJob(_ id: String) async throws -> JobCommandResult { try await call("POST", "/jobs/\(id)/retry") }

    // MARK: Orders (CommerceEndpoints.cs)

    public func orders(storeId: String? = nil, filter: String? = nil, cursor: String? = nil) async throws -> OrderPage {
        try await call("GET", "/orders", query: ["storeId": storeId, "filter": filter, "cursor": cursor])
    }
    public func order(_ id: String) async throws -> OrderDetail { try await call("GET", "/orders/\(id)") }
    public func approvePurchase(_ id: String) async throws -> OrderDetail { try await call("POST", "/orders/\(id)/purchase/approve") }
    /// Simulated supplier only: moves a test order to shipped.
    public func simulateShipment(_ id: String) async throws -> OrderDetail { try await call("POST", "/orders/\(id)/simulate/ship") }
    /// Simulated supplier only: moves a test order to delivered.
    public func simulateDelivery(_ id: String) async throws -> OrderDetail { try await call("POST", "/orders/\(id)/simulate/deliver") }
    public func closeOrder(_ id: String) async throws -> OrderDetail { try await call("POST", "/orders/\(id)/close") }
    public func refund(_ id: String, amountMinor: Int64, reason: String) async throws -> OrderDetail {
        try await call("POST", "/orders/\(id)/refund", body: body(["amountMinor": .int(amountMinor), "reason": .string(reason)]))
    }
    public func cancelOrder(_ id: String, reason: String) async throws -> OrderDetail {
        try await call("POST", "/orders/\(id)/cancel", body: body(["reason": .string(reason)]))
    }

    // MARK: Operator actions that wait for approval (IntelligenceEndpoints.cs)

    public func operatorMessages(_ storeId: String) async throws -> [OperatorMessage] { try await call("GET", "/stores/\(storeId)/operator/messages") }
    public func approveAction(_ storeId: String, actionId: String) async throws -> OperatorAction {
        try await call("POST", "/stores/\(storeId)/operator/actions/\(actionId)/approve")
    }
    public func rejectAction(_ storeId: String, actionId: String) async throws -> OperatorAction {
        try await call("POST", "/stores/\(storeId)/operator/actions/\(actionId)/reject")
    }

    // MARK: Notifications

    public func notifications() async throws -> [NotificationItem] { try await call("GET", "/notifications") }
    public func markRead(_ id: String) async throws { _ = try await call("POST", "/notifications/\(id)/read", as: Ignored.self) }

    // MARK: Operations and settings

    public func overview() async throws -> OpsOverview { try await call("GET", "/ops/overview") }
    public func capabilities() async throws -> [Capability] { try await call("GET", "/ops/capabilities") }
    public func setEmergencyStop(active: Bool, reason: String?) async throws -> EmergencyStopState {
        try await call("POST", "/ops/emergency-stop", body: body(["active": .bool(active), "reason": reason.map { .string($0) } ?? .null]))
    }
    public func credentials() async throws -> [CredentialStatus] { try await call("GET", "/settings/credentials") }

    // MARK: Admin: account requests (AdminEndpoints.cs, Admin role only)

    public func adminUsers(status: String? = nil) async throws -> [AdminUser] { try await call("GET", "/admin/users", query: ["status": status]) }
    public func approveUser(_ id: String) async throws { _ = try await call("POST", "/admin/users/\(id)/approve", as: Ignored.self) }
    public func rejectUser(_ id: String) async throws { _ = try await call("POST", "/admin/users/\(id)/reject", as: Ignored.self) }
}

/// A small JSON value for request bodies.
public enum JSONValue: Encodable, Sendable, Equatable {
    case string(String), int(Int64), bool(Bool), array([JSONValue]), null

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .string(let s): try c.encode(s)
        case .int(let i): try c.encode(i)
        case .bool(let b): try c.encode(b)
        case .array(let a): try c.encode(a)
        case .null: try c.encodeNil()
        }
    }
}
