import Foundation

/// Everything waiting for the owner's decision, gathered from the endpoints that exist.
/// The API has no single approvals inbox (see mobile/ios/README.md, "API gaps"), so this asks each source:
///  - stores waiting for product approval (ProductsRecommended) or storefront approval (PreviewReady / AwaitingApproval),
///  - stores whose approved products are ready to build (ProductsApproved),
///  - orders whose supplier purchase needs approval or attention (`GET /orders?filter=attention`),
///  - AI Operator actions waiting for approval (`GET /stores/{id}/operator/messages`, status PendingApproval),
///  - account requests, for admins (`GET /admin/users?status=Pending`).
public enum ApprovalItem: Equatable, Sendable, Identifiable {
    case products(StoreSummary)
    case build(StoreSummary)
    case storefront(StoreSummary)
    case purchase(OrderListItem)
    case operatorAction(store: StoreSummary, action: OperatorAction)
    case account(AdminUser)

    public var id: String {
        switch self {
        case .products(let s): return "products:" + s.id
        case .build(let s): return "build:" + s.id
        case .storefront(let s): return "storefront:" + s.id
        case .purchase(let o): return "purchase:" + o.id
        case .operatorAction(_, let a): return "operator:" + a.id
        case .account(let u): return "account:" + u.id
        }
    }

    public var title: String {
        switch self {
        case .products(let s): return "Approve products for \(s.displayName)"
        case .build(let s): return "Build \(s.displayName)"
        case .storefront(let s): return "Approve the storefront of \(s.displayName)"
        case .purchase(let o): return "Order #\(o.number) at \(o.storeName)"
        case .operatorAction(_, let a): return a.summary
        case .account(let u): return "Account request from \(u.displayName)"
        }
    }

    public var detail: String {
        switch self {
        case .products: return "Research is done. Pick the products to sell."
        case .build: return "Products are approved. Start the build when you're ready."
        case .storefront: return "Preview the store, ask for changes or approve it."
        case .purchase(let o):
            let state = o.purchase.flatMap { Labels.purchase[$0] } ?? Labels.order[o.status] ?? o.status
            return o.isTest ? "\(state). Test order." : state
        case .operatorAction(let s, let a): return "\(s.displayName): \(a.reason)"
        case .account(let u): return u.email
        }
    }

    /// Group order on the screen: money first, then store decisions, then accounts.
    var rank: Int {
        switch self {
        case .purchase: return 0
        case .operatorAction: return 1
        case .storefront: return 2
        case .products: return 3
        case .build: return 4
        case .account: return 5
        }
    }
}

public struct ApprovalsResult: Equatable, Sendable {
    public var items: [ApprovalItem]
    /// Sources that failed to load, named for the owner. The rest still show.
    public var problems: [String]
}

public enum ApprovalsLoader {
    /// Operator conversations are fetched per store; this bounds the calls one refresh makes.
    public static let maxOperatorStores = 10

    public static func load(api: API, isAdmin: Bool) async -> ApprovalsResult {
        var items: [ApprovalItem] = []
        var problems: [String] = []

        var stores: [StoreSummary] = []
        do {
            stores = try await api.stores()
            for s in stores {
                switch s.status {
                case .productsRecommended: items.append(.products(s))
                case .productsApproved: items.append(.build(s))
                case .previewReady, .awaitingApproval: items.append(.storefront(s))
                default: break
                }
            }
        } catch {
            problems.append("Stores")
        }

        do {
            let page = try await api.orders(filter: "attention")
            items += page.items.filter(\.needsAttention).map(ApprovalItem.purchase)
        } catch {
            problems.append("Orders")
        }

        // The Operator answers for stores that have a storefront; earlier stores have nothing for it to change.
        let operatorStores = stores.filter { $0.status.hasStorefront }.prefix(maxOperatorStores)
        var operatorFailed = false
        for s in operatorStores {
            do {
                let messages = try await api.operatorMessages(s.id)
                for m in messages { for a in m.actions where a.isPending { items.append(.operatorAction(store: s, action: a)) } }
            } catch {
                operatorFailed = true
            }
        }
        if operatorFailed { problems.append("AI Operator") }

        if isAdmin {
            do {
                items += try await api.adminUsers(status: "Pending").map(ApprovalItem.account)
            } catch {
                problems.append("Account requests")
            }
        }

        let sorted = items.enumerated().sorted { a, b in
            a.element.rank != b.element.rank ? a.element.rank < b.element.rank : a.offset < b.offset
        }.map(\.element)
        return ApprovalsResult(items: sorted, problems: problems)
    }
}
