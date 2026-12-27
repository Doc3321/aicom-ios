import Foundation
import Observation

/// Waits between polls. Tests pass one that returns at once.
public typealias Sleeper = @Sendable (Duration) async throws -> Void
public let realSleeper: Sleeper = { try await Task.sleep(for: $0) }

func message(_ error: Error) -> String {
    (error as? APIError)?.message ?? "Something went wrong. Try again."
}

// MARK: - Session

/// Sign-in state. The session itself is the server's cookie; this only knows who is signed in and where.
@MainActor @Observable
public final class SessionModel {
    public enum State: Equatable { case loading, signedOut, signedIn(Me) }

    public private(set) var state: State = .loading
    public private(set) var server: URL?
    public var error: String?
    public var notice: String?
    public private(set) var busy = false

    private let makeAPI: @Sendable (URL) -> API
    private let saveServer: @Sendable (URL?) -> Void
    private let clearSession: @Sendable (URL) -> Void

    public init(server: URL?, makeAPI: @escaping @Sendable (URL) -> API,
                saveServer: @escaping @Sendable (URL?) -> Void = { _ in }, clearSession: @escaping @Sendable (URL) -> Void = { _ in }) {
        self.server = server
        self.makeAPI = makeAPI
        self.saveServer = saveServer
        self.clearSession = clearSession
    }

    public var api: API? { server.map(makeAPI) }
    public var me: Me? { if case .signedIn(let m) = state { return m } else { return nil } }

    /// On launch: a remembered cookie still works if `/auth/me` answers.
    public func restore() async {
        guard let api else { state = .signedOut; return }
        do {
            state = .signedIn(try await api.me())
        } catch {
            state = .signedOut
        }
    }

    public func setServer(_ text: String) -> Bool {
        guard let url = ServerAddress.normalize(text) else {
            error = "Enter the AICOM address, for example aicom.example.com."
            return false
        }
        if url != server {
            server = url
            saveServer(url)
        }
        return true
    }

    public func signIn(server text: String, email: String, password: String) async {
        error = nil; notice = nil
        guard setServer(text), let api else { return }
        guard !email.trimmingCharacters(in: .whitespaces).isEmpty, !password.isEmpty else {
            error = "Enter your email and password."
            return
        }
        busy = true
        defer { busy = false }
        do {
            state = .signedIn(try await api.login(email: email.trimmingCharacters(in: .whitespaces), password: password))
        } catch {
            self.error = message(error)
        }
    }

    public func signIn(server text: String, token: String) async {
        error = nil; notice = nil
        guard setServer(text), let api else { return }
        let t = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { error = "Paste your login token."; return }
        busy = true
        defer { busy = false }
        do {
            state = .signedIn(try await api.login(token: t))
        } catch {
            self.error = message(error)
        }
    }

    /// Request access: the account waits until an admin approves it.
    public func requestAccess(server text: String, email: String, name: String, password: String) async -> Bool {
        error = nil; notice = nil
        if let problem = AccessRequestForm.problem(email: email, name: name, password: password) {
            error = problem
            return false
        }
        guard setServer(text), let api else { return false }
        busy = true
        defer { busy = false }
        do {
            notice = try await api.register(email: email.trimmingCharacters(in: .whitespaces), displayName: name.trimmingCharacters(in: .whitespaces), password: password)
            return true
        } catch {
            self.error = message(error)
            return false
        }
    }

    public func signOut() async {
        if let api, let server {
            try? await api.logout()
            clearSession(server)
        }
        state = .signedOut
    }

    /// Any screen that gets a 401 calls this: the cookie expired or an admin ended the session.
    public func sessionEnded() {
        if let server { clearSession(server) }
        notice = "Your session ended. Sign in again."
        state = .signedOut
    }
}

// MARK: - Stores

@MainActor @Observable
public final class StoresModel {
    public private(set) var stores: [StoreSummary] = []
    public private(set) var loaded = false
    public var error: String?
    public private(set) var creating = false
    let api: API

    public init(api: API) { self.api = api }

    public func load() async {
        do {
            stores = try await api.stores()
            error = nil
        } catch {
            self.error = message(error)
        }
        loaded = true
    }

    /// Starting a store is an explicit tap, never an effect of opening a screen, so nothing creates duplicates.
    public func create() async -> String? {
        creating = true
        defer { creating = false }
        do {
            let state = try await api.createStore()
            await load()
            return state.storeId
        } catch {
            self.error = message(error)
            return nil
        }
    }
}

@MainActor @Observable
public final class StoreModel {
    public let id: String
    public private(set) var store: StoreDetail?
    public private(set) var onboarding: OnboardingState?
    public private(set) var activity: ActivityResponse?
    public private(set) var recommendations: [Recommendation] = []
    public private(set) var readiness: LaunchReadiness?
    public var selected: Set<String> = []
    public var error: String?
    public private(set) var busy = false
    /// The message on its way, shown until the answer arrives.
    public private(set) var pendingMessage: String?
    public private(set) var lastEditReply: String?

    let api: API
    let sleeper: Sleeper

    public init(id: String, api: API, sleeper: @escaping Sleeper = realSleeper) {
        self.id = id
        self.api = api
        self.sleeper = sleeper
    }

    public var stage: StoreStage { store.map { StoreStage(status: $0.status, resume: $0.resumeStatus) } ?? .other }

    public func load() async {
        do {
            let s = try await api.store(id)
            store = s
            error = nil
            let stage = StoreStage(status: s.status, resume: s.resumeStatus)
            switch stage {
            case .chat:
                onboarding = try await api.onboarding(id)
            case .working, .failed:
                activity = try await api.activity(id)
            case .reviewProducts, .readyToBuild:
                recommendations = try await api.recommendations(id)
                if stage == .reviewProducts && selected.isEmpty {
                    let preselected = recommendations.filter(\.selected).map(\.id)
                    selected = Set(preselected.isEmpty ? recommendations.map(\.id) : preselected)
                }
            case .storefront:
                readiness = try await api.launchReadiness(id)
            default: break
            }
        } catch {
            self.error = message(error)
        }
    }

    /// Polls while research or the build runs, then reloads once so the next stage appears. Returns when work stops
    /// or the calling task is cancelled (the screen went away).
    public func pollWhileWorking(every interval: Duration = .seconds(3), maxPolls: Int = 2_000) async {
        var polls = 0
        while stage.polls, polls < maxPolls, !Task.isCancelled {
            do { try await sleeper(interval) } catch { return }
            polls += 1
            do {
                let a = try await api.activity(id)
                activity = a
                if let job = a.job, !Labels.isActiveJob(job.status) { await load() }
                else if polls % 5 == 0 { await load() }
            } catch {
                self.error = message(error)
            }
        }
    }

    private func run(_ work: () async throws -> Void) async {
        busy = true
        error = nil
        defer { busy = false }
        do { try await work() } catch { self.error = message(error) }
    }

    // Creation by chat

    public func send(_ text: String) async -> Bool {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, pendingMessage == nil else { return false }
        pendingMessage = t
        defer { pendingMessage = nil }
        do {
            onboarding = try await api.sendMessage(id, text: t)
            error = nil
            if let s = try? await api.store(id) { store = s }
            return true
        } catch {
            self.error = message(error)
            return false
        }
    }

    public func startResearch() async { await run { _ = try await api.startResearch(id); await load() } }
    public func revise() async { await run { onboarding = try await api.revise(id); await load() } }
    public func retry() async {
        await run {
            if case .failed(let building) = stage { _ = building ? try await api.retryBuild(id) : try await api.retryResearch(id) }
            await load()
        }
    }
    public func cancelStore() async { await run { _ = try await api.cancelStore(id); await load() } }
    public func chooseName(_ name: String) async { await run { try await api.chooseName(id, name: name); await load() } }

    // Approvals

    public func toggle(_ recommendationId: String) {
        if selected.contains(recommendationId) { selected.remove(recommendationId) } else { selected.insert(recommendationId) }
    }

    public func approveProducts() async {
        guard !selected.isEmpty else { error = "Pick at least one product."; return }
        let ids = recommendations.map(\.id).filter(selected.contains)
        await run { _ = try await api.approveProducts(id, recommendationIds: ids); await load() }
    }

    public func build() async { await run { _ = try await api.build(id); await load() } }
    public func approveStorefront() async { await run { _ = try await api.approveStorefront(id); await load() } }
    public func reopenStorefront() async { await run { _ = try await api.reopenStorefront(id); await load() } }

    public func editStorefront(_ text: String) async -> Bool {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return false }
        var ok = false
        await run {
            let result = try await api.editStorefront(id, text: t)
            lastEditReply = result.reply
            ok = true
        }
        return ok
    }

    /// Research ran on simulated data (no AI key or no supplier connected); the screens say so, as the web app does.
    public var researchSimulated: Bool {
        store?.researchResult?.simulated == true || recommendations.contains(where: \.isSimulated)
    }
}

// MARK: - Products

@MainActor @Observable
public final class ProductsModel {
    public private(set) var products: [AdminProduct] = []
    public private(set) var loaded = false
    public var error: String?
    let api: API
    let storeId: String

    public init(storeId: String, api: API) { self.storeId = storeId; self.api = api }

    public func load() async {
        do { products = try await api.products(storeId); error = nil } catch { self.error = message(error) }
        loaded = true
    }

    public func setSoldOut(_ product: AdminProduct, _ soldOut: Bool) async {
        do {
            let updated = try await api.setSoldOut(storeId, productId: product.id, soldOut: soldOut)
            if let i = products.firstIndex(where: { $0.id == product.id }) { products[i] = updated }
        } catch {
            self.error = message(error)
        }
    }

    public var anySimulated: Bool { products.contains(where: \.supplierSimulated) }
}

// MARK: - Orders

@MainActor @Observable
public final class OrdersModel {
    public enum Filter: String, CaseIterable, Sendable {
        case all, attention, unfulfilled, unpaid
        public var label: String {
            switch self {
            case .all: return "All"
            case .attention: return "Needs you"
            case .unfulfilled: return "To fulfil"
            case .unpaid: return "Unpaid"
            }
        }
    }

    public var filter: Filter = .all
    public private(set) var orders: [OrderListItem] = []
    public private(set) var nextCursor: String?
    public private(set) var loaded = false
    public var error: String?
    let api: API
    let storeId: String?

    public init(api: API, storeId: String? = nil) { self.api = api; self.storeId = storeId }

    public func load() async {
        do {
            let page = try await api.orders(storeId: storeId, filter: filter == .all ? nil : filter.rawValue)
            orders = page.items
            nextCursor = page.nextCursor
            error = nil
        } catch {
            self.error = message(error)
        }
        loaded = true
    }

    public func loadMore() async {
        guard let cursor = nextCursor else { return }
        do {
            let page = try await api.orders(storeId: storeId, filter: filter == .all ? nil : filter.rawValue, cursor: cursor)
            let known = Set(orders.map(\.id))
            orders += page.items.filter { !known.contains($0.id) }
            nextCursor = page.nextCursor
        } catch {
            self.error = message(error)
        }
    }
}

@MainActor @Observable
public final class OrderModel {
    public let id: String
    public private(set) var detail: OrderDetail?
    public var error: String?
    public private(set) var busy = false
    let api: API

    public init(id: String, api: API) { self.id = id; self.api = api }

    public func load() async {
        do { detail = try await api.order(id); error = nil } catch { self.error = message(error) }
    }

    private func act(_ work: () async throws -> OrderDetail) async {
        busy = true
        error = nil
        defer { busy = false }
        do {
            detail = try await work()
        } catch {
            self.error = message(error)
            // 409: the order moved on meanwhile (the worker submitting a purchase). Show what it is now, keep the message.
            if (error as? APIError)?.status == 409, let fresh = try? await api.order(id) { detail = fresh }
        }
    }

    public func approvePurchase() async { await act { try await api.approvePurchase(id) } }
    public func simulateShipment() async { await act { try await api.simulateShipment(id) } }
    public func simulateDelivery() async { await act { try await api.simulateDelivery(id) } }
    public func close() async { await act { try await api.closeOrder(id) } }
    public func cancel(reason: String) async { await act { try await api.cancelOrder(id, reason: reason) } }

    public func refund(amountText: String, reason: String) async -> Bool {
        guard let amount = Money.minor(from: amountText), amount > 0 else { error = "Enter an amount, for example 12.50."; return false }
        if let max = detail?.actions.refundableMinor, amount > max {
            error = "You can refund at most \(Money.format(max, detail?.order.currency ?? "USD"))."
            return false
        }
        await act { try await api.refund(id, amountMinor: amount, reason: reason) }
        return error == nil
    }
}

// MARK: - Approvals

@MainActor @Observable
public final class ApprovalsModel {
    public private(set) var items: [ApprovalItem] = []
    public private(set) var problems: [String] = []
    public private(set) var loaded = false
    public var error: String?
    public private(set) var working: Set<String> = []
    let api: API
    let isAdmin: Bool

    public init(api: API, isAdmin: Bool) { self.api = api; self.isAdmin = isAdmin }

    public func load() async {
        let r = await ApprovalsLoader.load(api: api, isAdmin: isAdmin)
        items = r.items
        problems = r.problems
        loaded = true
    }

    private func decide(_ item: ApprovalItem, _ work: () async throws -> Void) async {
        working.insert(item.id)
        defer { working.remove(item.id) }
        do {
            try await work()
            error = nil
            items.removeAll { $0.id == item.id }
        } catch {
            self.error = message(error)
        }
    }

    public func approvePurchase(_ item: ApprovalItem) async {
        guard case .purchase(let o) = item else { return }
        await decide(item) { _ = try await api.approvePurchase(o.id) }
    }

    public func decideAction(_ item: ApprovalItem, approve: Bool) async {
        guard case .operatorAction(let s, let a) = item else { return }
        await decide(item) { _ = approve ? try await api.approveAction(s.id, actionId: a.id) : try await api.rejectAction(s.id, actionId: a.id) }
    }

    public func decideAccount(_ item: ApprovalItem, approve: Bool) async {
        guard case .account(let u) = item else { return }
        await decide(item) { approve ? try await api.approveUser(u.id) : try await api.rejectUser(u.id) }
    }

    public func approveStorefront(_ item: ApprovalItem) async {
        guard case .storefront(let s) = item else { return }
        await decide(item) { _ = try await api.approveStorefront(s.id) }
    }

    public func build(_ item: ApprovalItem) async {
        guard case .build(let s) = item else { return }
        await decide(item) { _ = try await api.build(s.id) }
    }
}

// MARK: - Notifications

@MainActor @Observable
public final class NotificationsModel {
    public private(set) var items: [NotificationItem] = []
    public private(set) var loaded = false
    public var error: String?
    let api: API

    public init(api: API) { self.api = api }

    public var unread: Int { items.filter(\.isUnread).count }

    public func load() async {
        do { items = try await api.notifications(); error = nil } catch { self.error = message(error) }
        loaded = true
    }

    public func markRead(_ item: NotificationItem) async {
        guard item.isUnread else { return }
        do {
            try await api.markRead(item.id)
            if let i = items.firstIndex(where: { $0.id == item.id }) { items[i].readAt = ISO8601DateFormatter().string(from: Date()) }
        } catch {
            self.error = message(error)
        }
    }

    public func markAllRead() async {
        for item in items where item.isUnread { await markRead(item) }
    }

    /// The store a notification's link points at (`/app/stores/<id>...`), or its storeId.
    public nonisolated static func storeId(for item: NotificationItem) -> String? {
        if let id = item.storeId { return id }
        guard let link = item.link, let r = link.range(of: "/app/stores/") else { return nil }
        let rest = link[r.upperBound...]
        let id = rest.prefix { $0 != "/" && $0 != "?" && $0 != "#" }
        return id.isEmpty || id == "new" ? nil : String(id)
    }

    /// The order a notification's link points at (`/app/orders/<id>`).
    public nonisolated static func orderId(for item: NotificationItem) -> String? {
        guard let link = item.link, let r = link.range(of: "/app/orders/") else { return nil }
        let id = link[r.upperBound...].prefix { $0 != "/" && $0 != "?" && $0 != "#" }
        return id.isEmpty ? nil : String(id)
    }
}

// MARK: - Jobs

@MainActor @Observable
public final class JobsModel {
    public private(set) var jobs: [JobListItem] = []
    public private(set) var loaded = false
    public var error: String?
    let api: API

    public init(api: API) { self.api = api }

    public func load() async {
        do { jobs = try await api.jobs(); error = nil } catch { self.error = message(error) }
        loaded = true
    }

    public var active: [JobListItem] { jobs.filter { Labels.isActiveJob($0.status) } }
    public var recent: [JobListItem] { jobs.filter { !Labels.isActiveJob($0.status) } }
}

@MainActor @Observable
public final class JobModel {
    public let id: String
    public private(set) var detail: JobDetail?
    public var error: String?
    public private(set) var busy = false
    let api: API
    let sleeper: Sleeper

    public init(id: String, api: API, sleeper: @escaping Sleeper = realSleeper) { self.id = id; self.api = api; self.sleeper = sleeper }

    public func load() async {
        do { detail = try await api.job(id); error = nil } catch { self.error = message(error) }
    }

    public func pollWhileActive(maxPolls: Int = 2_000) async {
        var polls = 0
        while let d = detail, Labels.isActiveJob(d.job.status), polls < maxPolls, !Task.isCancelled {
            do { try await sleeper(.seconds(2)) } catch { return }
            polls += 1
            await load()
        }
    }

    public func cancel() async { await command { _ = try await api.cancelJob(id) } }
    public func retry() async { await command { _ = try await api.retryJob(id) } }

    private func command(_ work: () async throws -> Void) async {
        busy = true
        defer { busy = false }
        do { try await work(); await load() } catch { self.error = message(error) }
    }

    public var canCancel: Bool { detail.map { Labels.isActiveJob($0.job.status) && !$0.job.cancelRequested } ?? false }
    public var canRetry: Bool { detail.map { ["Failed", "DeadLettered"].contains($0.job.status) } ?? false }
}

// MARK: - Settings

@MainActor @Observable
public final class SettingsModel {
    public private(set) var overview: OpsOverview?
    public private(set) var capabilities: [Capability] = []
    public private(set) var credentials: [CredentialStatus] = []
    public var error: String?
    public private(set) var busy = false
    let api: API

    public init(api: API) { self.api = api }

    public func load() async {
        do {
            async let o = api.overview()
            async let c = api.capabilities()
            async let k = api.credentials()
            overview = try await o
            capabilities = try await c
            credentials = (try? await k) ?? []
            error = nil
        } catch {
            self.error = message(error)
        }
    }

    public var simulatedCapabilities: [Capability] { capabilities.filter { $0.state == "simulated" } }

    public func setEmergencyStop(_ active: Bool, reason: String) async -> Bool {
        let r = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        if active && r.isEmpty { error = "Give a short reason so the audit trail explains the stop."; return false }
        busy = true
        defer { busy = false }
        do {
            let state = try await api.setEmergencyStop(active: active, reason: active ? r : nil)
            overview?.emergencyStop = state
            error = nil
            return true
        } catch {
            self.error = message(error)
            return false
        }
    }
}
