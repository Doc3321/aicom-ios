import Foundation

/// Reads the API's timestamps: ISO 8601 with an offset or `Z`, with 0 to 7 fractional digits
/// (`2026-12-27T08:57:59.1234567+00:00`). ISO8601DateFormatter takes at most 3 digits, so the fraction is cut first.
public enum AicomDate {
    public static func parse(_ text: String?) -> Date? {
        guard var s = text?.trimmingCharacters(in: .whitespaces), !s.isEmpty else { return nil }
        var fraction = 0.0
        if let dot = s.firstIndex(of: "."), let timeStart = s.firstIndex(of: "T"), dot > timeStart {
            let digitsEnd = s[s.index(after: dot)...].firstIndex { !$0.isNumber } ?? s.endIndex
            fraction = Double("0" + s[dot..<digitsEnd]) ?? 0
            s.removeSubrange(dot..<digitsEnd)
        }
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        guard let whole = f.date(from: s) else { return nil }
        return whole.addingTimeInterval(fraction)
    }

    /// "just now", "5 min ago", "3 hr ago", "2 days ago", like the web app's timeAgo.
    public static func ago(_ text: String?, now: Date = Date()) -> String {
        guard let date = parse(text) else { return "" }
        let seconds = now.timeIntervalSince(date)
        let abs = Swift.abs(seconds)
        if abs < 45 { return "just now" }
        let (value, unit): (Int, String) =
            abs < 3600 ? (Int((abs / 60).rounded()), "min")
            : abs < 86400 ? (Int((abs / 3600).rounded()), "hr")
            : (Int((abs / 86400).rounded()), "day")
        let plural = unit == "day" && value != 1 ? "days" : unit
        return seconds >= 0 ? "\(value) \(plural) ago" : "in \(value) \(plural)"
    }
}

public enum Money {
    /// Minor units to a currency string, exactly like the web app's formatMoney: en-US, amount = minor / 100 for every currency.
    public static func format(_ minor: Int64, _ currency: String) -> String {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "en_US")
        f.numberStyle = .currency
        f.currencyCode = currency
        return f.string(from: NSNumber(value: Double(minor) / 100)) ?? "\(currency) \(Double(minor) / 100)"
    }

    public static func microUsd(_ micro: Int64) -> String {
        let usd = Double(micro) / 1_000_000
        let f = NumberFormatter()
        f.numberStyle = .currency
        f.currencyCode = "USD"
        f.locale = Locale(identifier: "en_US")
        f.minimumFractionDigits = usd > 0 && usd < 0.01 ? 4 : 2
        f.maximumFractionDigits = f.minimumFractionDigits
        return f.string(from: NSNumber(value: usd)) ?? "$\(usd)"
    }

    public static func percent(bps: Int?) -> String {
        guard let bps else { return "–" }
        return "\(Int((Double(bps) / 100).rounded()))%"
    }

    /// Parses what the owner types for a refund ("12", "12.5", "12,50") into minor units. Nil for anything else.
    public static func minor(from text: String) -> Int64? {
        let t = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        guard !t.isEmpty, t.allSatisfy({ $0.isNumber || $0 == "." }), t.filter({ $0 == "." }).count <= 1 else { return nil }
        let parts = t.split(separator: ".", omittingEmptySubsequences: false)
        guard let whole = Int64(parts[0].isEmpty ? "0" : String(parts[0])) else { return nil }
        var cents: Int64 = 0
        if parts.count == 2 {
            let frac = String(parts[1])
            guard frac.count <= 2 else { return nil }
            cents = Int64(frac.padding(toLength: 2, withPad: "0", startingAt: 0)) ?? 0
        }
        return whole * 100 + cents
    }
}

/// Colour role of a status badge. The app maps these to the design system; the web app uses the same split.
public enum Tone: String, Sendable {
    case neutral, accent, success, warning, danger, info
}

public enum Labels {
    public static func store(_ s: StoreStatus) -> String {
        switch s {
        case .draft: return "Draft"
        case .onboarding: return "Shaping the idea"
        case .researching: return "Researching"
        case .productsRecommended: return "Products ready to review"
        case .productsApproved: return "Products approved"
        case .importing: return "Importing products"
        case .generatingContent: return "Writing content"
        case .buildingStorefront: return "Designing storefront"
        case .previewReady: return "Preview ready"
        case .awaitingApproval: return "Awaiting your approval"
        case .financialSetup: return "Payment setup"
        case .domainSetup: return "Domain setup"
        case .verifying: return "Verifying launch"
        case .readyToLaunch: return "Ready to launch"
        case .live: return "Live"
        case .paused: return "Paused"
        case .failed: return "Needs attention"
        case .recoveryRequired: return "Recovery required"
        case .cancelled: return "Cancelled"
        case .unknown: return "Unknown"
        }
    }

    public static func storeTone(_ s: StoreStatus) -> Tone {
        switch s {
        case .live, .readyToLaunch: return .success
        case .failed, .recoveryRequired: return .danger
        case .paused, .awaitingApproval, .productsRecommended, .previewReady: return .warning
        case .cancelled, .draft, .unknown: return .neutral
        case .researching, .importing, .generatingContent, .buildingStorefront, .verifying: return .accent
        default: return .info
        }
    }

    public static func job(_ s: String) -> String {
        [
            "Pending": "Queued", "Scheduled": "Scheduled", "Claimed": "Starting", "Running": "Running",
            "WaitingForDependency": "Waiting on dependency", "WaitingForUser": "Waiting for you", "RetryScheduled": "Retry scheduled",
            "Completed": "Completed", "Failed": "Failed", "Cancelled": "Cancelled", "DeadLettered": "Gave up",
        ][s] ?? s
    }

    public static func jobTone(_ s: String) -> Tone {
        switch s {
        case "Completed": return .success
        case "Failed", "DeadLettered": return .danger
        case "RetryScheduled", "WaitingForUser": return .warning
        case "Running", "Claimed": return .accent
        case "Cancelled", "Scheduled": return .neutral
        default: return .info
        }
    }

    public static func isActiveJob(_ s: String) -> Bool {
        ["Pending", "Claimed", "Running", "RetryScheduled", "WaitingForDependency", "WaitingForUser"].contains(s)
    }

    /// Job kinds as the owner reads them.
    public static func jobKind(_ kind: String) -> String {
        let known = [
            "store.research": "Market and product research", "store.build": "Store build (content, brand, design)",
            "store.redesign": "Storefront redesign", "storefront.conversion_review": "Conversion review",
            "storefront.visual_review": "Visual quality review", "creative.ads": "Ad variants",
            "creative.image_brief": "Product photo brief", "creative.image_generate": "Product photo generation",
            "creative.video_script": "Video script", "creative.design_concepts": "Print design concepts",
            "creative.design_generate": "Print design artwork", "growth.strategy": "Growth strategy",
            "growth.email_flows": "Email flows", "growth.email_copy": "Email campaign copy",
            "growth.email_campaign_send": "Email campaign sending", "apparel.collection_plan": "Clothing collection plan",
            "apparel.mockup": "Clothing mockup", "growth.launch_plan": "Ad campaign plan", "growth.draft": "Outreach draft",
            "growth.programs_reconcile": "Referral and affiliate reconciliation", "growth.support_draft": "Support reply draft",
            "integrations.meta_sync": "Meta ads sync", "integrations.meta_capi": "Meta conversion events",
            "integrations.meta_launch": "Meta campaign launch", "intelligence.daily_briefing": "Daily briefing",
            "intelligence.weekly_review": "Weekly review", "operator.turn": "AI Operator reply",
            "catalog.supplier_monitor": "Supplier price and stock check", "commerce.cart_recovery": "Abandoned-checkout email",
            "order.supplier_purchase": "Supplier purchase",
        ]
        if let k = known[kind] { return k }
        let words = kind.replacingOccurrences(of: ".", with: " ").replacingOccurrences(of: "_", with: " ")
        return words.prefix(1).uppercased() + words.dropFirst()
    }

    public static let payment: [String: String] = [
        "PaymentPending": "Awaiting payment", "Authorized": "Authorized", "Paid": "Paid", "PaymentFailed": "Payment failed",
        "RefundPending": "Refund pending", "PartiallyRefunded": "Partially refunded", "Refunded": "Refunded", "Disputed": "Disputed", "Voided": "Voided",
    ]

    public static let fulfillment: [String: String] = [
        "NotStarted": "Not started", "FulfillmentPending": "To fulfil", "SupplierOrdering": "Ordering from supplier",
        "SupplierConfirmed": "Supplier confirmed", "PartiallyFulfilled": "Partially shipped", "Shipped": "Shipped", "Delivered": "Delivered",
        "ReturnRequested": "Return requested", "Returned": "Returned", "Cancelled": "Cancelled",
    ]

    public static let order: [String: String] = [
        "Created": "Created", "OnHold": "On hold", "Open": "Open", "CancellationRequested": "Cancelling", "Cancelled": "Cancelled", "Closed": "Closed",
    ]

    public static let purchase: [String: String] = [
        "NotRequested": "Not requested", "RequiresApproval": "Needs your approval", "Authorized": "Approved, queued",
        "Submitting": "Sending to supplier", "SubmissionUnknown": "Checking with supplier", "Accepted": "Accepted by supplier",
        "Rejected": "Rejected", "OutOfStock": "Out of stock", "PriceChanged": "Price changed", "Fulfilled": "Shipped by supplier", "Cancelled": "Cancelled",
    ]

    public static func paymentTone(_ s: String) -> Tone {
        switch s {
        case "Paid": return .success
        case "PaymentFailed", "Disputed": return .danger
        case "RefundPending", "PaymentPending": return .warning
        case "Refunded", "PartiallyRefunded", "Voided": return .neutral
        default: return .info
        }
    }

    public static func fulfillmentTone(_ s: String) -> Tone {
        switch s {
        case "Delivered": return .success
        case "Shipped": return .info
        case "SupplierOrdering", "SupplierConfirmed": return .accent
        case "FulfillmentPending", "ReturnRequested": return .warning
        default: return .neutral
        }
    }

    public static func capabilityTone(_ state: String) -> Tone {
        switch state {
        case "implemented": return .success
        case "simulated": return .warning
        default: return .neutral
        }
    }

    public static func capability(_ state: String) -> String {
        switch state {
        case "implemented": return "Working"
        case "simulated": return "Simulated"
        case "unavailable": return "Not available"
        default: return state.prefix(1).uppercased() + state.dropFirst()
        }
    }

    public static func launchCheck(_ outcome: LaunchOutcome) -> String {
        switch outcome {
        case .passed: return "Passed"
        case .failed: return "Not yet"
        case .notImplemented: return "Not built yet"
        case .unknown: return "Unknown"
        }
    }
}
