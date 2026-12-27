import SwiftUI
import AicomCore

/// Everything waiting for the owner, gathered from each source (the API has no single approvals inbox).
struct ApprovalsView: View {
    @State private var model: ApprovalsModel

    init(api: API, isAdmin: Bool) { _model = State(initialValue: ApprovalsModel(api: api, isAdmin: isAdmin)) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.s5) {
                TwoTone(lead: "Approvals.", turn: "Nothing happens without you.")
                    .padding(.top, Theme.s3)
                ErrorText(text: model.error)
                if !model.problems.isEmpty {
                    Text("Couldn't load: \(model.problems.joined(separator: ", ")). Pull to try again.")
                        .font(Theme.small()).foregroundStyle(Theme.warning)
                }
                if !model.loaded {
                    ProgressView().tint(Theme.muted).frame(maxWidth: .infinity).padding(.top, Theme.s10)
                } else if model.items.isEmpty && model.problems.isEmpty {
                    EmptyMessage(title: "All clear.", detail: "Product picks, storefront approvals, supplier purchases and AI Operator actions show up here.")
                }
                ForEach(model.items) { item in
                    ApprovalCard(item: item, working: model.working.contains(item.id), model: model)
                }
            }
            .padding(.horizontal, Theme.s6)
            .padding(.bottom, Theme.s16)
        }
        .background(Theme.ground.ignoresSafeArea())
        .navigationTitle("Approvals")
        .refreshable { await model.load() }
        .task { await model.load() }
    }
}

struct ApprovalCard: View {
    let item: ApprovalItem
    let working: Bool
    let model: ApprovalsModel

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.s3) {
            StatusChip(text: kind, tone: .warning)
            Text(item.title).font(Theme.bodyStrong()).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true)
            Text(item.detail).font(Theme.small()).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
            actions
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Theme.s6)
        .background(RoundedRectangle(cornerRadius: 28, style: .continuous).fill(Theme.surface))
        .disabled(working)
        .accessibilityIdentifier("approval-\(item.id)")
    }

    private var kind: String {
        switch item {
        case .products: return "Products"
        case .build: return "Build"
        case .storefront: return "Storefront"
        case .purchase: return "Supplier purchase"
        case .operatorAction: return "AI Operator"
        case .account: return "Account request"
        }
    }

    @ViewBuilder private var actions: some View {
        switch item {
        case .products(let s):
            // Picking products needs the list: open the store.
            NavigationLink("Review products", value: Route.store(s.id)).buttonStyle(.pillSmall)
        case .build(let s):
            HStack(spacing: Theme.s2) {
                Button("Build my store") { Task { await model.build(item) } }.buttonStyle(.pillSmall)
                NavigationLink("Open store", value: Route.store(s.id)).buttonStyle(.quietSmall)
            }
        case .storefront(let s):
            HStack(spacing: Theme.s2) {
                NavigationLink("Preview", value: Route.preview(storeId: s.id, name: s.displayName)).buttonStyle(.quietSmall)
                Button("Approve storefront") { Task { await model.approveStorefront(item) } }.buttonStyle(.pillSmall)
            }
        case .purchase(let o):
            HStack(spacing: Theme.s2) {
                if o.purchase == "RequiresApproval" {
                    Button("Approve purchase") { Task { await model.approvePurchase(item) } }.buttonStyle(.pillSmall)
                }
                NavigationLink("Open order", value: Route.order(o.id)).buttonStyle(.quietSmall)
            }
        case .operatorAction:
            HStack(spacing: Theme.s2) {
                Button("Approve") { Task { await model.decideAction(item, approve: true) } }.buttonStyle(.pillSmall)
                Button("Reject") { Task { await model.decideAction(item, approve: false) } }.buttonStyle(.quietSmall)
            }
        case .account:
            HStack(spacing: Theme.s2) {
                Button("Approve") { Task { await model.decideAccount(item, approve: true) } }.buttonStyle(.pillSmall)
                Button("Reject") { Task { await model.decideAccount(item, approve: false) } }.buttonStyle(QuietButtonStyle(small: true, destructive: true))
            }
        }
        if working { ProgressView().tint(Theme.muted) }
    }
}
