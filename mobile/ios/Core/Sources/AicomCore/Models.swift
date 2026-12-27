import Foundation

// Mirrors of the AICOM API contracts. Sources of truth: backend/src/Aicom.Api/Endpoints and web/src/lib/types.ts.
// Dates stay strings (ASP.NET writes DateTimeOffset with up to 7 fractional digits); `AicomDate.parse` reads them.
// Optional fields are optional here too, and status values decode leniently so a new server value never breaks a screen.

// MARK: - Account

public struct Me: Codable, Equatable, Sendable {
    public var id: String
    public var email: String
    public var displayName: String
    public var role: String
    public var status: String
    public var isAdmin: Bool { role == "Admin" }

    public init(id: String, email: String, displayName: String, role: String, status: String) {
        self.id = id; self.email = email; self.displayName = displayName; self.role = role; self.status = status
    }
}

public struct AdminUser: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var email: String
    public var displayName: String
    public var role: String
    public var status: String
    public var createdAt: String
    public var isSelf: Bool?
    public var actions: [String]?
}

// MARK: - Stores

/// The store lifecycle (backend/src/Aicom.Domain/Stores/StoreStatus.cs). Decodes the name or the ordinal: most endpoints write
/// the name, but `OnboardingState.status` is the raw enum and the API has no global string-enum converter.
public enum StoreStatus: String, Codable, Sendable, CaseIterable {
    case draft = "Draft", onboarding = "Onboarding", researching = "Researching", productsRecommended = "ProductsRecommended"
    case productsApproved = "ProductsApproved", importing = "Importing", generatingContent = "GeneratingContent"
    case buildingStorefront = "BuildingStorefront", previewReady = "PreviewReady", awaitingApproval = "AwaitingApproval"
    case financialSetup = "FinancialSetup", domainSetup = "DomainSetup", verifying = "Verifying", readyToLaunch = "ReadyToLaunch"
    case live = "Live", paused = "Paused", failed = "Failed", recoveryRequired = "RecoveryRequired", cancelled = "Cancelled"
    case unknown = "Unknown"

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let name = try? c.decode(String.self) {
            self = StoreStatus(rawValue: name) ?? .unknown
        } else if let ordinal = try? c.decode(Int.self) {
            let ordered = StoreStatus.allCases.filter { $0 != .unknown }
            self = ordered.indices.contains(ordinal) ? ordered[ordinal] : .unknown
        } else {
            self = .unknown
        }
    }
}

public struct StoreSummary: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var slug: String
    public var name: String?
    public var status: StoreStatus
    public var resumeStatus: StoreStatus?
    public var updatedAt: String
    public var version: Int
    public var displayName: String { name?.isEmpty == false ? name! : "Untitled store" }
}

public struct StoreBrief: Codable, Equatable, Sendable {
    public var businessIdea: String?
    public var category: String?
    public var providedName: String?
    public var designNotes: String?
    public var targetAudience: String?
    public var productLinks: [String]?
    public var nameDecided: Bool?
    public var designDecided: Bool?
    public var productsDecided: Bool?
}

public struct JobSummary: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var kind: String
    public var status: String
    public var currentStep: String?
    public var attempt: Int
    public var maxAttempts: Int
    public var lastError: String?
    public var createdAt: String
    public var updatedAt: String
}

public struct ResearchResult: Codable, Equatable, Sendable {
    public var recommendationCount: Int?
    public var theme: String?
    public var nameSuggestions: [String]?
    public var simulated: Bool?
    public var provider: String?
}

public struct StoreDetail: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var slug: String
    public var name: String?
    public var status: StoreStatus
    public var resumeStatus: StoreStatus?
    public var statusChangedAt: String
    public var brief: StoreBrief
    public var version: Int
    public var researchJob: JobSummary?
    public var researchResult: ResearchResult?
    public var recommendationCount: Int
    public var allowedNext: [StoreStatus]?
    public var displayName: String { name?.isEmpty == false ? name! : "Untitled store" }
}

public struct ConversationMessage: Codable, Equatable, Sendable, Identifiable {
    public var id: Int64
    public var role: String
    public var content: String
    public var createdAt: String
    public var fromAssistant: Bool { role == "assistant" }
}

public struct OnboardingState: Codable, Equatable, Sendable {
    public var storeId: String
    public var status: StoreStatus
    public var messages: [ConversationMessage]
    public var openTopic: String?
    public var placeholder: String?
    public var skipLabel: String?
    public var suggestions: [String]
    public var canChat: Bool
    public var readyForResearch: Bool
}

public struct Recommendation: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var title: String
    public var supplierName: String
    public var sourceUrl: String?
    public var imageUrl: String?
    public var category: String?
    public var currency: String
    public var supplierCostMinor: Int64
    public var shippingCostMinor: Int64?
    public var suggestedPriceMinor: Int64
    public var marginBasisPoints: Int?
    public var rating: Double?
    public var reviewCount: Int?
    public var shippingDaysMin: Int?
    public var shippingDaysMax: Int?
    public var score: Int
    public var rationale: String
    public var risks: [String]
    /// "Simulated" | "SupplierApi" | "OperatorLink" | "AiEstimate"
    public var source: String
    public var verified: Bool
    public var selected: Bool
    public var isSimulated: Bool { source == "Simulated" }
}

public struct StepState: Codable, Equatable, Sendable, Identifiable {
    public var key: String
    public var title: String
    /// pending | running | done | retrying | failed | cancelled
    public var state: String
    public var id: String { key }
}

public struct ActivityEvent: Codable, Equatable, Sendable, Identifiable {
    public var id: Int64
    public var type: String
    public var step: String?
    public var message: String
    public var occurredAt: String
}

public struct ActivityResponse: Codable, Equatable, Sendable {
    public var job: JobSummary?
    public var steps: [StepState]
    public var events: [ActivityEvent]
    public var cursor: Int64
}

/// LaunchCheckOutcome. The API writes it as the enum ordinal (0, 1, 2) because it has no global string-enum converter;
/// names are read too, in case the server adds one.
public enum LaunchOutcome: String, Codable, Sendable, CaseIterable {
    case passed = "Passed", failed = "Failed", notImplemented = "NotImplemented", unknown = "Unknown"

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let name = try? c.decode(String.self) { self = LaunchOutcome(rawValue: name) ?? .unknown }
        else if let ordinal = try? c.decode(Int.self) {
            let ordered: [LaunchOutcome] = [.passed, .failed, .notImplemented]
            self = ordered.indices.contains(ordinal) ? ordered[ordinal] : .unknown
        }
        else { self = .unknown }
    }
}

public struct LaunchCheck: Codable, Equatable, Sendable, Identifiable {
    public var key: String
    public var title: String
    public var critical: Bool
    public var outcome: LaunchOutcome
    public var detail: String
    public var id: String { key }
}

public struct LaunchReadiness: Codable, Equatable, Sendable {
    public var allCriticalPassed: Bool
    public var checks: [LaunchCheck]
}

public struct StorefrontSummary: Codable, Equatable, Sendable {
    public var version: Int
    public var editable: Bool
}

public struct StorefrontEditResult: Codable, Equatable, Sendable {
    public var reply: String
    public var changed: Bool
}

/// `{ id, status }` answers of store transitions (cancel, approve products, approve storefront, reopen).
public struct StoreTransition: Codable, Equatable, Sendable {
    public var id: String
    public var status: StoreStatus
}

// MARK: - Products

public struct AdminProduct: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var title: String
    public var imageUrl: String?
    public var category: String?
    public var currency: String
    public var priceMinor: Int64
    public var costMinor: Int64
    public var shippingMinor: Int64?
    public var marginBps: Int
    public var soldOut: Bool
    public var stockCount: Int?
    public var supplierCheckedAt: String?
    public var supplier: String
    public var supplierSimulated: Bool
    public var position: Int
}

// MARK: - Jobs

public struct JobListItem: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var kind: String
    public var status: String
    public var storeId: String?
    public var storeName: String?
    public var currentStep: String?
    public var attempt: Int
    public var maxAttempts: Int
    public var lastError: String?
    public var cancelRequested: Bool
    public var createdAt: String
    public var updatedAt: String
    public var costMicroUsd: Int64
}

public struct UsageItem: Codable, Equatable, Sendable {
    public var task: String
    public var provider: String
    public var model: String
    public var costMicroUsd: Int64
    public var isEstimate: Bool
    public var succeeded: Bool
}

public struct JobDetail: Codable, Equatable, Sendable {
    public var job: JobListItem
    public var events: [ActivityEvent]
    public var usage: [UsageItem]
}

public struct JobCommandResult: Codable, Equatable, Sendable {
    public var result: String
}

// MARK: - Operations, notifications, settings

public struct EmergencyStopState: Codable, Equatable, Sendable {
    public var active: Bool
    public var reason: String?
    public var activatedAt: String?
    public var scope: String?
}

public struct CountByStatus: Codable, Equatable, Sendable {
    public var status: String
    public var count: Int
}

public struct OpsOverview: Codable, Equatable, Sendable {
    public struct AI: Codable, Equatable, Sendable {
        public var provider: String
        public var simulated: Bool
        public var frontierModel: String?
        public var spendTodayMicroUsd: Int64
        public var spendMonthMicroUsd: Int64
        public var spendIsEstimate: Bool?
    }
    public var emergencyStop: EmergencyStopState
    public var jobs: [CountByStatus]
    public var stores: [CountByStatus]
    public var unreadNotifications: Int
    public var ai: AI
}

public struct Capability: Codable, Equatable, Sendable, Identifiable {
    public var area: String
    public var name: String
    /// implemented | simulated | unavailable
    public var state: String
    public var detail: String
    public var id: String { area + "/" + name }
}

public struct NotificationItem: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var storeId: String?
    /// info | success | warning | critical
    public var severity: String
    public var title: String
    public var body: String
    public var link: String?
    public var createdAt: String
    public var readAt: String?
    public var isUnread: Bool { readAt == nil }
}

public struct CredentialStatus: Codable, Equatable, Sendable, Identifiable {
    public var provider: String
    public var displayName: String
    public var purpose: String
    public var connected: Bool
    public var source: String
    public var last4: String?
    public var id: String { provider }
}

// MARK: - Orders

public struct OrderListItem: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var storeId: String
    public var storeName: String
    public var number: Int
    public var customerEmail: String
    public var currency: String
    public var totalMinor: Int64
    public var status: String
    public var payment: String
    public var fulfillment: String
    public var purchase: String?
    public var needsAttention: Bool
    public var isTest: Bool
    public var itemCount: Int
    public var createdAt: String
}

public struct OrderPage: Codable, Equatable, Sendable {
    public var items: [OrderListItem]
    public var nextCursor: String?
}

public struct ShippingAddress: Codable, Equatable, Sendable {
    public var name: String
    public var line1: String
    public var line2: String?
    public var city: String
    public var region: String?
    public var postalCode: String
    public var countryCode: String
}

public struct OrderLine: Codable, Equatable, Sendable, Identifiable {
    public var productId: String
    public var title: String
    public var imageUrl: String?
    public var quantity: Int
    public var unitPriceMinor: Int64
    public var lineTotalMinor: Int64
    public var id: String { productId }
}

public struct CheckoutView: Codable, Equatable, Sendable {
    public var orderId: String
    public var number: Int
    public var currency: String
    public var subtotalMinor: Int64
    public var discountMinor: Int64
    public var shippingMinor: Int64
    public var taxMinor: Int64
    public var totalMinor: Int64
    public var refundedMinor: Int64
    public var payment: String
    public var fulfillment: String
    public var status: String
    public var customerEmail: String
    public var shipTo: ShippingAddress
    public var lines: [OrderLine]
    public var paymentProvider: String
    public var simulatedPayment: Bool
    public var isTest: Bool
    public var carrier: String?
    public var trackingNumber: String?
    public var createdAt: String
}

public struct OrderDetail: Codable, Equatable, Sendable {
    public struct Purchase: Codable, Equatable, Sendable {
        public var supplier: String
        public var simulated: Bool
        public var status: String
        public var expectedCostMinor: Int64
        public var actualCostMinor: Int64?
        public var decisionReason: String?
        public var lastError: String?
    }
    public struct Refund: Codable, Equatable, Sendable, Identifiable {
        public var id: String
        public var amountMinor: Int64
        public var status: String
        public var reason: String
        public var createdAt: String
    }
    public struct Transition: Codable, Equatable, Sendable {
        public var lifecycle: String
        public var from: String
        public var to: String
        public var actor: String
        public var reason: String
        public var at: String
    }
    public struct Economics: Codable, Equatable, Sendable {
        public var revenueMinor: Int64
        public var refundedMinor: Int64
        public var supplierCostMinor: Int64
        public var supplierCostActual: Bool
        public var paymentFeeMinor: Int64
        public var paymentFeeEstimated: Bool
        public var profitMinor: Int64
        public var note: String
    }
    public struct Actions: Codable, Equatable, Sendable {
        public var canApprovePurchase: Bool
        public var approveLabel: String?
        public var canCancel: Bool
        public var canRefund: Bool
        public var refundableMinor: Int64
        public var canSimulateShipment: Bool
        public var canSimulateDelivery: Bool
        public var canClose: Bool
    }
    public var order: CheckoutView
    public var storeId: String
    public var storeName: String
    public var purchase: Purchase?
    public var refunds: [Refund]
    public var timeline: [Transition]
    public var economics: Economics
    public var actions: Actions
}

// MARK: - Operator (AI actions that wait for the owner)

public struct OperatorAction: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var type: String
    public var summary: String
    public var reason: String
    /// PendingApproval | Executed | Rejected | Failed | Denied
    public var status: String
    public var outcome: String?
    public var createdAt: String
    public var isPending: Bool { status == "PendingApproval" }
}

public struct OperatorMessage: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var role: String
    public var text: String?
    public var status: String
    public var simulated: Bool
    public var actions: [OperatorAction]
    public var createdAt: String
}

/// Lets a call ignore an answer it doesn't read (any JSON, or none).
public struct Ignored: Decodable, Sendable {
    public init() {}
    public init(from decoder: Decoder) throws {}
}
