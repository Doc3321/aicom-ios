import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import AicomCore

/// Contract test against a running AICOM backend (never production: it creates a store, a test order and an account request).
/// Skipped unless AICOM_LIVE_URL is set, for example:
///   AICOM_LIVE_URL=http://127.0.0.1:5080 AICOM_LIVE_EMAIL=owner@aicom.local AICOM_LIVE_PASSWORD=aicom-dev-password swift test
/// It walks the owner's whole flow with the app's own client and view models, so every model decodes real answers.
@MainActor @Test(.timeLimit(.minutes(10))) func liveOwnerFlowAgainstARealServer() async throws {
    let env = ProcessInfo.processInfo.environment
    guard let base = env["AICOM_LIVE_URL"].flatMap(URL.init(string:)),
          let email = env["AICOM_LIVE_EMAIL"], let password = env["AICOM_LIVE_PASSWORD"] else { return }

    let config = URLSessionConfiguration.default
    config.httpCookieStorage = HTTPCookieStorage.shared
    config.httpCookieAcceptPolicy = .always
    let api = API(base: base, session: URLSession(configuration: config))

    func waitFor(_ storeId: String, until done: (StoreStatus) -> Bool, seconds: Int = 240) async throws -> StoreDetail {
        let model = StoreModel(id: storeId, api: api, sleeper: { try await Task.sleep(for: $0) })
        for _ in 0..<(seconds / 2) {
            await model.load()
            if let s = model.store, done(s.status) { return s }
            try await Task.sleep(for: .seconds(2))
        }
        throw APIError(status: 0, code: "timeout", message: "Store \(storeId) stayed \(model.store?.status.rawValue ?? "?")")
    }

    // Sign in (session cookie) and who am I. SessionModel refuses http on purpose (production cookies are Secure),
    // and a local dev server is http, so this signs in through the client directly, then restores like a relaunch.
    _ = try await api.login(email: email, password: password)
    let session = SessionModel(server: base, makeAPI: { _ in api })
    await session.restore()
    let me = try #require(session.me)
    #expect(me.email == email)

    // Create a store by chat until AICOM is ready to research.
    let stores = StoresModel(api: api)
    let storeId = try #require(await stores.create())
    let store = StoreModel(id: storeId, api: api)
    await store.load()
    #expect(store.stage == .chat)
    #expect(store.onboarding?.messages.first?.fromAssistant == true)
    #expect(await store.send("Ceramic plant pots for small apartments"))
    var turns = 0
    while store.onboarding?.readyForResearch != true, turns < 8 {
        let o = try #require(store.onboarding)
        #expect(await store.send(o.skipLabel ?? o.suggestions.first ?? "You decide"))
        turns += 1
    }
    #expect(store.onboarding?.readyForResearch == true)

    // Research runs on the worker; the screen polls activity.
    await store.startResearch()
    #expect(store.error == nil)
    let activity = try await api.activity(storeId)
    #expect(!activity.steps.isEmpty)
    var researched = try await waitFor(storeId) { $0 != .researching }
    #expect(researched.status == .productsRecommended)

    // Approvals: the products decision shows up, then the owner approves three.
    var approvals = await ApprovalsLoader.load(api: api, isAdmin: me.isAdmin)
    #expect(approvals.items.contains(.products(try #require(try await api.stores().first { $0.id == storeId }))))
    await store.load()
    #expect(store.stage == .reviewProducts)
    #expect(!store.recommendations.isEmpty)
    store.selected = Set(store.recommendations.prefix(3).map(\.id))
    await store.approveProducts()
    #expect(store.error == nil)
    #expect(store.stage == .readyToBuild)

    // Build and wait for the preview.
    await store.build()
    #expect(store.error == nil)
    researched = try await waitFor(storeId) { $0.hasStorefront || $0 == .failed }
    #expect(researched.status == .previewReady)
    await store.load()
    #expect(store.readiness?.checks.contains { $0.outcome == .notImplemented } == true)
    #expect(store.readiness?.checks.contains { $0.outcome == .unknown } == false)
    let storefront = try await api.storefront(storeId)
    #expect(storefront.version >= 1)
    #expect(await store.editStorefront("Make the headline shorter"))
    #expect(store.lastEditReply?.isEmpty == false)

    let products = ProductsModel(storeId: storeId, api: api)
    await products.load()
    #expect(products.error == nil)
    let product = try #require(products.products.first)
    await products.setSoldOut(product, true)
    await products.setSoldOut(product, false)
    #expect(products.error == nil)

    // Storefront approval from the approvals list.
    approvals = await ApprovalsLoader.load(api: api, isAdmin: me.isAdmin)
    let approvalsModel = ApprovalsModel(api: api, isAdmin: me.isAdmin)
    await approvalsModel.load()
    let storefrontItem = try #require(approvalsModel.items.first { $0.id == "storefront:" + storeId })
    await approvalsModel.approveStorefront(storefrontItem)
    #expect(approvalsModel.error == nil)
    #expect(try await api.store(storeId).status == .financialSetup)

    // A test order, the way the storefront places one (simulated payment), then the order screens.
    struct Item: Encodable, Sendable { var productId: String; var quantity: Int }
    struct Address: Encodable, Sendable { var name = "Dana Levi", line1 = "1 Main St", city = "Tel Aviv", postalCode = "61000", countryCode = "IL" }
    struct Checkout: Encodable, Sendable { var checkoutKey: String; var items: [Item]; var email: String; var shipTo: Address; var testScenario: String? }
    struct Pay: Encodable, Sendable { var succeed: Bool }
    struct Placed: Decodable { var orderId: String }
    let placed = try await api.call("POST", "/stores/\(storeId)/checkout",
        body: Checkout(checkoutKey: UUID().uuidString, items: [Item(productId: product.id, quantity: 2)], email: "buyer@example.com", shipTo: Address(), testScenario: nil),
        as: Placed.self)
    _ = try await api.call("POST", "/stores/\(storeId)/checkout/\(placed.orderId)/pay", body: Pay(succeed: true), as: Ignored.self)

    let orders = OrdersModel(api: api, storeId: storeId)
    await orders.load()
    #expect(orders.error == nil)
    #expect(orders.orders.contains { $0.id == placed.orderId })
    let order = OrderModel(id: placed.orderId, api: api)
    await order.load()
    let detail = try #require(order.detail)
    #expect(detail.order.simulatedPayment)
    #expect(detail.order.lines.first?.quantity == 2)
    for filter in OrdersModel.Filter.allCases {
        orders.filter = filter
        await orders.load()
        #expect(orders.error == nil)
    }
    if detail.actions.canApprovePurchase { await order.approvePurchase(); #expect(order.error == nil) }
    // Approving hands the purchase to the worker, which changes the order; refund once it has settled.
    for _ in 0..<20 {
        await order.load()
        if !["Authorized", "Submitting"].contains(order.detail?.purchase?.status ?? "") { break }
        try await Task.sleep(for: .seconds(1))
    }
    if order.detail?.actions.canRefund == true {
        let ok = await order.refund(amountText: "1.00", reason: "Contract test")
        #expect(ok, "refund refused: \(order.error ?? "")")
    }

    // Notifications, jobs, settings.
    let notifications = NotificationsModel(api: api)
    await notifications.load()
    #expect(notifications.error == nil)
    if let first = notifications.items.first(where: \.isUnread) { await notifications.markRead(first); #expect(notifications.error == nil) }

    let jobs = JobsModel(api: api)
    await jobs.load()
    #expect(jobs.jobs.contains { $0.storeId == storeId })
    let job = JobModel(id: try #require(jobs.jobs.first).id, api: api)
    await job.load()
    #expect(job.detail != nil)

    let settings = SettingsModel(api: api)
    await settings.load()
    #expect(settings.error == nil)
    #expect(!settings.capabilities.isEmpty)
    #expect(settings.overview != nil)

    // Request access from a new address, then the admin sees it among approvals.
    let unique = "ios-\(UUID().uuidString.prefix(8).lowercased())@example.com"
    // The server allows 5 account requests per hour per address (Auth:RegisterPerHour); repeated runs hit it on purpose.
    var requested = true
    do {
        _ = try await api.register(email: unique, displayName: "Contract Test", password: "green kettles sing loudly at dawn")
    } catch let e as APIError where e.status == 429 {
        requested = false
    }
    if me.isAdmin && requested {
        let pending = try await api.adminUsers(status: "Pending")
        #expect(pending.contains { $0.email == unique })
    }

    // Operator conversation decodes (empty or not).
    _ = try await api.operatorMessages(storeId)

    // Sign out ends the session on the server.
    try await api.logout()
    await #expect(throws: APIError.self) { try await api.me() }
}
