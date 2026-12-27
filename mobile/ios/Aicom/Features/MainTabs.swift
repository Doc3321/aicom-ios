import SwiftUI
import AicomCore

/// Five tabs: what the owner checks on a phone. Store creation, preview and products live under Stores.
struct MainTabs: View {
    let me: Me
    let api: API
    @State private var notifications: NotificationsModel
    @State private var tab = 0
    @Environment(\.scenePhase) private var phase

    init(me: Me, api: API) {
        self.me = me
        self.api = api
        _notifications = State(initialValue: NotificationsModel(api: api))
    }

    var body: some View {
        TabView(selection: $tab) {
            StoresTab(api: api)
                .tabItem { Label("Stores", systemImage: "storefront") }
                .tag(0)
            NavigationStack { ApprovalsView(api: api, isAdmin: me.isAdmin).aicomDestinations(api: api) }
                .tabItem { Label("Approvals", systemImage: "checkmark.seal") }
                .tag(1)
            NavigationStack { OrdersView(api: api).aicomDestinations(api: api) }
                .tabItem { Label("Orders", systemImage: "shippingbox") }
                .tag(2)
            NavigationStack { NotificationsView(model: notifications).aicomDestinations(api: api) }
                .tabItem { Label("Inbox", systemImage: "bell") }
                .badge(notifications.unread)
                .tag(3)
            NavigationStack { SettingsView(api: api, me: me).aicomDestinations(api: api) }
                .tabItem { Label("Settings", systemImage: "gearshape") }
                .tag(4)
        }
        .task { await notifications.load() }
        .onChange(of: phase) { if phase == .active { Task { await notifications.load() } } }
    }
}

/// Destinations pushed from any tab.
enum Route: Hashable {
    case store(String)
    case order(String)
    case products(storeId: String, name: String)
    case storeOrders(storeId: String, name: String)
    case preview(storeId: String, name: String)
    case jobs
    case job(String)
}

extension View {
    func aicomDestinations(api: API) -> some View {
        navigationDestination(for: Route.self) { route in
            switch route {
            case .store(let id): StoreView(model: StoreModel(id: id, api: api), api: api)
            case .order(let id): OrderDetailView(model: OrderModel(id: id, api: api))
            case .products(let id, let name): ProductsView(model: ProductsModel(storeId: id, api: api), storeName: name)
            case .storeOrders(let id, let name): OrdersView(api: api, storeId: id, storeName: name)
            case .preview(let id, let name): PreviewView(url: api.previewURL(id), base: api.base, storeName: name)
            case .jobs: JobsView(model: JobsModel(api: api))
            case .job(let id): JobDetailView(model: JobModel(id: id, api: api))
            }
        }
    }
}
