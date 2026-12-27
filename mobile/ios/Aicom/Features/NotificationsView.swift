import SwiftUI
import AicomCore

/// The in-app notifications the server keeps (latest 50). There is no push yet: the API has no device registration.
struct NotificationsView: View {
    let model: NotificationsModel

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: Theme.s3) {
                    TwoTone(lead: "Inbox.", turn: "What AICOM did for you.")
                    ErrorText(text: model.error)
                }
                .listRowBackground(Theme.ground)
                .listRowSeparator(.hidden)
            }
            if model.loaded && model.items.isEmpty && model.error == nil {
                Section {
                    EmptyMessage(title: "No notifications.", detail: "AICOM tells you here when research finishes, a build is ready or something needs you.")
                }
                .listRowBackground(Theme.ground)
            }
            Section {
                ForEach(model.items) { item in
                    row(item)
                        .row()
                        .simultaneousGesture(TapGesture().onEnded { Task { await model.markRead(item) } })
                }
            }
        }
        .listStyle(.insetGrouped)
        .screen()
        .navigationTitle("Inbox")
        .toolbar {
            if model.unread > 0 {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Mark all read") { Task { await model.markAllRead() } }
                }
            }
        }
        .refreshable { await model.load() }
    }

    @ViewBuilder private func row(_ item: NotificationItem) -> some View {
        let content = NotificationRow(item: item)
        if let order = NotificationsModel.orderId(for: item) {
            NavigationLink(value: Route.order(order)) { content }
        } else if let store = NotificationsModel.storeId(for: item) {
            NavigationLink(value: Route.store(store)) { content }
        } else {
            content
        }
    }
}

struct NotificationRow: View {
    let item: NotificationItem

    var body: some View {
        HStack(alignment: .top, spacing: Theme.s3) {
            Circle()
                .fill(item.isUnread ? Theme.accent : Color.clear)
                .frame(width: 8, height: 8)
                .padding(.top, 7)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Theme.s1) {
                HStack(alignment: .firstTextBaseline) {
                    Text(item.title).font(Theme.bodyStrong()).foregroundStyle(Theme.text)
                    Spacer(minLength: Theme.s2)
                    if item.severity == "warning" || item.severity == "critical" {
                        StatusChip(text: item.severity == "critical" ? "Urgent" : "Check", tone: item.severity == "critical" ? .danger : .warning)
                    }
                }
                Text(item.body).font(Theme.small()).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                Text(AicomDate.ago(item.createdAt)).font(Theme.label()).foregroundStyle(Theme.subtle)
            }
        }
        .padding(.vertical, Theme.s2)
        .accessibilityElement(children: .combine)
        .accessibilityLabel((item.isUnread ? "Unread. " : "") + item.title + ". " + item.body)
    }
}
