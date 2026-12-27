import SwiftUI
import AicomCore

/// The Stores tab owns its navigation path, so a new store opens right after it is created.
struct StoresTab: View {
    let api: API
    @State private var path = NavigationPath()

    var body: some View {
        NavigationStack(path: $path) {
            StoresView(api: api) { id in path.append(Route.store(id)) }
                .aicomDestinations(api: api)
        }
    }
}

struct StoresView: View {
    let api: API
    let open: (String) -> Void
    @State private var model: StoresModel
    @State private var aiSimulated = false
    @State private var showNew = false

    init(api: API, open: @escaping (String) -> Void) {
        self.api = api
        self.open = open
        _model = State(initialValue: StoresModel(api: api))
    }

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: Theme.s5) {
                    TwoTone(lead: "Your stores.", turn: "Built and run by AICOM.")
                    Button("Start a new store") { showNew = true }
                        .buttonStyle(.pill)
                        .accessibilityIdentifier("newStore")
                    if aiSimulated {
                        SimulatedNote(text: "No AI key is connected, so AI steps use a deterministic stand-in.")
                    }
                }
                .padding(.vertical, Theme.s3)
                .listRowBackground(Theme.ground)
                .listRowSeparator(.hidden)
            }

            if let error = model.error {
                Section { ErrorText(text: error) }.listRowBackground(Theme.ground)
            }

            if model.loaded && model.stores.isEmpty && model.error == nil {
                Section {
                    EmptyMessage(title: "No stores yet.", detail: "Describe what you want to sell. AICOM researches products, builds the brand and the storefront.")
                }
                .listRowBackground(Theme.ground)
            }

            Section {
                ForEach(model.stores) { store in
                    NavigationLink(value: Route.store(store.id)) {
                        StoreRow(store: store)
                    }
                    .row()
                    .accessibilityIdentifier("store-\(store.id)")
                }
            }
        }
        .listStyle(.insetGrouped)
        .screen()
        .navigationTitle("Stores")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink(value: Route.jobs) {
                    Label("AI activity", systemImage: "waveform.path.ecg")
                }
                .accessibilityIdentifier("jobs")
            }
        }
        .refreshable { await reload() }
        .task { await reload() }
        .sheet(isPresented: $showNew) {
            NewStoreSheet(creating: model.creating, error: model.error) {
                if let id = await model.create() {
                    showNew = false
                    open(id)
                }
            }
            .presentationDetents([.large])
        }
    }

    private func reload() async {
        await model.load()
        aiSimulated = (try? await api.overview())?.ai.simulated ?? false
    }
}

struct StoreRow: View {
    let store: StoreSummary

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.s1) {
            HStack(alignment: .firstTextBaseline) {
                Text(store.displayName).font(Theme.bodyStrong()).foregroundStyle(Theme.text).lineLimit(1)
                Spacer(minLength: Theme.s2)
                StatusChip(text: Labels.store(store.status), tone: Labels.storeTone(store.status))
            }
            Text("Updated \(AicomDate.ago(store.updatedAt))").font(Theme.small()).foregroundStyle(Theme.subtle)
        }
        .padding(.vertical, Theme.s2)
    }
}

/// Starting a store is an explicit tap, so refreshes never create duplicates (as on the web).
struct NewStoreSheet: View {
    var creating: Bool
    var error: String?
    var start: () async -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.s5) {
                TwoTone(lead: "New store.", turn: "Start with a conversation.")
                    .padding(.top, Theme.s8)
                VStack(alignment: .leading, spacing: Theme.s3) {
                    step("You describe the idea", "product, audience, name and look, in your own words. Skip any question and AICOM decides.")
                    step("AICOM researches", "and ranks supplier products, with sources for every number. You approve the ones you want.")
                    step("AICOM builds the storefront", "brand, copy and design. You preview it, ask for changes and approve it.")
                }
                Text("Nothing is published or paid for without your approval.").font(Theme.small()).foregroundStyle(Theme.subtle)
                ErrorText(text: error)
                Button {
                    Task { await start() }
                } label: {
                    HStack(spacing: Theme.s2) {
                        if creating { ProgressView().tint(.white) }
                        Text("Start the conversation")
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.pill)
                .disabled(creating)
                .accessibilityIdentifier("startStore")
            }
            .padding(.horizontal, Theme.s6)
        }
        .background(Theme.ground.ignoresSafeArea())
    }

    private func step(_ lead: String, _ rest: String) -> some View {
        (Text(lead).foregroundStyle(Theme.text).fontWeight(.semibold) + Text(": " + rest).foregroundStyle(Theme.muted))
            .font(Theme.body())
            .fixedSize(horizontal: false, vertical: true)
    }
}
