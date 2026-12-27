import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import AicomCore

/// A fake server: answers by "METHOD /api/path" and records every request.
final class FakeServer: @unchecked Sendable {
    struct Recorded {
        var method: String; var path: String; var query: String?; var headers: [String: String]; var body: [String: Any]?
        /// HTTP header names are case-insensitive (Foundation on Linux rewrites their casing).
        func header(_ name: String) -> String? { headers.first { $0.key.lowercased() == name.lowercased() }?.value }
    }

    private let lock = NSLock()
    private var routes: [String: (Int, String)] = [:]
    private var log: [Recorded] = []

    func on(_ route: String, _ status: Int, _ json: String) {
        lock.lock(); routes[route] = (status, json); lock.unlock()
    }

    func on(_ route: String, _ json: String) { on(route, 200, json) }

    var requests: [Recorded] { lock.lock(); defer { lock.unlock() }; return log }

    func calls(_ route: String) -> Int { requests.filter { "\($0.method) \($0.path)" == route }.count }

    private func record(_ r: Recorded) -> (Int, String)? {
        lock.lock(); defer { lock.unlock() }
        log.append(r)
        return routes["\(r.method) \(r.path)"]
    }

    var api: API {
        API(base: URL(string: "https://aicom.example")!) { [self] r in
            let path = r.url!.path
            let body = r.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            let answer = record(Recorded(method: r.httpMethod ?? "GET", path: path, query: r.url!.query, headers: r.allHTTPHeaderFields ?? [:], body: body))
            guard let (status, json) = answer else { return (Data(#"{"title":"Not found","status":404}"#.utf8), 404) }
            return (Data(json.utf8), status)
        }
    }
}

let noSleep: Sleeper = { _ in await Task.yield() }

/// JSON shaped exactly like the API's answers (ASP.NET camelCase, DateTimeOffset with 7 fractional digits).
enum Fixture {
    static let me = #"{"id":"0b6c3a52-7a2f-4b8e-9d55-1d2c3e4f5a6b","email":"owner@aicom.local","displayName":"Operator","role":"Admin","status":"Active"}"#

    static func store(_ id: String = "s1", status: String = "Onboarding", resume: String? = nil, name: String? = nil, simulated: Bool = true) -> String {
        let resumeJSON = resume.map { "\"\($0)\"" } ?? "null"
        let nameJSON = name.map { "\"\($0)\"" } ?? "null"
        return #"{"id":"\#(id)","slug":"store-7k2m","name":\#(nameJSON),"status":"\#(status)","resumeStatus":\#(resumeJSON),"statusChangedAt":"2026-12-27T08:57:59.1234567+00:00","brief":{"businessIdea":"Ceramic plant pots","category":null,"providedName":null,"designNotes":null,"targetAudience":null,"productLinks":[],"nameDecided":false,"designDecided":false,"productsDecided":false},"version":3,"researchJob":{"id":"j1","kind":"store.research","status":"Completed","currentStep":"finalize","attempt":1,"maxAttempts":3,"lastError":null,"createdAt":"2026-12-27T08:50:00+00:00","updatedAt":"2026-12-27T08:55:00.5+00:00"},"researchResult":{"recommendationCount":2,"theme":"Calm","nameSuggestions":["Terra"],"simulated":\#(simulated),"provider":"simulated"},"recommendationCount":2,"allowedNext":["ProductsApproved","Researching","Cancelled"]}"#
    }

    static let stores = #"[{"id":"s1","slug":"store-7k2m","name":"Terra","status":"ProductsRecommended","resumeStatus":null,"updatedAt":"2026-12-27T08:57:59.1234567+00:00","version":3},{"id":"s2","slug":"store-9q1x","name":null,"status":"PreviewReady","resumeStatus":null,"updatedAt":"2026-12-26T10:00:00+00:00","version":9},{"id":"s3","slug":"store-3b3b","name":"Kiln","status":"Live","resumeStatus":null,"updatedAt":"2026-12-25T10:00:00+00:00","version":12},{"id":"s4","slug":"store-4c4c","name":"Loom","status":"ProductsApproved","resumeStatus":null,"updatedAt":"2026-12-24T10:00:00+00:00","version":5}]"#

    /// The onboarding answer writes `status` as the raw enum (no global string-enum converter): 1 = Onboarding.
    static let onboarding = #"{"storeId":"s1","status":1,"messages":[{"id":1,"role":"assistant","content":"What would you like to sell?","createdAt":"2026-12-27T08:57:59.1234567+00:00"},{"id":2,"role":"user","content":"Ceramic plant pots","createdAt":"2026-12-27T08:58:10+00:00"}],"openTopic":"name","placeholder":"A name, or skip","skipLabel":"You pick a name","suggestions":["Terra","Kiln"],"canChat":true,"readyForResearch":true}"#

    static let activityRunning = #"{"job":{"id":"j1","kind":"store.research","status":"Running","currentStep":"discover_products","attempt":1,"maxAttempts":3,"lastError":null,"createdAt":"2026-12-27T08:50:00+00:00","updatedAt":"2026-12-27T08:55:00+00:00"},"steps":[{"key":"analyze_brief","title":"Analyzing your business concept","state":"done"},{"key":"discover_products","title":"Searching supplier catalogs","state":"running"},{"key":"finalize","title":"Ranking products and preparing recommendations","state":"pending"}],"events":[{"id":41,"type":"step_started","step":"discover_products","message":"Searching the simulated supplier","occurredAt":"2026-12-27T08:55:00.0000001+00:00"}],"cursor":41}"#

    static let activityDone = activityRunning.replacingOccurrences(of: #""status":"Running""#, with: #""status":"Completed""#)

    static let recommendations = #"[{"id":"r1","externalId":"sim-1","title":"Speckled planter","supplierName":"Simulated supplier","sourceUrl":null,"imageUrl":"https://img.example/1.jpg","category":"Home","currency":"USD","supplierCostMinor":820,"shippingCostMinor":350,"shippingMethod":"Standard","suggestedPriceMinor":2900,"marginBasisPoints":5966,"rating":4.6,"reviewCount":212,"ratingsPublished":true,"shippingDaysMin":6,"shippingDaysMax":11,"listedCount":null,"inventoryCount":540,"relevance":88,"score":82,"rationale":"Matches the calm look.","risks":["Fragile in transit"],"source":"Simulated","verified":false,"retrievedAt":"2026-12-27T08:55:00+00:00","selected":true},{"id":"r2","externalId":"sim-2","title":"Hanging pot","supplierName":"Simulated supplier","sourceUrl":null,"imageUrl":null,"category":"Home","currency":"USD","supplierCostMinor":500,"shippingCostMinor":null,"shippingMethod":null,"suggestedPriceMinor":1900,"marginBasisPoints":null,"rating":null,"reviewCount":null,"ratingsPublished":false,"shippingDaysMin":null,"shippingDaysMax":null,"listedCount":null,"inventoryCount":null,"relevance":70,"score":64,"rationale":"Cheaper add-on.","risks":[],"source":"Simulated","verified":false,"retrievedAt":"2026-12-27T08:55:00+00:00","selected":false}]"#

    static let ordersAttention = #"{"items":[{"id":"o1","storeId":"s3","storeName":"Kiln","number":1042,"customerEmail":"buyer@example.com","currency":"USD","totalMinor":5800,"status":"Open","payment":"Paid","fulfillment":"FulfillmentPending","purchase":"RequiresApproval","needsAttention":true,"isTest":true,"itemCount":2,"createdAt":"2026-12-27T07:00:00+00:00"}],"nextCursor":null}"#

    static let operatorMessages = #"[{"id":"m1","role":"owner","text":"Raise the planter price","status":"Done","reply":null,"dashboardId":null,"simulated":false,"error":null,"actions":[],"createdAt":"2026-12-27T07:00:00+00:00"},{"id":"m2","role":"operator","text":null,"status":"Done","reply":{"answer":"Done.","evidence":[],"dashboardTitle":null,"widgets":[],"memories":[],"actions":[],"followUps":[]},"dashboardId":null,"simulated":true,"error":null,"actions":[{"id":"a1","type":"set_price","summary":"Set Speckled planter to $32.00","reason":"Margin is below your target.","status":"PendingApproval","outcome":null,"createdAt":"2026-12-27T07:00:01+00:00"},{"id":"a2","type":"mark_sold_out","summary":"Mark Hanging pot sold out","reason":"Supplier stock is zero.","status":"Executed","outcome":"Done","createdAt":"2026-12-27T07:00:01+00:00"}],"createdAt":"2026-12-27T07:00:00.001+00:00"}]"#

    static let pendingUsers = #"[{"id":"u9","email":"new@example.com","displayName":"Dana","role":"Member","status":"Pending","createdAt":"2026-12-27T06:00:00+00:00","lastLoginAt":null,"statusChangedAt":null,"statusChangedBy":null,"isSelf":false,"managedByConfig":false,"actions":["approve","reject","delete"]}]"#

    static let orderDetail = #"{"order":{"orderId":"o1","number":1042,"currency":"USD","subtotalMinor":5800,"discountMinor":0,"discounts":[],"shippingMinor":0,"taxMinor":0,"totalMinor":5800,"refundedMinor":0,"payment":"Paid","fulfillment":"FulfillmentPending","status":"Open","customerEmail":"buyer@example.com","shipTo":{"name":"Dana Levi","line1":"1 Main St","line2":null,"city":"Tel Aviv","region":null,"postalCode":"61000","countryCode":"IL","phone":null},"lines":[{"productId":"p1","title":"Speckled planter","imageUrl":null,"quantity":2,"unitPriceMinor":2900,"lineTotalMinor":5800}],"paymentProvider":"simulated","simulatedPayment":true,"isTest":true,"carrier":null,"trackingNumber":null,"createdAt":"2026-12-27T07:00:00+00:00"},"storeId":"s3","storeName":"Kiln","testScenario":null,"costs":[],"purchase":{"id":"sp1","supplier":"simulated","simulated":true,"status":"RequiresApproval","expectedCostMinor":2340,"actualCostMinor":null,"authorizedMaxMinor":null,"externalOrderId":null,"decisionReason":"Above your per-order limit","authorizedBy":null,"lastError":null,"submitAttempts":0},"refunds":[],"timeline":[{"lifecycle":"payment","from":"PaymentPending","to":"Paid","actor":"system","reason":"Simulated payment succeeded","at":"2026-12-27T07:00:01+00:00"}],"economics":{"revenueMinor":5800,"refundedMinor":0,"supplierCostMinor":2340,"supplierCostActual":false,"paymentFeeMinor":198,"paymentFeeEstimated":true,"profitMinor":3262,"note":"Test order: no money moved."},"actions":{"canApprovePurchase":true,"approveLabel":"Approve supplier purchase","canCancel":true,"canRefund":true,"refundableMinor":5800,"canSimulateShipment":false,"canSimulateDelivery":false,"canClose":false}}"#
}
