import Foundation
import Testing
@testable import AicomCore

// View models against a fake server: the flows the screens drive.

@MainActor @Test func restoresARememberedSessionOrSignsOut() async {
    let server = FakeServer()
    server.on("GET /api/auth/me", Fixture.me)
    let session = SessionModel(server: URL(string: "https://aicom.example")!, makeAPI: { _ in server.api })
    await session.restore()
    #expect(session.me?.email == "owner@aicom.local")

    let expired = FakeServer()
    expired.on("GET /api/auth/me", 401, "")
    let s2 = SessionModel(server: URL(string: "https://aicom.example")!, makeAPI: { _ in expired.api })
    await s2.restore()
    #expect(s2.state == .signedOut)

    let none = SessionModel(server: nil, makeAPI: { _ in server.api })
    await none.restore()
    #expect(none.state == .signedOut)
}

@MainActor @Test func signInSavesTheServerAndShowsPendingApproval() async {
    let server = FakeServer()
    server.on("POST /api/auth/login", 403, #"{"title":"Your account is waiting for an admin to approve it. You can sign in once it's approved.","status":403,"code":"pending_approval"}"#)
    final class Saved: @unchecked Sendable { var url: URL? }
    let saved = Saved()
    let session = SessionModel(server: nil, makeAPI: { _ in server.api }, saveServer: { saved.url = $0 })
    await session.signIn(server: "aicom.example.com", email: "a@b.co", password: "pw")
    #expect(saved.url?.absoluteString == "https://aicom.example.com")
    #expect(session.state != .signedIn(try! JSONDecoder().decode(Me.self, from: Data(Fixture.me.utf8))))
    #expect(session.error?.hasPrefix("Your account is waiting") == true)

    await session.signIn(server: "http://insecure.example", email: "a@b.co", password: "pw")
    #expect(session.error?.hasPrefix("Enter the AICOM address") == true)
}

@MainActor @Test func requestAccessChecksTheFormBeforeCallingTheServer() async {
    let server = FakeServer()
    server.on("POST /api/auth/register", 202, #"{"message":"Request received. An admin reviews every new account; once yours is approved you can sign in with this email and password."}"#)
    let session = SessionModel(server: nil, makeAPI: { _ in server.api })
    let rejected = await session.requestAccess(server: "aicom.example.com", email: "dana@example.com", name: "Dana", password: "short")
    #expect(!rejected)
    #expect(server.requests.isEmpty)
    let ok = await session.requestAccess(server: "aicom.example.com", email: "dana@example.com", name: "Dana", password: "green kettles sing loudly")
    #expect(ok)
    #expect(session.notice?.hasPrefix("Request received") == true)
    #expect(server.requests.first?.body?["displayName"] as? String == "Dana")
}

@MainActor @Test func signOutEndsTheServerSessionAndClearsCookies() async {
    let server = FakeServer()
    server.on("GET /api/auth/me", Fixture.me)
    server.on("POST /api/auth/logout", 204, "")
    final class Cleared: @unchecked Sendable { var host: String? }
    let cleared = Cleared()
    let session = SessionModel(server: URL(string: "https://aicom.example")!, makeAPI: { _ in server.api }, clearSession: { cleared.host = $0.host })
    await session.restore()
    await session.signOut()
    #expect(session.state == .signedOut)
    #expect(server.calls("POST /api/auth/logout") == 1)
    #expect(cleared.host == "aicom.example")
}

@MainActor @Test func createsAStoreAndChatsItIntoResearch() async {
    let server = FakeServer()
    server.on("POST /api/stores", 201, Fixture.onboarding)
    server.on("GET /api/stores", Fixture.stores)
    let stores = StoresModel(api: server.api)
    let id = await stores.create()
    #expect(id == "s1")
    #expect(stores.stores.count == 4)

    server.on("GET /api/stores/s1", Fixture.store(status: "Onboarding"))
    server.on("GET /api/stores/s1/onboarding", Fixture.onboarding)
    server.on("POST /api/stores/s1/messages", Fixture.onboarding)
    let store = StoreModel(id: "s1", api: server.api, sleeper: noSleep)
    await store.load()
    #expect(store.stage == .chat)
    #expect(store.onboarding?.readyForResearch == true)

    #expect(await store.send("  Terra  "))
    #expect(server.requests.last(where: { $0.path == "/api/stores/s1/messages" })?.body?["text"] as? String == "Terra")
    #expect(!(await store.send("   ")))

    server.on("POST /api/stores/s1/research", 202, #"{"id":"j1","kind":"store.research","status":"Pending","currentStep":null,"attempt":0,"maxAttempts":3,"lastError":null,"createdAt":"2026-12-27T09:00:00+00:00","updatedAt":"2026-12-27T09:00:00+00:00"}"#)
    server.on("GET /api/stores/s1", Fixture.store(status: "Researching"))
    server.on("GET /api/stores/s1/activity", Fixture.activityRunning)
    await store.startResearch()
    #expect(store.stage == .working(building: false))
    #expect(store.activity?.steps.count == 3)
}

@MainActor @Test func pollsUntilResearchFinishesThenShowsProducts() async {
    let server = FakeServer()
    server.on("GET /api/stores/s1", Fixture.store(status: "Researching"))
    server.on("GET /api/stores/s1/activity", Fixture.activityRunning)
    let store = StoreModel(id: "s1", api: server.api, sleeper: noSleep)
    await store.load()

    // The job completes and the store moves on while the screen polls.
    server.on("GET /api/stores/s1/activity", Fixture.activityDone)
    server.on("GET /api/stores/s1", Fixture.store(status: "ProductsRecommended"))
    server.on("GET /api/stores/s1/recommendations", Fixture.recommendations)
    await store.pollWhileWorking(maxPolls: 10)
    #expect(store.stage == .reviewProducts)
    #expect(store.recommendations.count == 2)
    #expect(store.selected == ["r1"]) // what research pre-selected
    #expect(store.researchSimulated)
    #expect(server.calls("GET /api/stores/s1/activity") <= 3)
}

@MainActor @Test func stopsPollingWhenNothingIsRunning() async {
    let server = FakeServer()
    server.on("GET /api/stores/s1", Fixture.store(status: "ProductsRecommended"))
    server.on("GET /api/stores/s1/recommendations", Fixture.recommendations)
    let store = StoreModel(id: "s1", api: server.api, sleeper: noSleep)
    await store.load()
    await store.pollWhileWorking(maxPolls: 10)
    #expect(server.calls("GET /api/stores/s1/activity") == 0)
}

@MainActor @Test func approvesOnlyTheSelectedProductsInListOrder() async {
    let server = FakeServer()
    server.on("GET /api/stores/s1", Fixture.store(status: "ProductsRecommended"))
    server.on("GET /api/stores/s1/recommendations", Fixture.recommendations)
    server.on("POST /api/stores/s1/products/approve", #"{"id":"s1","status":"ProductsApproved"}"#)
    let store = StoreModel(id: "s1", api: server.api, sleeper: noSleep)
    await store.load()
    store.toggle("r2")
    store.toggle("r1")
    store.toggle("r1")
    await store.approveProducts()
    #expect(server.requests.last(where: { $0.path.hasSuffix("/products/approve") })?.body?["recommendationIds"] as? [String] == ["r1", "r2"])

    store.selected = []
    await store.approveProducts()
    #expect(store.error == "Pick at least one product.")
}

@MainActor @Test func retriesTheRightJobAfterAFailure() async {
    let server = FakeServer()
    server.on("GET /api/stores/s1", Fixture.store(status: "Failed", resume: "Importing"))
    server.on("GET /api/stores/s1/activity", Fixture.activityDone)
    server.on("POST /api/stores/s1/build/retry", 202, #"{"id":"j2","kind":"store.build","status":"Pending","currentStep":null,"attempt":0,"maxAttempts":3,"lastError":null,"createdAt":"2026-12-27T09:00:00+00:00","updatedAt":"2026-12-27T09:00:00+00:00"}"#)
    let store = StoreModel(id: "s1", api: server.api, sleeper: noSleep)
    await store.load()
    #expect(store.stage == .failed(building: true))
    await store.retry()
    #expect(server.calls("POST /api/stores/s1/build/retry") == 1)
    #expect(server.calls("POST /api/stores/s1/research/retry") == 0)
}

@MainActor @Test func gathersApprovalsFromEverySource() async {
    let server = FakeServer()
    server.on("GET /api/stores", Fixture.stores)
    server.on("GET /api/orders", Fixture.ordersAttention)
    server.on("GET /api/stores/s2/operator/messages", "[]")
    server.on("GET /api/stores/s3/operator/messages", Fixture.operatorMessages)
    server.on("GET /api/admin/users", Fixture.pendingUsers)
    let model = ApprovalsModel(api: server.api, isAdmin: true)
    await model.load()
    #expect(model.items.map(\.id) == ["purchase:o1", "operator:a1", "storefront:s2", "products:s1", "build:s4", "account:u9"])
    #expect(model.problems.isEmpty)
    // Only stores with a storefront are asked about Operator actions.
    #expect(server.calls("GET /api/stores/s1/operator/messages") == 0)
    #expect(server.requests.first(where: { $0.path == "/api/admin/users" })?.query == "status=Pending")

    server.on("POST /api/orders/o1/purchase/approve", Fixture.orderDetail)
    await model.approvePurchase(model.items[0])
    #expect(!model.items.contains { $0.id == "purchase:o1" })

    server.on("POST /api/stores/s3/operator/actions/a1/reject", #"{"id":"a1","type":"set_price","summary":"s","reason":"r","status":"Rejected","outcome":"Rejected by the owner.","createdAt":"2026-12-27T07:00:01+00:00"}"#)
    await model.decideAction(model.items[0], approve: false)
    #expect(server.calls("POST /api/stores/s3/operator/actions/a1/reject") == 1)
    #expect(model.items.first?.id == "storefront:s2")
}

@MainActor @Test func approvalsStillShowWhenOneSourceFails() async {
    let server = FakeServer()
    server.on("GET /api/stores", Fixture.stores)
    server.on("GET /api/orders", 500, #"{"title":"Something went wrong","status":500}"#)
    server.on("GET /api/stores/s2/operator/messages", "[]")
    server.on("GET /api/stores/s3/operator/messages", "[]")
    let model = ApprovalsModel(api: server.api, isAdmin: false)
    await model.load()
    #expect(model.problems == ["Orders"])
    #expect(model.items.count == 3)
    #expect(server.calls("GET /api/admin/users") == 0) // members never ask for account requests
}

@MainActor @Test func pagesOrdersWithoutDuplicates() async {
    let server = FakeServer()
    let page1 = Fixture.ordersAttention.replacingOccurrences(of: #""nextCursor":null"#, with: #""nextCursor":"c1""#)
    server.on("GET /api/orders", page1)
    let orders = OrdersModel(api: server.api)
    await orders.load()
    #expect(orders.nextCursor == "c1")
    server.on("GET /api/orders", Fixture.ordersAttention)
    await orders.loadMore()
    #expect(orders.orders.count == 1)
    #expect(orders.nextCursor == nil)
    #expect(server.requests.last?.query == "cursor=c1")
}

@MainActor @Test func refundsAreCheckedBeforeSending() async {
    let server = FakeServer()
    server.on("GET /api/orders/o1", Fixture.orderDetail)
    server.on("POST /api/orders/o1/refund", Fixture.orderDetail)
    let order = OrderModel(id: "o1", api: server.api)
    await order.load()
    #expect(!(await order.refund(amountText: "abc", reason: "x")))
    #expect(!(await order.refund(amountText: "100", reason: "x")))
    #expect(order.error == "You can refund at most $58.00.")
    #expect(await order.refund(amountText: "12.50", reason: "Damaged"))
    #expect(server.requests.last?.body?["amountMinor"] as? Int == 1250)
}

@MainActor @Test func notificationsMarkReadOnce() async {
    let server = FakeServer()
    server.on("GET /api/notifications", #"[{"id":"n1","storeId":"s1","severity":"success","title":"Research finished","body":"2 products","link":"/app/stores/s1","createdAt":"2026-12-27T08:00:00+00:00","readAt":null},{"id":"n2","storeId":null,"severity":"info","title":"Old","body":"x","link":null,"createdAt":"2026-12-26T08:00:00+00:00","readAt":"2026-12-26T09:00:00+00:00"}]"#)
    server.on("POST /api/notifications/n1/read", 204, "")
    let model = NotificationsModel(api: server.api)
    await model.load()
    #expect(model.unread == 1)
    await model.markAllRead()
    await model.markAllRead()
    #expect(model.unread == 0)
    #expect(server.calls("POST /api/notifications/n1/read") == 1)
    #expect(server.calls("POST /api/notifications/n2/read") == 0)
}

@MainActor @Test func emergencyStopNeedsAReason() async {
    let server = FakeServer()
    server.on("POST /api/ops/emergency-stop", #"{"active":true,"reason":"Checking prices","activatedBy":"u1","activatedAt":"2026-12-27T09:00:00+00:00","scope":"workspace"}"#)
    let model = SettingsModel(api: server.api)
    #expect(!(await model.setEmergencyStop(true, reason: "  ")))
    #expect(server.requests.isEmpty)
    #expect(await model.setEmergencyStop(true, reason: "Checking prices"))
    #expect(server.requests.first?.body?["reason"] as? String == "Checking prices")
}

@MainActor @Test func jobDetailPollsWhileActiveAndOffersRetryAfterFailure() async {
    let server = FakeServer()
    let running = #"{"job":{"id":"j1","kind":"store.build","status":"Running","storeId":"s1","storeName":"Terra","currentStep":"design_store","attempt":1,"maxAttempts":3,"lastError":null,"cancelRequested":false,"createdAt":"2026-12-27T08:00:00+00:00","updatedAt":"2026-12-27T08:01:00+00:00","costMicroUsd":12000,"runAfter":"2026-12-27T08:00:00+00:00"},"events":[],"usage":[]}"#
    server.on("GET /api/jobs/j1", running)
    let job = JobModel(id: "j1", api: server.api, sleeper: noSleep)
    await job.load()
    #expect(job.canCancel)
    #expect(!job.canRetry)
    server.on("GET /api/jobs/j1", running.replacingOccurrences(of: #""status":"Running""#, with: #""status":"DeadLettered""#))
    await job.pollWhileActive(maxPolls: 5)
    #expect(job.canRetry)
    #expect(!job.canCancel)
}

@MainActor @Test func aConflictReloadsTheOrderAndKeepsTheMessage() async {
    let server = FakeServer()
    server.on("GET /api/orders/o1", Fixture.orderDetail)
    server.on("POST /api/orders/o1/refund", 409, #"{"title":"This order was just changed by something else. Refresh and try again.","status":409,"code":"concurrency_conflict"}"#)
    let order = OrderModel(id: "o1", api: server.api)
    await order.load()
    #expect(!(await order.refund(amountText: "5", reason: "x")))
    #expect(order.error == "This order was just changed by something else. Refresh and try again.")
    #expect(server.calls("GET /api/orders/o1") == 2)
    #expect(order.detail != nil)
}
