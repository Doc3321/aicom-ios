import SwiftUI
import AicomCore

/// One store, shown by stage like the web workspace: the creation chat, research and build progress,
/// product approval, the build button, then the storefront (preview, change by chat, approve).
struct StoreView: View {
    @State private var model: StoreModel
    let api: API
    @State private var confirmCancel = false

    init(model: StoreModel, api: API) {
        _model = State(initialValue: model)
        self.api = api
    }

    var body: some View {
        Group {
            if model.store == nil {
                VStack(spacing: Theme.s3) {
                    if let error = model.error { ErrorText(text: error) } else { ProgressView().tint(Theme.muted) }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Theme.ground)
            } else if model.stage == .chat {
                ChatPanel(model: model)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: Theme.s5) {
                        header
                        ErrorText(text: model.error)
                        stageContent
                        links
                    }
                    .padding(.horizontal, Theme.s6)
                    .padding(.bottom, Theme.s16)
                }
                .refreshable { await model.load() }
                .background(Theme.ground.ignoresSafeArea())
            }
        }
        .navigationTitle(model.store?.displayName ?? "Store")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let s = model.store, s.status != .cancelled, s.status != .live {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("Cancel this store", role: .destructive) { confirmCancel = true }
                    } label: {
                        Label("More", systemImage: "ellipsis.circle")
                    }
                }
            }
        }
        .confirmationDialog("Cancel this store?", isPresented: $confirmCancel, titleVisibility: .visible) {
            Button("Cancel store", role: .destructive) { Task { await model.cancelStore() } }
            Button("Keep it", role: .cancel) {}
        } message: {
            Text("Running work stops. The history is kept for your records.")
        }
        .task { await model.load() }
        .task(id: model.stage) { await model.pollWhileWorking() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: Theme.s2) {
            if let s = model.store {
                StatusChip(text: Labels.store(s.status), tone: Labels.storeTone(s.status))
                Text(s.displayName).font(Theme.headline()).foregroundStyle(Theme.text)
                Text(s.slug).font(Theme.small()).foregroundStyle(Theme.subtle)
            }
        }
        .padding(.top, Theme.s5)
    }

    @ViewBuilder private var stageContent: some View {
        switch model.stage {
        case .working(let building):
            JobProgressPanel(activity: model.activity, title: building ? "AICOM is building your store." : "AICOM is researching.",
                             turn: "Safe to close the app.")
        case .failed(let building):
            JobProgressPanel(activity: model.activity, title: building ? "The build stopped." : "Research stopped.", turn: "Nothing is lost.")
            Button("Try again") { Task { await model.retry() } }
                .buttonStyle(.pill)
                .disabled(model.busy)
        case .reviewProducts:
            RecommendationsPanel(model: model)
        case .readyToBuild:
            Tile {
                TwoTone(lead: "Products approved.", turn: "Ready to build.", size: 24)
                Text("AICOM imports the products, writes their copy, creates the brand and designs the storefront. You get a preview to refine by chat.")
                    .font(Theme.body()).foregroundStyle(Theme.muted)
                Button {
                    Task { await model.build() }
                } label: {
                    HStack(spacing: Theme.s2) {
                        if model.busy { ProgressView().tint(.white) }
                        Text("Build my store")
                    }
                }
                .buttonStyle(.pill)
                .disabled(model.busy)
                .accessibilityIdentifier("build")
            }
            Button("Revise plan") { Task { await model.revise() } }.buttonStyle(.quietSmall).disabled(model.busy)
        case .storefront(let awaiting):
            StorefrontPanel(model: model, awaitingApproval: awaiting)
        case .cancelled:
            EmptyMessage(title: "This store was cancelled.", detail: "Its history is kept for your records. Start a new store any time.")
        case .chat, .other:
            if let s = model.store {
                Text(Labels.store(s.status)).font(Theme.body()).foregroundStyle(Theme.muted)
            }
        }
    }

    @ViewBuilder private var links: some View {
        if let s = model.store {
            VStack(spacing: 0) {
                if s.status.hasCatalog {
                    LinkRow(title: "Products", icon: "square.grid.2x2", route: .products(storeId: s.id, name: s.displayName))
                }
                if s.status.hasStorefront {
                    LinkRow(title: "Orders", icon: "shippingbox", route: .storeOrders(storeId: s.id, name: s.displayName))
                }
                if let job = model.activity?.job ?? s.researchJob {
                    LinkRow(title: "Job details", icon: "waveform.path.ecg", route: .job(job.id))
                }
            }
            .background(RoundedRectangle(cornerRadius: 28, style: .continuous).fill(Theme.surface))
            .padding(.top, Theme.s5)
        }
    }
}

struct LinkRow: View {
    var title: String
    var icon: String
    var route: Route

    var body: some View {
        NavigationLink(value: route) {
            HStack(spacing: Theme.s3) {
                Image(systemName: icon).font(.system(size: 17)).foregroundStyle(Theme.muted).frame(width: 24)
                Text(title).font(Theme.body()).foregroundStyle(Theme.text)
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.subtle)
            }
            .padding(.horizontal, Theme.s6)
            .frame(minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("link-\(title)")
    }
}

// MARK: - Creation chat

struct ChatPanel: View {
    @Bindable var model: StoreModel
    @State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Theme.s3) {
                    TwoTone(lead: "Tell AICOM the idea.", turn: "Skip anything; it decides.", size: 24)
                        .padding(.vertical, Theme.s5)
                    ForEach(model.onboarding?.messages ?? []) { m in
                        Bubble(text: m.content, fromAssistant: m.fromAssistant)
                    }
                    if let pending = model.pendingMessage {
                        Bubble(text: pending, fromAssistant: false)
                        Text("AICOM is thinking").font(Theme.small()).foregroundStyle(Theme.subtle)
                    }
                    Color.clear.frame(height: 1).id("end")
                }
                .padding(.horizontal, Theme.s6)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: model.onboarding?.messages.count) { withAnimation { proxy.scrollTo("end", anchor: .bottom) } }
            .onChange(of: model.pendingMessage) { withAnimation { proxy.scrollTo("end", anchor: .bottom) } }
            .onAppear { proxy.scrollTo("end", anchor: .bottom) }
        }
        .background(Theme.ground.ignoresSafeArea())
        .safeAreaInset(edge: .bottom) { composer }
    }

    @ViewBuilder private var composer: some View {
        if let o = model.onboarding, o.canChat {
            VStack(alignment: .leading, spacing: Theme.s3) {
                ErrorText(text: model.error)
                if o.readyForResearch {
                    Button {
                        Task { await model.startResearch() }
                    } label: {
                        Text("Start research").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.pill)
                    .disabled(model.busy || model.pendingMessage != nil)
                    .accessibilityIdentifier("startResearch")
                    Text((o.openTopic != nil ? "AICOM decides anything you haven't answered. " : "") + "Runs in the background.")
                        .font(Theme.label()).foregroundStyle(Theme.subtle)
                }
                if !o.suggestions.isEmpty || o.skipLabel != nil {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: Theme.s2) {
                            ForEach(o.suggestions, id: \.self) { s in
                                Button(s) {
                                    // For the idea, a suggestion is a starting point to edit; elsewhere it is the answer.
                                    if o.openTopic == "idea" { draft = s; focused = true } else { send(s) }
                                }
                                .buttonStyle(.quietSmall)
                            }
                            if let skip = o.skipLabel, !o.suggestions.contains(skip) {
                                Button(skip) { send(skip) }.buttonStyle(.quietSmall)
                            }
                        }
                    }
                    .disabled(model.pendingMessage != nil)
                }
                HStack(alignment: .bottom, spacing: Theme.s2) {
                    TextField(o.placeholder ?? "Message AICOM", text: $draft, axis: .vertical)
                        .lineLimit(1...5)
                        .focused($focused)
                        .font(Theme.body())
                        .foregroundStyle(Theme.text)
                        .padding(.horizontal, Theme.s3)
                        .padding(.vertical, Theme.s3)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.surface))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(focused ? Theme.focus : Theme.hairline, lineWidth: focused ? 2 : 1))
                        .accessibilityIdentifier("composer")
                    Button {
                        send(draft)
                    } label: {
                        Image(systemName: "arrow.up").font(.system(size: 17, weight: .semibold))
                    }
                    .buttonStyle(PillButtonStyle(small: false))
                    .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.pendingMessage != nil)
                    .accessibilityLabel("Send")
                    .accessibilityIdentifier("send")
                }
            }
            .padding(.horizontal, Theme.s6)
            .padding(.vertical, Theme.s3)
            .background(Color(red: 12 / 255, green: 12 / 255, blue: 13 / 255).opacity(0.94).ignoresSafeArea(edges: .bottom))
            .overlay(alignment: .top) { Theme.hairline.frame(height: 1) }
        }
    }

    private func send(_ text: String) {
        let t = text
        draft = ""
        Task { if !(await model.send(t)) { draft = t } }
    }
}

struct Bubble: View {
    var text: String
    var fromAssistant: Bool

    var body: some View {
        HStack {
            if !fromAssistant { Spacer(minLength: Theme.s10) }
            Text(text)
                .font(Theme.body())
                .foregroundStyle(fromAssistant ? Theme.text : .white)
                .padding(.horizontal, Theme.s3 + 2)
                .padding(.vertical, Theme.s2 + 2)
                .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(fromAssistant ? Theme.surface : Theme.accent))
                .fixedSize(horizontal: false, vertical: true)
            if fromAssistant { Spacer(minLength: Theme.s10) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel((fromAssistant ? "AICOM: " : "You: ") + text)
    }
}

// MARK: - Job progress

struct JobProgressPanel: View {
    var activity: ActivityResponse?
    var title: String
    var turn: String

    var body: some View {
        Tile {
            TwoTone(lead: title, turn: turn, size: 24)
            if let steps = activity?.steps, !steps.isEmpty {
                VStack(alignment: .leading, spacing: Theme.s3) {
                    ForEach(steps) { step in
                        HStack(spacing: Theme.s3) {
                            StepIcon(state: step.state)
                            Text(step.title)
                                .font(Theme.body())
                                .foregroundStyle(step.state == "pending" ? Theme.subtle : Theme.text)
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel("\(step.title): \(step.state)")
                    }
                }
                .padding(.top, Theme.s2)
            } else {
                ProgressView().tint(Theme.muted)
            }
            if let job = activity?.job {
                if let error = job.lastError, !error.isEmpty {
                    Text(error).font(Theme.small()).foregroundStyle(Theme.danger)
                }
                Text("\(Labels.job(job.status)) · attempt \(job.attempt) of \(job.maxAttempts)")
                    .font(Theme.small()).foregroundStyle(Theme.subtle)
            }
        }
        if let events = activity?.events, !events.isEmpty {
            SectionTitle(text: "What AICOM did")
            VStack(alignment: .leading, spacing: Theme.s3) {
                ForEach(Array(events.suffix(12).reversed())) { e in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(e.message).font(Theme.body()).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true)
                        Text(AicomDate.ago(e.occurredAt)).font(Theme.small()).foregroundStyle(Theme.subtle)
                    }
                }
            }
        }
    }
}

struct StepIcon: View {
    var state: String

    var body: some View {
        Group {
            switch state {
            case "done": Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.success)
            case "running": ProgressView().controlSize(.small).tint(Theme.accent)
            case "retrying": Image(systemName: "arrow.clockwise.circle").foregroundStyle(Theme.warning)
            case "failed": Image(systemName: "exclamationmark.circle.fill").foregroundStyle(Theme.danger)
            case "cancelled": Image(systemName: "minus.circle").foregroundStyle(Theme.subtle)
            default: Image(systemName: "circle").foregroundStyle(Theme.subtle)
            }
        }
        .font(.system(size: 18))
        .frame(width: 22, height: 22)
    }
}

// MARK: - Product approval

struct RecommendationsPanel: View {
    @Bindable var model: StoreModel

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.s5) {
            TwoTone(lead: "Research is done.", turn: "Pick what to sell.", size: 24)
            if model.researchSimulated {
                SimulatedNote(text: "No supplier is connected, so these products come from the simulated supplier. Connect CJdropshipping on the web to see real listings.")
            }
            ForEach(model.recommendations) { r in
                RecommendationRow(r: r, selected: model.selected.contains(r.id)) { model.toggle(r.id) }
            }
            Button {
                Task { await model.approveProducts() }
            } label: {
                HStack(spacing: Theme.s2) {
                    if model.busy { ProgressView().tint(.white) }
                    Text(model.selected.count == 1 ? "Approve 1 product" : "Approve \(model.selected.count) products")
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.pill)
            .disabled(model.busy || model.selected.isEmpty)
            .accessibilityIdentifier("approveProducts")
            HStack(spacing: Theme.s2) {
                Button("Revise plan") { Task { await model.revise() } }.buttonStyle(.quietSmall)
                Button("Research again") { Task { await model.startResearch() } }.buttonStyle(.quietSmall)
            }
            .disabled(model.busy)
        }
    }
}

struct RecommendationRow: View {
    let r: Recommendation
    let selected: Bool
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            HStack(alignment: .top, spacing: Theme.s3) {
                ProductImage(url: r.imageUrl, size: 64)
                VStack(alignment: .leading, spacing: Theme.s1) {
                    Text(r.title).font(Theme.bodyStrong()).foregroundStyle(Theme.text).multilineTextAlignment(.leading)
                    Text("\(Money.format(r.suggestedPriceMinor, r.currency)) · margin \(Money.percent(bps: r.marginBasisPoints)) · score \(r.score)")
                        .font(Theme.small()).foregroundStyle(Theme.muted)
                    if let min = r.shippingDaysMin, let max = r.shippingDaysMax {
                        Text("Ships in \(min) to \(max) days").font(Theme.small()).foregroundStyle(Theme.subtle)
                    }
                    Text(r.rationale).font(Theme.small()).foregroundStyle(Theme.muted).multilineTextAlignment(.leading).lineLimit(3)
                    if !r.risks.isEmpty {
                        Text("Risk: " + r.risks.joined(separator: "; ")).font(Theme.small()).foregroundStyle(Theme.warning).lineLimit(2)
                    }
                    if r.isSimulated { StatusChip(text: "Simulated", tone: .warning) }
                }
                Spacer(minLength: 0)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 22))
                    .foregroundStyle(selected ? Theme.accent : Theme.subtle)
            }
            .padding(Theme.s5)
            .background(RoundedRectangle(cornerRadius: 28, style: .continuous).fill(Theme.surface))
            .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).stroke(selected ? Theme.accent.opacity(0.6) : .clear, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? AccessibilityTraits.isSelected : AccessibilityTraits())
        .accessibilityIdentifier("rec-\(r.id)")
    }
}

// MARK: - Storefront

struct StorefrontPanel: View {
    @Bindable var model: StoreModel
    let awaitingApproval: Bool
    @State private var request = ""

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.s5) {
            if let s = model.store {
                NavigationLink(value: Route.preview(storeId: s.id, name: s.displayName)) {
                    HStack {
                        VStack(alignment: .leading, spacing: Theme.s1) {
                            Text("Preview the store").font(Theme.title()).foregroundStyle(Theme.text)
                            Text("A private preview. Only you can see it.").font(Theme.small()).foregroundStyle(Theme.muted)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(Theme.subtle)
                    }
                    .padding(Theme.s6)
                    .background(RoundedRectangle(cornerRadius: 28, style: .continuous).fill(Theme.surface))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("preview")

                if awaitingApproval {
                    Tile {
                        TwoTone(lead: "Happy with it?", turn: "Approve the storefront.", size: 24)
                        Text("Approving moves the store to payment setup. You can reopen it for changes later.")
                            .font(Theme.body()).foregroundStyle(Theme.muted)
                        Button("Approve storefront") { Task { await model.approveStorefront() } }
                            .buttonStyle(.pill)
                            .disabled(model.busy)
                            .accessibilityIdentifier("approveStorefront")
                    }
                } else if s.status == .financialSetup {
                    Button("Reopen for changes") { Task { await model.reopenStorefront() } }
                        .buttonStyle(.quietSmall)
                        .disabled(model.busy)
                }

                if awaitingApproval {
                    Tile {
                        Text("Ask for a change").font(Theme.title()).foregroundStyle(Theme.text)
                        TextField("For example: make the headline shorter", text: $request, axis: .vertical)
                            .lineLimit(1...4)
                            .font(Theme.body())
                            .foregroundStyle(Theme.text)
                            .padding(Theme.s3)
                            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.raised))
                            .accessibilityIdentifier("editRequest")
                        Button("Send to AICOM") {
                            Task { if await model.editStorefront(request) { request = "" } }
                        }
                        .buttonStyle(.quietSmall)
                        .disabled(model.busy || request.trimmingCharacters(in: .whitespaces).isEmpty)
                        if let reply = model.lastEditReply {
                            Text(reply).font(Theme.body()).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }

                if let r = model.readiness {
                    SectionTitle(text: "Before launch")
                    VStack(alignment: .leading, spacing: Theme.s3) {
                        ForEach(r.checks) { c in
                            HStack(alignment: .top, spacing: Theme.s3) {
                                Image(systemName: c.outcome == .passed ? "checkmark.circle.fill" : c.outcome == .failed ? "circle" : "clock")
                                    .foregroundStyle(c.outcome == .passed ? Theme.success : Theme.subtle)
                                    .frame(width: 22)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(c.title).font(Theme.body()).foregroundStyle(c.outcome == .passed ? Theme.text : Theme.muted)
                                    if c.outcome != .passed {
                                        Text("\(Labels.launchCheck(c.outcome)). \(c.detail)").font(Theme.small()).foregroundStyle(Theme.subtle)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                }
                            }
                        }
                    }
                    Text("Real payments, supplier purchasing, policies and domains aren't available yet, so stores stay private previews.")
                        .font(Theme.small()).foregroundStyle(Theme.subtle)
                }
            }
        }
    }
}
