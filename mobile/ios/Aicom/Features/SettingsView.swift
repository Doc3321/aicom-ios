import SwiftUI
import AicomCore

/// Account, what is real and what is simulated (the server's capability matrix), connected services, AI spend,
/// the emergency stop, and sign out. Keys and integrations are connected on the web, which asks for the password again.
struct SettingsView: View {
    let me: Me
    @State private var model: SettingsModel
    @Environment(SessionModel.self) private var session
    @State private var stopReason = ""
    @State private var confirmStop = false
    @State private var confirmSignOut = false

    init(api: API, me: Me) {
        self.me = me
        _model = State(initialValue: SettingsModel(api: api))
    }

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: Theme.s1) {
                    Text(me.displayName).font(Theme.title()).foregroundStyle(Theme.text)
                    Text(me.email).font(Theme.small()).foregroundStyle(Theme.muted)
                    Text(me.isAdmin ? "Admin" : "Member").font(Theme.label()).foregroundStyle(Theme.subtle)
                }
                .padding(.vertical, Theme.s2)
                .row()
                if let server = session.server {
                    KeyValueRow(key: "Server", value: server.host() ?? server.absoluteString).row()
                }
            } header: { sectionHeader("Account") }

            if let o = model.overview {
                Section {
                    KeyValueRow(key: "AI", value: o.ai.simulated ? "Simulated" : o.ai.provider.capitalizedFirst).row()
                    if let name = o.ai.frontierModel, !o.ai.simulated { KeyValueRow(key: "Model", value: name).row() }
                    KeyValueRow(key: "Spent today", value: Money.microUsd(o.ai.spendTodayMicroUsd)).row()
                    KeyValueRow(key: "Spent this month", value: Money.microUsd(o.ai.spendMonthMicroUsd)).row()
                    if o.ai.spendIsEstimate == true {
                        Text("Spend is an estimate from recorded usage.").font(Theme.small()).foregroundStyle(Theme.subtle).row()
                    }
                } header: { sectionHeader("AI") }

                Section {
                    if o.emergencyStop.active {
                        VStack(alignment: .leading, spacing: Theme.s2) {
                            StatusChip(text: "Stopped", tone: .danger)
                            Text(o.emergencyStop.reason ?? "No reason given").font(Theme.body()).foregroundStyle(Theme.text)
                            if o.emergencyStop.scope == "platform" {
                                Text("An administrator stopped every workspace.").font(Theme.small()).foregroundStyle(Theme.muted)
                            }
                            Button("Resume AI work") { Task { _ = await model.setEmergencyStop(false, reason: "") } }
                                .buttonStyle(.pillSmall)
                                .disabled(model.busy)
                        }
                        .padding(.vertical, Theme.s2)
                        .row()
                    } else {
                        VStack(alignment: .leading, spacing: Theme.s3) {
                            Text("Stops new AI work in your stores at once. Everything is kept and resumes when you turn it off.")
                                .font(Theme.small()).foregroundStyle(Theme.muted)
                            TextField("Reason (required)", text: $stopReason)
                                .font(Theme.body())
                                .padding(Theme.s3)
                                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.raised))
                        }
                        .padding(.vertical, Theme.s2)
                        .row()
                        // Its own row, so a tap in the reason field never reaches the button.
                        Button("Stop all AI work") { confirmStop = true }
                            .buttonStyle(QuietButtonStyle(small: true, destructive: true))
                            .disabled(model.busy || stopReason.trimmingCharacters(in: .whitespaces).isEmpty)
                            .row()
                    }
                } header: { sectionHeader("Emergency stop") }
            }

            if !model.capabilities.isEmpty {
                Section {
                    ForEach(model.capabilities) { c in
                        VStack(alignment: .leading, spacing: Theme.s1) {
                            HStack {
                                Text(c.name).font(Theme.body()).foregroundStyle(Theme.text)
                                Spacer()
                                StatusChip(text: Labels.capability(c.state), tone: Labels.capabilityTone(c.state))
                            }
                            Text(c.detail).font(Theme.small()).foregroundStyle(Theme.subtle).fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.vertical, Theme.s1)
                        .row()
                    }
                } header: { sectionHeader("What works today") }
            }

            if !model.credentials.isEmpty {
                Section {
                    ForEach(model.credentials) { c in
                        VStack(alignment: .leading, spacing: Theme.s1) {
                            HStack {
                                Text(c.displayName).font(Theme.body()).foregroundStyle(Theme.text)
                                Spacer()
                                StatusChip(text: c.connected ? "Connected" + (c.last4.map { " ...\($0)" } ?? "") : "Not connected", tone: c.connected ? .success : .neutral)
                            }
                            Text(c.purpose).font(Theme.small()).foregroundStyle(Theme.subtle)
                        }
                        .row()
                    }
                    Text("Connect keys and accounts in AICOM on the web, which asks for your password again.")
                        .font(Theme.small()).foregroundStyle(Theme.subtle).row()
                } header: { sectionHeader("Connected services") }
            }

            Section {
                NavigationLink(value: Route.jobs) { Text("AI activity").font(Theme.body()).foregroundStyle(Theme.text) }.row()
                Button("Sign out") { confirmSignOut = true }
                    .foregroundStyle(Theme.danger)
                    .row()
                    .accessibilityIdentifier("signOut")
            }

            Section {
                ErrorText(text: model.error).listRowBackground(Theme.ground)
                Text("AICOM for iPhone \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "") (\(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""))")
                    .font(Theme.label()).foregroundStyle(Theme.subtle).listRowBackground(Theme.ground)
            }
        }
        .listStyle(.insetGrouped)
        .screen()
        .navigationTitle("Settings")
        .refreshable { await model.load() }
        .task { await model.load() }
        .confirmationDialog("Stop all AI work?", isPresented: $confirmStop, titleVisibility: .visible) {
            Button("Stop all AI work", role: .destructive) {
                Task { if await model.setEmergencyStop(true, reason: stopReason) { stopReason = "" } }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("New AI jobs in your stores won't start until you resume.")
        }
        .confirmationDialog("Sign out of AICOM?", isPresented: $confirmSignOut, titleVisibility: .visible) {
            Button("Sign out", role: .destructive) { Task { await session.signOut() } }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func sectionHeader(_ text: String) -> some View {
        Text(text).font(Theme.label()).foregroundStyle(Theme.subtle).textCase(nil)
    }
}

// MARK: - AI activity (jobs)

struct JobsView: View {
    @State private var model: JobsModel

    init(model: JobsModel) { _model = State(initialValue: model) }

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: Theme.s3) {
                    TwoTone(lead: "AI activity.", turn: "Every job, with its cost.")
                    ErrorText(text: model.error)
                }
                .listRowBackground(Theme.ground)
                .listRowSeparator(.hidden)
            }
            if !model.active.isEmpty {
                Section { ForEach(model.active) { jobRow($0) } } header: { Text("Working now").font(Theme.label()).foregroundStyle(Theme.subtle).textCase(nil) }
            }
            if !model.recent.isEmpty {
                Section { ForEach(model.recent) { jobRow($0) } } header: { Text("Recent").font(Theme.label()).foregroundStyle(Theme.subtle).textCase(nil) }
            }
            if model.loaded && model.jobs.isEmpty && model.error == nil {
                Section { EmptyMessage(title: "No AI work yet.", detail: "Research, builds and automations show up here.") }.listRowBackground(Theme.ground)
            }
        }
        .listStyle(.insetGrouped)
        .screen()
        .navigationTitle("AI activity")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await model.load() }
        .task { await model.load() }
    }

    private func jobRow(_ job: JobListItem) -> some View {
        NavigationLink(value: Route.job(job.id)) {
            VStack(alignment: .leading, spacing: Theme.s1) {
                HStack(alignment: .firstTextBaseline) {
                    Text(Labels.jobKind(job.kind)).font(Theme.bodyStrong()).foregroundStyle(Theme.text).lineLimit(1)
                    Spacer(minLength: Theme.s2)
                    StatusChip(text: Labels.job(job.status), tone: Labels.jobTone(job.status))
                }
                Text([job.storeName, AicomDate.ago(job.updatedAt), job.costMicroUsd > 0 ? Money.microUsd(job.costMicroUsd) : nil].compactMap { $0 }.joined(separator: " · "))
                    .font(Theme.small()).foregroundStyle(Theme.subtle)
            }
            .padding(.vertical, Theme.s1)
        }
        .row()
    }
}

struct JobDetailView: View {
    @State private var model: JobModel

    init(model: JobModel) { _model = State(initialValue: model) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.s5) {
                if let d = model.detail {
                    VStack(alignment: .leading, spacing: Theme.s2) {
                        StatusChip(text: Labels.job(d.job.status), tone: Labels.jobTone(d.job.status))
                        Text(Labels.jobKind(d.job.kind)).font(Theme.headline()).foregroundStyle(Theme.text)
                        if let store = d.job.storeName { Text(store).font(Theme.small()).foregroundStyle(Theme.subtle) }
                    }
                    .padding(.top, Theme.s5)
                    ErrorText(text: model.error)
                    if let error = d.job.lastError, !error.isEmpty { Text(error).font(Theme.small()).foregroundStyle(Theme.danger) }
                    HStack(spacing: Theme.s2) {
                        if model.canCancel { Button("Cancel job") { Task { await model.cancel() } }.buttonStyle(QuietButtonStyle(small: true, destructive: true)) }
                        if model.canRetry { Button("Retry") { Task { await model.retry() } }.buttonStyle(.pillSmall) }
                    }
                    .disabled(model.busy)
                    Tile {
                        KeyValueRow(key: "Attempt", value: "\(d.job.attempt) of \(d.job.maxAttempts)")
                        KeyValueRow(key: "Started", value: AicomDate.ago(d.job.createdAt))
                        KeyValueRow(key: "AI cost", value: Money.microUsd(d.job.costMicroUsd))
                        if d.usage.contains(where: \.isEstimate) {
                            Text("Some costs are estimates.").font(Theme.small()).foregroundStyle(Theme.subtle)
                        }
                        if d.usage.contains(where: { $0.provider == "simulated" }) {
                            SimulatedNote(text: "Answered by the simulated AI provider.")
                        }
                    }
                    if !d.events.isEmpty {
                        SectionTitle(text: "Steps")
                        ForEach(Array(d.events.reversed())) { e in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(e.message).font(Theme.body()).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true)
                                Text(AicomDate.ago(e.occurredAt)).font(Theme.small()).foregroundStyle(Theme.subtle)
                            }
                        }
                    }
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
        .navigationTitle("Job")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await model.load()
            await model.pollWhileActive()
        }
    }
}
