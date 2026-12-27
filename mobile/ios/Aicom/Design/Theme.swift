import SwiftUI
import UIKit
import AicomCore

/// The D.A.D design language (/opt/jarvis/DESIGN_SYSTEM.md) for AICOM: black ground, one accent (Aicom iris #6D5EF5),
/// system font at 400 and 600 only, sentence case, pill buttons, 28 pt tiles, hairlines instead of shadows, no emoji.
enum Theme {
    static let ground = Color.black
    static let surface = Color(hex: 0x161617)
    static let raised = Color(hex: 0x1D1D1F)
    static let text = Color(hex: 0xF5F5F7)
    static let muted = Color(hex: 0xA1A1A6)
    static let subtle = Color(hex: 0x86868B)
    static let hairline = Color.white.opacity(0.08)
    /// Aicom iris: 4.6:1 on black, white text on it 4.6:1.
    static let accent = Color(hex: 0x6D5EF5)
    static let focus = Color(hex: 0x2997FF)
    static let success = Color(hex: 0x30D158)
    static let warning = Color(hex: 0xFFD60A)
    static let danger = Color(hex: 0xFF6961)

    // Spacing scale: 4, 8, 12, 20, 24, 32, 40, 64.
    static let s1: CGFloat = 4, s2: CGFloat = 8, s3: CGFloat = 12, s5: CGFloat = 20, s6: CGFloat = 24, s8: CGFloat = 32, s10: CGFloat = 40, s16: CGFloat = 64

    // Type scale (phone): headline 28, title 24, lead 19, body 17, small 14, label 12. Weights 400 and 600 only.
    static func headline() -> Font { .system(size: 28, weight: .semibold) }
    static func title() -> Font { .system(size: 24, weight: .semibold) }
    static func lead() -> Font { .system(size: 19, weight: .regular) }
    static func body() -> Font { .system(size: 17, weight: .regular) }
    static func bodyStrong() -> Font { .system(size: 17, weight: .semibold) }
    static func small() -> Font { .system(size: 14, weight: .regular) }
    static func label() -> Font { .system(size: 12, weight: .semibold) }

    static func color(_ tone: Tone) -> Color {
        switch tone {
        case .neutral: return muted
        case .accent: return Color(hex: 0x9C92FF)
        case .success: return success
        case .warning: return warning
        case .danger: return danger
        case .info: return focus
        }
    }

    /// Dark bars everywhere, solid on phones (no blur over moving content).
    @MainActor static func applyAppearance() {
        let nav = UINavigationBarAppearance()
        nav.configureWithOpaqueBackground()
        nav.backgroundColor = UIColor(red: 12 / 255, green: 12 / 255, blue: 13 / 255, alpha: 0.94)
        nav.shadowColor = UIColor(white: 1, alpha: 0.08)
        nav.titleTextAttributes = [.foregroundColor: UIColor(Theme.text), .font: UIFont.systemFont(ofSize: 17, weight: .semibold)]
        nav.largeTitleTextAttributes = [.foregroundColor: UIColor(Theme.text), .font: UIFont.systemFont(ofSize: 34, weight: .semibold)]
        UINavigationBar.appearance().standardAppearance = nav
        UINavigationBar.appearance().scrollEdgeAppearance = nav
        UINavigationBar.appearance().compactAppearance = nav

        let tab = UITabBarAppearance()
        tab.configureWithOpaqueBackground()
        tab.backgroundColor = UIColor(red: 12 / 255, green: 12 / 255, blue: 13 / 255, alpha: 0.94)
        tab.shadowColor = UIColor(white: 1, alpha: 0.08)
        UITabBar.appearance().standardAppearance = tab
        UITabBar.appearance().scrollEdgeAppearance = tab
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

// MARK: - Buttons

/// Primary pill: 44 pt, accent, white 17/600 text. One per screen.
struct PillButtonStyle: ButtonStyle {
    var small = false
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: small ? 14 : 17, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, small ? 16 : 22)
            .frame(minHeight: small ? 36 : 44)
            .background(Capsule().fill(Theme.accent.opacity(enabled ? (configuration.isPressed ? 0.85 : 1) : 0.4)))
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.easeOut(duration: 0.2), value: configuration.isPressed)
            .contentShape(Capsule())
    }
}

/// Secondary pill: surface fill, text colour. For the second action next to a primary.
struct QuietButtonStyle: ButtonStyle {
    var small = false
    var destructive = false
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: small ? 14 : 17, weight: .semibold))
            .foregroundStyle(destructive ? Theme.danger : Theme.text)
            .padding(.horizontal, small ? 16 : 22)
            .frame(minHeight: small ? 36 : 44)
            .background(Capsule().fill(Theme.raised))
            .overlay(Capsule().stroke(Theme.hairline))
            .opacity(enabled ? 1 : 0.4)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .contentShape(Capsule())
    }
}

extension ButtonStyle where Self == PillButtonStyle {
    static var pill: PillButtonStyle { PillButtonStyle() }
    static var pillSmall: PillButtonStyle { PillButtonStyle(small: true) }
}

extension ButtonStyle where Self == QuietButtonStyle {
    static var quiet: QuietButtonStyle { QuietButtonStyle() }
    static var quietSmall: QuietButtonStyle { QuietButtonStyle(small: true) }
}

// MARK: - Building blocks

/// A rounded surface tile (radius 28, padding 24).
struct Tile<Content: View>: View {
    var padding: CGFloat = Theme.s6
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.s3) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(padding)
            .background(RoundedRectangle(cornerRadius: 28, style: .continuous).fill(Theme.surface))
    }
}

/// Two-tone heading: the statement in white, its turn in grey.
struct TwoTone: View {
    var lead: String
    var turn: String?
    var size: CGFloat = 28

    var body: some View {
        (Text(lead).foregroundStyle(Theme.text) + Text(turn.map { " " + $0 } ?? "").foregroundStyle(Theme.subtle))
            .font(.system(size: size, weight: .semibold))
            .tracking(-0.5)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// A status word in its tone colour, on a quiet chip.
struct StatusChip: View {
    var text: String
    var tone: Tone

    var body: some View {
        Text(text)
            .font(Theme.label())
            .foregroundStyle(Theme.color(tone))
            .padding(.horizontal, Theme.s2)
            .padding(.vertical, Theme.s1)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.color(tone).opacity(0.14)))
            .accessibilityLabel(text)
    }
}

/// Marks anything that runs on a stand-in, exactly as the web app does: "Simulated" with what it means.
struct SimulatedNote: View {
    var text: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.s2) {
            StatusChip(text: "Simulated", tone: .warning)
            Text(text).font(Theme.small()).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

struct ErrorText: View {
    var text: String?

    var body: some View {
        if let text {
            Text(text)
                .font(Theme.small())
                .foregroundStyle(Theme.danger)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("error")
        }
    }
}

struct EmptyMessage: View {
    var title: String
    var detail: String

    var body: some View {
        VStack(spacing: Theme.s3) {
            Text(title).font(Theme.title()).foregroundStyle(Theme.text)
            Text(detail).font(Theme.body()).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Theme.s16)
        .padding(.horizontal, Theme.s6)
    }
}

/// Label above, surface field, radius 12, focus ring in #2997FF.
struct LabeledField: View {
    var label: String
    @Binding var text: String
    var secure = false
    var placeholder = ""
    var content: UITextContentType?
    var keyboard: UIKeyboardType = .default
    var identifier: String
    /// In a form: Next on the keyboard moves to this field, which also scrolls it out from under the keyboard.
    var next: String?
    var form: FocusState<String?>.Binding?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.s2) {
            Text(label).font(Theme.small()).foregroundStyle(Theme.muted)
            Group {
                if secure {
                    SecureField(placeholder, text: $text)
                } else {
                    TextField(placeholder, text: $text)
                        .keyboardType(keyboard)
                        .textInputAutocapitalization(keyboard == .default ? .sentences : .never)
                }
            }
            .textContentType(content)
            .autocorrectionDisabled(secure || keyboard != .default)
            .focused($focused)
            .modifier(FormFocus(form: form, identifier: identifier))
            .submitLabel(next == nil ? .done : .next)
            .onSubmit { form?.wrappedValue = next }
            .font(Theme.body())
            .foregroundStyle(Theme.text)
            .padding(.horizontal, Theme.s3)
            .frame(minHeight: 48)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.surface))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(focused ? Theme.focus : Theme.hairline, lineWidth: focused ? 2 : 1))
            .accessibilityIdentifier(identifier)
        }
    }
}

private struct FormFocus: ViewModifier {
    let form: FocusState<String?>.Binding?
    let identifier: String

    func body(content: Content) -> some View {
        if let form { content.focused(form, equals: identifier) } else { content }
    }
}

struct KeyValueRow: View {
    var key: String
    var value: String
    var strong = false

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(key).font(Theme.body()).foregroundStyle(Theme.muted)
            Spacer(minLength: Theme.s3)
            Text(value).font(strong ? Theme.bodyStrong() : Theme.body()).foregroundStyle(Theme.text).multilineTextAlignment(.trailing)
        }
    }
}

struct SectionTitle: View {
    var text: String

    var body: some View {
        Text(text).font(Theme.bodyStrong()).foregroundStyle(Theme.text).padding(.top, Theme.s5)
    }
}

/// A product photo or a quiet placeholder (AICOM never shows invented product images).
struct ProductImage: View {
    var url: String?
    var size: CGFloat = 56

    var body: some View {
        Group {
            if let url, let u = URL(string: url) {
                AsyncImage(url: u) { phase in
                    if let image = phase.image { image.resizable().scaledToFill() } else { Theme.raised }
                }
            } else {
                ZStack {
                    Theme.raised
                    Image(systemName: "photo").font(.system(size: size * 0.32)).foregroundStyle(Theme.subtle)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityHidden(true)
    }
}

extension View {
    /// Black ground for every screen; lists drop their grouped background.
    func screen() -> some View {
        self.scrollContentBackground(.hidden).background(Theme.ground.ignoresSafeArea())
    }

    /// Rows of a list sit on the surface colour.
    func row() -> some View {
        self.listRowBackground(Theme.surface).listRowSeparatorTint(Theme.hairline)
    }
}
