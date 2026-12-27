import SwiftUI
import AicomCore

@main
struct AicomApp: App {
    @State private var session: SessionModel

    init() {
        Theme.applyAppearance()
        _session = State(initialValue: AppEnvironment.makeSession())
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(session)
                .preferredColorScheme(.dark)
                .tint(Theme.accent)
        }
    }
}

/// Builds the session: the server comes from what the owner typed last, else the build setting AICOM_HOST
/// (Info.plist `AicomBaseURL`), else the sign-in screen asks. Nothing about the server lives in the source.
enum AppEnvironment {
    static let serverKey = "aicom.server"
    static let sessionEnded = Notification.Name("aicom.sessionEnded")

    @MainActor static func makeSession() -> SessionModel {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-ui-fixtures") { return Fixtures.session() }
        #endif
        let saved = UserDefaults.standard.string(forKey: serverKey).flatMap(URL.init(string:))
        let configured = (Bundle.main.object(forInfoDictionaryKey: "AicomBaseURL") as? String).flatMap(ServerAddress.normalize)
        return SessionModel(
            server: saved ?? configured,
            makeAPI: { base in API(base: base, transport: transport) },
            saveServer: { url in UserDefaults.standard.set(url?.absoluteString, forKey: serverKey) },
            clearSession: { base in
                // The session is only the aicom_session cookie: drop every cookie of that host.
                let store = HTTPCookieStorage.shared
                for cookie in store.cookies(for: base) ?? [] { store.deleteCookie(cookie) }
            }
        )
    }

    /// URLSession with the shared cookie store, plus one rule: a 401 outside sign-in means the session ended.
    static let transport: API.Transport = { request in
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401, let path = request.url?.path, !path.hasPrefix("/api/auth/login"), path != "/api/auth/me" {
            await MainActor.run { NotificationCenter.default.post(name: sessionEnded, object: nil) }
        }
        return (data, status)
    }
}

struct RootView: View {
    @Environment(SessionModel.self) private var session

    var body: some View {
        Group {
            switch session.state {
            case .loading:
                ZStack {
                    Theme.ground.ignoresSafeArea()
                    ProgressView().tint(Theme.muted)
                }
                .task { await session.restore() }
            case .signedOut:
                SignInView()
            case .signedIn(let me):
                if let api = session.api {
                    MainTabs(me: me, api: api)
                        .id(me.id + (session.server?.absoluteString ?? ""))
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: AppEnvironment.sessionEnded)) { _ in
            if case .signedIn = session.state { session.sessionEnded() }
        }
    }
}
