import SwiftUI
import AicomCore

/// Sign in, sign in with a login token, or request access (an admin approves new accounts).
struct SignInView: View {
    enum Mode: String, CaseIterable { case password = "Sign in", token = "Login token", request = "Request access" }

    @Environment(SessionModel.self) private var session
    @State private var mode: Mode = .password
    @State private var server = ""
    @State private var email = ""
    @State private var password = ""
    @State private var name = ""
    @State private var token = ""
    @State private var requested = false
    @FocusState private var field: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.s6) {
                VStack(alignment: .leading, spacing: Theme.s3) {
                    Text("AICOM").font(.system(size: 19, weight: .semibold)).foregroundStyle(Theme.accent)
                    TwoTone(lead: "Your idea. Your store.", turn: "Built by AI.", size: 40)
                }
                .padding(.top, Theme.s10)

                Picker("Mode", selection: $mode) {
                    ForEach(Mode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("mode")

                LabeledField(label: "AICOM address", text: $server, placeholder: "aicom.example.com", content: .URL, keyboard: .URL, identifier: "server")

                switch mode {
                case .password: passwordForm
                case .token: tokenForm
                case .request: requestForm
                }

                ErrorText(text: session.error)
                if let notice = session.notice {
                    Text(notice).font(Theme.small()).foregroundStyle(Theme.muted).accessibilityIdentifier("notice")
                }
            }
            .padding(.horizontal, Theme.s6)
            .padding(.bottom, Theme.s16)
        }
        .scrollDismissesKeyboard(.interactively)
        .screen()
        .onAppear {
            if server.isEmpty, let s = session.server { server = s.absoluteString.replacingOccurrences(of: "https://", with: "") }
        }
        .onChange(of: mode) { session.error = nil; session.notice = nil; requested = false }
    }

    private var passwordForm: some View {
        VStack(alignment: .leading, spacing: Theme.s5) {
            LabeledField(label: "Email", text: $email, content: .username, keyboard: .emailAddress, identifier: "email", next: "password", form: $field)
            LabeledField(label: "Password", text: $password, secure: true, content: .password, identifier: "password", form: $field)
            Button {
                Task { await session.signIn(server: server, email: email, password: password) }
            } label: {
                HStack(spacing: Theme.s2) {
                    if session.busy { ProgressView().tint(.white) }
                    Text("Sign in")
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.pill)
            .disabled(session.busy)
            .accessibilityIdentifier("signIn")
            Text("You stay signed in on this iPhone until you sign out.").font(Theme.small()).foregroundStyle(Theme.subtle)
        }
    }

    private var tokenForm: some View {
        VStack(alignment: .leading, spacing: Theme.s5) {
            LabeledField(label: "Login token", text: $token, secure: true, identifier: "token")
            Button {
                Task { await session.signIn(server: server, token: token) }
            } label: {
                Text("Sign in with token").frame(maxWidth: .infinity)
            }
            .buttonStyle(.pill)
            .disabled(session.busy)
            Text("An admin creates login tokens on the server. Revoking the token ends this session.")
                .font(Theme.small()).foregroundStyle(Theme.subtle)
        }
    }

    private var requestForm: some View {
        VStack(alignment: .leading, spacing: Theme.s5) {
            if requested {
                Tile {
                    Text("Request sent.").font(Theme.title()).foregroundStyle(Theme.text)
                    Text("An admin reviews every new account. Once yours is approved, sign in with this email and password.")
                        .font(Theme.body()).foregroundStyle(Theme.muted)
                    Button("Back to sign in") { mode = .password }.buttonStyle(.quietSmall)
                }
            } else {
                LabeledField(label: "Your name", text: $name, content: .name, identifier: "name", next: "requestEmail", form: $field)
                LabeledField(label: "Email", text: $email, content: .username, keyboard: .emailAddress, identifier: "requestEmail", next: "requestPassword", form: $field)
                LabeledField(label: "Password", text: $password, secure: true, content: .newPassword, identifier: "requestPassword", form: $field)
                Text("At least \(AccessRequestForm.minPasswordLength) characters. A short sentence works well.")
                    .font(Theme.small()).foregroundStyle(Theme.subtle)
                Button {
                    Task { requested = await session.requestAccess(server: server, email: email, name: name, password: password) }
                } label: {
                    Text("Request access").frame(maxWidth: .infinity)
                }
                .buttonStyle(.pill)
                .disabled(session.busy)
                .accessibilityIdentifier("requestAccess")
            }
        }
    }
}
