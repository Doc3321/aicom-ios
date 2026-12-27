import SwiftUI
import AicomCore

/// The store's imported catalog: price, margin, stock and supplier, with the sold-out switch the web app has.
struct ProductsView: View {
    @State private var model: ProductsModel
    let storeName: String

    init(model: ProductsModel, storeName: String) {
        _model = State(initialValue: model)
        self.storeName = storeName
    }

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: Theme.s3) {
                    TwoTone(lead: "Products.", turn: storeName)
                    if model.anySimulated {
                        SimulatedNote(text: "Supplier prices and stock come from the simulated supplier. Nothing is bought from a real supplier.")
                    }
                    ErrorText(text: model.error)
                }
                .listRowBackground(Theme.ground)
                .listRowSeparator(.hidden)
            }
            if model.loaded && model.products.isEmpty && model.error == nil {
                Section {
                    EmptyMessage(title: "No products yet.", detail: "Products appear here once AICOM imports the ones you approved.")
                }
                .listRowBackground(Theme.ground)
            }
            Section {
                ForEach(model.products) { p in
                    ProductRow(product: p) { soldOut in Task { await model.setSoldOut(p, soldOut) } }
                        .row()
                }
            }
        }
        .listStyle(.insetGrouped)
        .screen()
        .navigationTitle("Products")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await model.load() }
        .task { await model.load() }
    }
}

struct ProductRow: View {
    let product: AdminProduct
    let setSoldOut: (Bool) -> Void

    var body: some View {
        HStack(alignment: .top, spacing: Theme.s3) {
            ProductImage(url: product.imageUrl, size: 56)
            VStack(alignment: .leading, spacing: Theme.s1) {
                Text(product.title).font(Theme.bodyStrong()).foregroundStyle(Theme.text)
                Text("\(Money.format(product.priceMinor, product.currency)) · margin \(Money.percent(bps: product.marginBps))")
                    .font(Theme.small()).foregroundStyle(Theme.muted)
                Text(stockLine).font(Theme.small()).foregroundStyle(Theme.subtle)
                if product.imageUrl == nil {
                    Text("No supplier photo yet").font(Theme.small()).foregroundStyle(Theme.warning)
                }
                Toggle(isOn: Binding(get: { !product.soldOut }, set: { setSoldOut(!$0) })) {
                    Text(product.soldOut ? "Sold out" : "For sale").font(Theme.small()).foregroundStyle(Theme.muted)
                }
                .tint(Theme.accent)
                .accessibilityIdentifier("forSale-\(product.id)")
            }
        }
        .padding(.vertical, Theme.s2)
    }

    private var stockLine: String {
        var parts = [product.supplier + (product.supplierSimulated ? " (simulated)" : "")]
        if let stock = product.stockCount { parts.append("\(stock) in stock") }
        if let checked = product.supplierCheckedAt { parts.append("checked \(AicomDate.ago(checked))") }
        return parts.joined(separator: " · ")
    }
}
