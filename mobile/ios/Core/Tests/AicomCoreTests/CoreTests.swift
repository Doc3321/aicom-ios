import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import AicomCore

// MARK: - API client

@Test func signsInWithTheCsrfHeaderAndRememberMe() async throws {
    let server = FakeServer()
    server.on("POST /api/auth/login", Fixture.me)
    let me = try await server.api.login(email: "owner@aicom.local", password: "pw")
    #expect(me.displayName == "Operator")
    #expect(me.isAdmin)
    let r = try #require(server.requests.first)
    #expect(r.header("X-AICOM-Request") == "1")
    #expect(r.header("Content-Type") == "application/json")
    #expect(r.body?["remember"] as? Bool == true)
    #expect(r.body?["email"] as? String == "owner@aicom.local")
}

@Test func readsNeverSendTheCsrfHeader() async throws {
    let server = FakeServer()
    server.on("GET /api/stores", Fixture.stores)
    _ = try await server.api.stores()
    #expect(server.requests.first?.header("X-AICOM-Request") == nil)
}

@Test func reportsProblemDetailsLikeTheWebApp() async throws {
    let server = FakeServer()
    server.on("POST /api/auth/login", 403, #"{"type":"x","title":"Your account is waiting for an admin to approve it. You can sign in once it's approved.","status":403,"code":"pending_approval"}"#)
    do {
        _ = try await server.api.login(email: "a@b.co", password: "x")
        Issue.record("expected an error")
    } catch let e as APIError {
        #expect(e.status == 403)
        #expect(e.code == "pending_approval")
        #expect(e.isAccountBlocked)
        #expect(e.message.hasPrefix("Your account is waiting"))
    }
}

@Test func prefersDetailOverTitleExceptForServerErrors() {
    let validation = APIError.from(status: 400, body: Data(#"{"title":"Validation failed","detail":"Type a message first.","status":400,"code":"validation"}"#.utf8))
    #expect(validation.message == "Type a message first.")
    let crash = APIError.from(status: 500, body: Data(#"{"title":"Something broke","detail":"NullReferenceException at ...","status":500}"#.utf8))
    #expect(crash.message == "Something broke")
    let empty = APIError.from(status: 429, body: Data())
    #expect(empty.message == "Too many requests. Give it a moment.")
    #expect(empty.code == "429")
}

@Test func networkFailuresBecomeOneFriendlyError() async {
    let api = API(base: URL(string: "https://aicom.example")!) { _ in throw URLError(.notConnectedToInternet) }
    await #expect(throws: APIError.network) { try await api.me() }
}

@Test func buildsQueriesAndSkipsEmptyOnes() async throws {
    let server = FakeServer()
    server.on("GET /api/orders", Fixture.ordersAttention)
    _ = try await server.api.orders(storeId: "s3", filter: "attention", cursor: nil)
    let r = try #require(server.requests.first)
    #expect(r.query == "filter=attention&storeId=s3")
}

@Test func sendsTheApprovedRecommendationIds() async throws {
    let server = FakeServer()
    server.on("POST /api/stores/s1/products/approve", #"{"id":"s1","status":"ProductsApproved"}"#)
    let t = try await server.api.approveProducts("s1", recommendationIds: ["r1", "r2"])
    #expect(t.status == .productsApproved)
    #expect(server.requests.first?.body?["recommendationIds"] as? [String] == ["r1", "r2"])
}

@Test func emergencyStopSendsNullReasonWhenTurningOff() async throws {
    let server = FakeServer()
    server.on("POST /api/ops/emergency-stop", #"{"active":false,"reason":null,"activatedBy":null,"activatedAt":null,"scope":null}"#)
    let s = try await server.api.setEmergencyStop(active: false, reason: nil)
    #expect(!s.active)
    let body = try #require(server.requests.first?.body)
    #expect(body["reason"] is NSNull)
}

@Test func previewUrlIsTheWebPreviewPage() {
    let api = API(base: URL(string: "https://aicom.example")!) { _ in (Data(), 200) }
    #expect(api.previewURL("s1").absoluteString == "https://aicom.example/preview/s1")
}

// MARK: - Decoding real shapes

@Test func decodesStoreDetailAndOnboardingWithANumericStatus() throws {
    let store = try JSONDecoder().decode(StoreDetail.self, from: Data(Fixture.store(status: "ProductsRecommended").utf8))
    #expect(store.status == .productsRecommended)
    #expect(store.displayName == "Untitled store")
    #expect(store.researchResult?.simulated == true)
    #expect(store.allowedNext?.contains(.cancelled) == true)

    let onboarding = try JSONDecoder().decode(OnboardingState.self, from: Data(Fixture.onboarding.utf8))
    #expect(onboarding.status == .onboarding)
    #expect(onboarding.messages.first?.fromAssistant == true)
    #expect(onboarding.suggestions == ["Terra", "Kiln"])
}

/// Exactly what GET /api/stores/{id}/launch-readiness returned from the real backend: outcomes are ordinals.
@Test func decodesLaunchReadinessOrdinals() throws {
    let json = #"{"allCriticalPassed":false,"checks":[{"key":"storefront","title":"Approved storefront version","critical":true,"outcome":0,"detail":"You approved the current storefront version."},{"key":"media","title":"Every product has a real product photo","critical":true,"outcome":1,"detail":"3 product(s) have no photo yet."},{"key":"payments","title":"Payment provider connected and healthy","critical":true,"outcome":2,"detail":"Only the simulated payment provider exists."},{"key":"x","title":"x","critical":false,"outcome":"Passed","detail":""}]}"#
    let r = try JSONDecoder().decode(LaunchReadiness.self, from: Data(json.utf8))
    #expect(r.checks.map(\.outcome) == [.passed, .failed, .notImplemented, .passed])
}

@Test func unknownStatusesNeverBreakDecoding() throws {
    struct Box: Decodable { var s: StoreStatus }
    #expect(try JSONDecoder().decode(Box.self, from: Data(#"{"s":"Teleporting"}"#.utf8)).s == .unknown)
    #expect(try JSONDecoder().decode(Box.self, from: Data(#"{"s":18}"#.utf8)).s == .cancelled)
    #expect(try JSONDecoder().decode(Box.self, from: Data(#"{"s":99}"#.utf8)).s == .unknown)
}

@Test func decodesOrdersOperatorAndAdminShapes() throws {
    let detail = try JSONDecoder().decode(OrderDetail.self, from: Data(Fixture.orderDetail.utf8))
    #expect(detail.purchase?.simulated == true)
    #expect(detail.order.simulatedPayment)
    #expect(detail.actions.refundableMinor == 5800)
    let messages = try JSONDecoder().decode([OperatorMessage].self, from: Data(Fixture.operatorMessages.utf8))
    #expect(messages.flatMap(\.actions).filter(\.isPending).map(\.id) == ["a1"])
    let users = try JSONDecoder().decode([AdminUser].self, from: Data(Fixture.pendingUsers.utf8))
    #expect(users.first?.status == "Pending")
}

// MARK: - Formatting

@Test func parsesServerTimestamps() throws {
    let seven = try #require(AicomDate.parse("2026-12-27T08:57:59.1234567+00:00"))
    let plain = try #require(AicomDate.parse("2026-12-27T08:57:59Z"))
    #expect(abs(seven.timeIntervalSince(plain) - 0.1234567) < 0.0001)
    #expect(AicomDate.parse("2026-12-27T10:57:59+02:00") == plain)
    #expect(AicomDate.parse("yesterday") == nil)
    #expect(AicomDate.parse(nil) == nil)
}

@Test func saysHowLongAgo() {
    let now = AicomDate.parse("2026-12-27T12:00:00Z")!
    #expect(AicomDate.ago("2026-12-27T11:59:30Z", now: now) == "just now")
    #expect(AicomDate.ago("2026-12-27T11:55:00Z", now: now) == "5 min ago")
    #expect(AicomDate.ago("2026-12-27T09:00:00Z", now: now) == "3 hr ago")
    #expect(AicomDate.ago("2026-12-26T12:00:00Z", now: now) == "1 day ago")
    #expect(AicomDate.ago("2026-12-24T12:00:00Z", now: now) == "3 days ago")
}

@Test func formatsMoney() {
    #expect(Money.format(2900, "USD") == "$29.00")
    // Like the web app (formatMoney divides by 100 for every currency).
    #expect(Money.format(150000, "JPY") == "¥1,500")
    #expect(Money.format(-250, "EUR") == "-€2.50")
    #expect(Money.microUsd(1_234_567) == "$1.23")
    #expect(Money.microUsd(1_234) == "$0.0012")
    #expect(Money.percent(bps: 5966) == "60%")
    #expect(Money.percent(bps: nil) == "–")
}

@Test func readsRefundAmounts() {
    #expect(Money.minor(from: "12") == 1200)
    #expect(Money.minor(from: "12.5") == 1250)
    #expect(Money.minor(from: "12,50") == 1250)
    #expect(Money.minor(from: ".99") == 99)
    #expect(Money.minor(from: "12.555") == nil)
    #expect(Money.minor(from: "-3") == nil)
    #expect(Money.minor(from: "") == nil)
    #expect(Money.minor(from: "1.2.3") == nil)
}

@Test func labelsMatchTheWebApp() {
    #expect(Labels.store(.productsRecommended) == "Products ready to review")
    #expect(Labels.store(.failed) == "Needs attention")
    #expect(Labels.storeTone(.researching) == .accent)
    #expect(Labels.job("DeadLettered") == "Gave up")
    #expect(Labels.jobKind("store.research") == "Market and product research")
    #expect(Labels.jobKind("brand.new_thing") == "Brand new thing")
    #expect(Labels.capability("simulated") == "Simulated")
    #expect(Labels.launchCheck(.notImplemented) == "Not built yet")
    #expect(Labels.isActiveJob("RetryScheduled"))
    #expect(!Labels.isActiveJob("Completed"))
}

// MARK: - Rules

@Test func picksTheStageForEveryStatus() {
    #expect(StoreStage(status: .onboarding, resume: nil) == .chat)
    #expect(StoreStage(status: .researching, resume: nil) == .working(building: false))
    #expect(StoreStage(status: .generatingContent, resume: nil) == .working(building: true))
    #expect(StoreStage(status: .productsRecommended, resume: nil) == .reviewProducts)
    #expect(StoreStage(status: .productsApproved, resume: nil) == .readyToBuild)
    #expect(StoreStage(status: .previewReady, resume: nil) == .storefront(awaitingApproval: true))
    #expect(StoreStage(status: .live, resume: nil) == .storefront(awaitingApproval: false))
    #expect(StoreStage(status: .failed, resume: .researching) == .failed(building: false))
    #expect(StoreStage(status: .failed, resume: .importing) == .failed(building: true))
    #expect(StoreStage(status: .recoveryRequired, resume: .live) == .storefront(awaitingApproval: false))
    #expect(StoreStage(status: .cancelled, resume: nil) == .cancelled)
    #expect(StoreStage(status: .researching, resume: nil).polls)
    #expect(!StoreStage(status: .productsRecommended, resume: nil).polls)
    // Every status maps to something (no crash, no accidental polling outside work).
    for s in StoreStatus.allCases where !s.isWorking || s == .verifying {
        #expect(!StoreStage(status: s, resume: nil).polls)
    }
}

@Test func normalisesTheServerAddress() {
    #expect(ServerAddress.normalize(" aicom.example.com ")?.absoluteString == "https://aicom.example.com")
    #expect(ServerAddress.normalize("https://aicom.example.com/app/stores?x=1")?.absoluteString == "https://aicom.example.com")
    #expect(ServerAddress.normalize("https://aicom.example.com:8443")?.absoluteString == "https://aicom.example.com:8443")
    #expect(ServerAddress.normalize("http://aicom.example.com") == nil)
    #expect(ServerAddress.normalize("localhost") == nil)
    #expect(ServerAddress.normalize("") == nil)
    #expect(ServerAddress.normalize("two words.com") == nil)
}

@Test func checksTheAccessRequestFormLikeTheServer() {
    #expect(AccessRequestForm.problem(email: "", name: "Dana", password: "x") == "Enter your email address.")
    #expect(AccessRequestForm.problem(email: "dana@", name: "Dana", password: "x") == "Enter a valid email address.")
    #expect(AccessRequestForm.problem(email: "dana@example.com", name: " ", password: "x") == "Enter your name.")
    #expect(AccessRequestForm.problem(email: "dana@example.com", name: "Dana", password: "short") == "Use at least 15 characters. A short sentence works well.")
    #expect(AccessRequestForm.problem(email: "dana@example.com", name: "Dana", password: "green kettles sing loudly") == nil)
}

@Test func findsStoreAndOrderLinksInNotifications() {
    func n(_ link: String?, store: String? = nil) -> NotificationItem {
        NotificationItem(id: "n", storeId: store, severity: "info", title: "t", body: "b", link: link, createdAt: "2026-12-27T00:00:00Z", readAt: nil)
    }
    #expect(NotificationsModel.storeId(for: n("/app/stores/abc/products")) == "abc")
    #expect(NotificationsModel.storeId(for: n("/app/stores/abc?tab=1")) == "abc")
    #expect(NotificationsModel.storeId(for: n("/app/stores/new")) == nil)
    #expect(NotificationsModel.storeId(for: n(nil, store: "s9")) == "s9")
    #expect(NotificationsModel.orderId(for: n("/app/orders/o1")) == "o1")
    #expect(NotificationsModel.orderId(for: n("/app/activity")) == nil)
}
