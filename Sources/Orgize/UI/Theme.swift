import SwiftUI
import OrgizeCore

/// shadcn/ui-inspired tokens: neutral surfaces, hairline borders, 8–12 pt radii.
enum Theme {
    static let radius: CGFloat = 10
    static let border = Color.primary.opacity(0.10)
    static let borderStrong = Color.primary.opacity(0.18)
    static let muted = Color.primary.opacity(0.05)
    static let mutedText = Color.secondary
    static let accent = Color(hex: "#18181B")
    static let ring = Color.accentColor

    static var card: some ShapeStyle { Color(nsColor: .controlBackgroundColor) }
    static var canvas: Color { Color(nsColor: .windowBackgroundColor) }
}

// MARK: - Surfaces

extension View {
    /// Liquid Glass surface for floating chrome (toolbars, panels). Use sparingly: one per panel.
    func glassPanel(radius: CGFloat = 16) -> some View {
        self.glassEffect(.regular, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
    }

    /// Plain shadcn "card": solid, cheap to render. Used for the many board nodes.
    func cardStyle(radius: CGFloat = Theme.radius, selected: Bool = false) -> some View {
        self
            .background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Theme.card))
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(selected ? Color.accentColor : Theme.border, lineWidth: selected ? 2 : 1)
            )
            .shadow(color: .black.opacity(selected ? 0.14 : 0.06), radius: selected ? 12 : 4, y: selected ? 6 : 2)
    }
}

// MARK: - Badge

struct Badge: View {
    enum Style { case outline, soft(Color), solid(Color) }
    let text: String
    var systemImage: String? = nil
    var style: Style = .outline

    var body: some View {
        HStack(spacing: 4) {
            if let systemImage { Image(systemName: systemImage).imageScale(.small) }
            Text(text)
        }
        .font(.system(size: 11, weight: .medium))
        .lineLimit(1)
        .padding(.horizontal, 7)
        .padding(.vertical, 2.5)
        .foregroundStyle(foreground)
        .background(Capsule().fill(background))
        .overlay(Capsule().strokeBorder(borderColor, lineWidth: 1))
    }

    private var foreground: Color {
        switch style {
        case .outline: .primary.opacity(0.8)
        case .soft(let c): c
        case .solid: .white
        }
    }
    private var background: Color {
        switch style {
        case .outline: .clear
        case .soft(let c): c.opacity(0.12)
        case .solid(let c): c
        }
    }
    private var borderColor: Color {
        switch style {
        case .outline: Theme.border
        case .soft(let c): c.opacity(0.25)
        case .solid: .clear
        }
    }
}

struct PriorityBadge: View {
    let priority: Priority
    var body: some View {
        let c = Palette.priority[priority] ?? .gray
        Badge(text: priority.short, systemImage: priority == .urgent ? "flame.fill" : nil,
              style: priority == .urgent ? .solid(c) : .soft(c))
    }
}

// MARK: - Buttons

struct GhostButtonStyle: ButtonStyle {
    var padding: CGFloat = 6
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(padding)
            .contentShape(RoundedRectangle(cornerRadius: 7))
            .background(RoundedRectangle(cornerRadius: 7).fill(configuration.isPressed ? Theme.muted.opacity(2) : .clear))
            .modifier(HoverHighlight())
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .medium))
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .foregroundStyle(Color(nsColor: .windowBackgroundColor))
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(configuration.isPressed ? 0.75 : 0.9)))
    }
}

struct OutlineButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .medium))
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 8).fill(configuration.isPressed ? Theme.muted : .clear))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.borderStrong, lineWidth: 1))
            .contentShape(RoundedRectangle(cornerRadius: 8))
    }
}

struct HoverHighlight: ViewModifier {
    @ViewState private var hover = false
    func body(content: Content) -> some View {
        content
            .background(RoundedRectangle(cornerRadius: 7).fill(hover ? Theme.muted : .clear))
            .onHover { hover = $0 }
            .animation(.easeOut(duration: 0.12), value: hover)
    }
}

// MARK: - Misc

struct SectionLabel: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 10, weight: .semibold))
            .tracking(0.6)
            .foregroundStyle(.secondary)
    }
}

struct ProgressLine: View {
    let done: Int
    let total: Int
    var color: Color = .accentColor
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.muted.opacity(2))
                Capsule().fill(color)
                    .frame(width: total == 0 ? 0 : g.size.width * CGFloat(done) / CGFloat(total))
            }
        }
        .frame(height: 4)
        .animation(.spring(duration: 0.35), value: done)
    }
}

struct CheckCircle: View {
    let done: Bool
    var color: Color = .accentColor
    var size: CGFloat = 16
    var body: some View {
        ZStack {
            Circle().strokeBorder(done ? color : Theme.borderStrong, lineWidth: 1.5)
            if done {
                Circle().fill(color)
                Image(systemName: "checkmark").font(.system(size: size * 0.55, weight: .bold)).foregroundStyle(.white)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .frame(width: size, height: size)
        .animation(.spring(duration: 0.25, bounce: 0.4), value: done)
    }
}


/// `@State` became a compiler macro in the macOS 27 SDK whose plugin ships only with Xcode.
/// This alias uses the classic property wrapper, so the app builds with the Command Line Tools alone.
typealias ViewState<Value> = SwiftUI.State<Value>

/// ScrollView that can be turned off (ImageRenderer cannot draw scroll views).
struct MaybeScroll<Content: View>: View {
    var scrolls = true
    @ViewBuilder let content: () -> Content
    var body: some View {
        if scrolls { ScrollView { content() } } else { content() }
    }
}
