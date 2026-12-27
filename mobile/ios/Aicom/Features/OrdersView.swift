import SwiftUI
import AicomCore

struct OrdersView: View {
    @State private var model: OrdersModel
    let storeName: String?

    init(api: API, storeId: String? = nil, storeName: String? = nil) {
        _model = State(initialValue: OrdersModel(api: api, storeId: storeId))
        self.storeName = storeName
    }

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: Theme.s5) {
                    TwoTone(lead: "Orders.", turn: storeName ?? "Every store.")
                    Picker("Show", selection: $model.filter) {
                        ForEach(OrdersModel.Filter.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("orderFilter")
                    SimulatedNote(text: "Payments use a simulated provider and supplier purchasing is simulated. No real money moves.")
                    ErrorText(text: model.error)
                }
                .listRowBackground(Theme.ground)
                .listRowSeparator(.hidden)
            }
            if model.loaded && model.orders.isEmpty && model.error == nil {
                Section {
                    EmptyMessage(title: "No orders here.", detail: "Orders placed in a store preview show up here, marked as test orders.")
                }
                .listRowBackground(Theme.ground)
            }
            Section {
                ForEach(model.orders) { order in
                    NavigationLink(value: Route.order(order.id)) { OrderRow(order: order) }
                        .row()
                        .accessibilityIdentifier("order-\(order.number)")
                }
                if model.nextCursor != nil {
                    Button("Show more") { Task { await model.loadMore() } }
                        .buttonStyle(.quietSmall)
                        .listRowBackground(Theme.ground)
                }
            }
        }
        .listStyle(.insetGrouped)
        .screen()
        .navigationTitle(storeName == nil ? "Orders" : "Store orders")
        .navigationBarTitleDisplayMode(storeName == nil ? .automatic : .inline)
        .refreshable { await model.load() }
        .task { await model.load() }
        .onChange(of: model.filter) { Task { await model.load() } }
    }
}

struct OrderRow: View {
    let order: OrderListItem

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.s1) {
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: "#\(order.number)").font(Theme.bodyStrong()).foregroundStyle(Theme.text)
                Text(order.storeName).font(Theme.small()).foregroundStyle(Theme.subtle).lineLimit(1)
                Spacer()
                Text(Money.format(order.totalMinor, order.currency)).font(Theme.bodyStrong()).foregroundStyle(Theme.text)
            }
            HStack(spacing: Theme.s2) {
                StatusChip(text: Labels.payment[order.payment] ?? order.payment, tone: Labels.paymentTone(order.payment))
                StatusChip(text: Labels.fulfillment[order.fulfillment] ?? order.fulfillment, tone: Labels.fulfillmentTone(order.fulfillment))
                if order.needsAttention { StatusChip(text: "Needs you", tone: .warning) }
                if order.isTest { StatusChip(text: "Test", tone: .neutral) }
            }
            Text("\(order.customerEmail) · \(AicomDate.ago(order.createdAt))").font(Theme.small()).foregroundStyle(Theme.subtle).lineLimit(1)
        }
        .padding(.vertical, Theme.s2)
    }
}

struct OrderDetailView: View {
    @State private var model: OrderModel
    @State private var showRefund = false
    @State private var showCancel = false
    @State private var refundAmount = ""
    @State private var refundReason = ""
    @State private var cancelReason = ""

    init(model: OrderModel) { _model = State(initialValue: model) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.s5) {
                if let d = model.detail {
                    content(d)
                } else if let error = model.error {
                    ErrorText(text: error).padding(.top, Theme.s8)
                } else {
                    ProgressView().tint(Theme.muted).frame(maxWidth: .infinity).padding(.top, Theme.s16)
                }
            }
            .padding(.horizontal, Theme.s6)
            .padding(.bottom, Theme.s16)
        }
        .refreshable { await model.load() }
        .background(Theme.ground.ignoresSafeArea())
        .navigationTitle(Text(verbatim: model.detail.map { "Order #\($0.order.number)" } ?? "Order"))
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.load() }
        .alert("Refund", isPresented: $showRefund) {
            TextField("Amount", text: $refundAmount).keyboardType(.decimalPad)
            TextField("Reason", text: $refundReason)
            Button("Refund") { Task { _ = await model.refund(amountText: refundAmount, reason: refundReason) } }
            Button("Cancel", role: .cancel) {}
        } message: {
            if let d = model.detail { Text("Up to \(Money.format(d.actions.refundableMinor, d.order.currency)). The payment is simulated: no money moves.") }
        }
        .alert("Cancel this order?", isPresented: $showCancel) {
            TextField("Reason", text: $cancelReason)
            Button("Cancel order", role: .destructive) { Task { await model.cancel(reason: cancelReason) } }
            Button("Keep it", role: .cancel) {}
        }
    }

    @ViewBuilder private func content(_ d: OrderDetail) -> some View {
        let o = d.order
        VStack(alignment: .leading, spacing: Theme.s2) {
            Text(d.storeName).font(Theme.small()).foregroundStyle(Theme.subtle)
            Text(Money.format(o.totalMinor, o.currency)).font(Theme.headline()).foregroundStyle(Theme.text)
            HStack(spacing: Theme.s2) {
                StatusChip(text: Labels.order[o.status] ?? o.status, tone: .info)
                StatusChip(text: Labels.payment[o.payment] ?? o.payment, tone: Labels.paymentTone(o.payment))
                StatusChip(text: Labels.fulfillment[o.fulfillment] ?? o.fulfillment, tone: Labels.fulfillmentTone(o.fulfillment))
            }
        }
        .padding(.top, Theme.s5)

        if o.isTest || o.simulatedPayment {
            SimulatedNote(text: o.isTest ? "Test order placed from the preview. No money moved." : "Paid through the simulated payment provider.")
        }
        ErrorText(text: model.error)

        if d.actions.canApprovePurchase {
            Tile {
                TwoTone(lead: "Supplier purchase.", turn: "Waiting for you.", size: 24)
                if let p = d.purchase {
                    Text("Expected cost \(Money.format(p.expectedCostMinor, o.currency)) from \(p.supplier).").font(Theme.body()).foregroundStyle(Theme.muted)
                    if let reason = p.decisionReason { Text(reason).font(Theme.small()).foregroundStyle(Theme.subtle) }
                    if p.simulated { SimulatedNote(text: "The supplier is simulated: approving buys nothing for real.") }
                }
                Button(d.actions.approveLabel ?? "Approve purchase") { Task { await model.approvePurchase() } }
                    .buttonStyle(.pill)
                    .disabled(model.busy)
                    .accessibilityIdentifier("approvePurchase")
            }
        }

        let quiet = [
            d.actions.canSimulateShipment ? "ship" : nil, d.actions.canSimulateDelivery ? "deliver" : nil,
            d.actions.canRefund ? "refund" : nil, d.actions.canClose ? "close" : nil, d.actions.canCancel ? "cancel" : nil,
        ].compactMap { $0 }
        if !quiet.isEmpty {
            VStack(alignment: .leading, spacing: Theme.s2) {
                if d.actions.canSimulateShipment || d.actions.canSimulateDelivery {
                    HStack(spacing: Theme.s2) {
                        if d.actions.canSimulateShipment {
                            Button("Simulate shipment") { Task { await model.simulateShipment() } }.buttonStyle(.quietSmall)
                        }
                        if d.actions.canSimulateDelivery {
                            Button("Simulate delivery") { Task { await model.simulateDelivery() } }.buttonStyle(.quietSmall)
                        }
                    }
                    Text("Simulated supplier: these move the test order along. Nothing ships.").font(Theme.label()).foregroundStyle(Theme.subtle)
                }
                HStack(spacing: Theme.s2) {
                    if d.actions.canRefund {
                        Button("Refund") { refundAmount = ""; refundReason = ""; showRefund = true }.buttonStyle(.quietSmall)
                    }
                    if d.actions.canClose {
                        Button("Close order") { Task { await model.close() } }.buttonStyle(.quietSmall)
                    }
                    if d.actions.canCancel {
                        Button("Cancel order") { cancelReason = ""; showCancel = true }.buttonStyle(QuietButtonStyle(small: true, destructive: true))
                    }
                }
            }
            .disabled(model.busy)
        }

        SectionTitle(text: "Items")
        VStack(spacing: Theme.s3) {
            ForEach(o.lines) { line in
                HStack(spacing: Theme.s3) {
                    ProductImage(url: line.imageUrl, size: 44)
                    VStack(alignment: .leading) {
                        Text(line.title).font(Theme.body()).foregroundStyle(Theme.text)
                        Text("\(line.quantity) × \(Money.format(line.unitPriceMinor, o.currency))").font(Theme.small()).foregroundStyle(Theme.subtle)
                    }
                    Spacer()
                    Text(Money.format(line.lineTotalMinor, o.currency)).font(Theme.body()).foregroundStyle(Theme.text)
                }
            }
        }

        SectionTitle(text: "Money")
        Tile {
            KeyValueRow(key: "Revenue", value: Money.format(d.economics.revenueMinor, o.currency))
            if d.economics.refundedMinor > 0 { KeyValueRow(key: "Refunded", value: Money.format(d.economics.refundedMinor, o.currency)) }
            KeyValueRow(key: d.economics.supplierCostActual ? "Supplier cost" : "Supplier cost (expected)", value: Money.format(d.economics.supplierCostMinor, o.currency))
            KeyValueRow(key: d.economics.paymentFeeEstimated ? "Payment fee (estimate)" : "Payment fee", value: Money.format(d.economics.paymentFeeMinor, o.currency))
            KeyValueRow(key: "Profit", value: Money.format(d.economics.profitMinor, o.currency), strong: true)
            Text(d.economics.note).font(Theme.small()).foregroundStyle(Theme.subtle).fixedSize(horizontal: false, vertical: true)
        }

        SectionTitle(text: "Customer")
        Tile {
            Text(o.customerEmail).font(Theme.body()).foregroundStyle(Theme.text)
            Text([o.shipTo.name, o.shipTo.line1, o.shipTo.line2, "\(o.shipTo.postalCode) \(o.shipTo.city)", o.shipTo.countryCode]
                .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "\n"))
                .font(Theme.small()).foregroundStyle(Theme.muted)
            if let carrier = o.carrier, let tracking = o.trackingNumber {
                Text("\(carrier) · \(tracking)").font(Theme.small()).foregroundStyle(Theme.muted)
            }
        }

        if !d.timeline.isEmpty {
            SectionTitle(text: "History")
            VStack(alignment: .leading, spacing: Theme.s3) {
                ForEach(Array(d.timeline.enumerated()), id: \.offset) { _, t in
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(t.lifecycle.replacingOccurrences(of: "_", with: " ").capitalizedFirst): \(t.from) to \(t.to)")
                            .font(Theme.body()).foregroundStyle(Theme.text)
                        Text("\(t.reason) · \(AicomDate.ago(t.at))").font(Theme.small()).foregroundStyle(Theme.subtle)
                    }
                }
            }
        }
    }
}

extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
