import SwiftUI
import AppKit
import OrgizeCore

/// iOS-style design tokens.
///
/// Layout follows an 8 pt grid: every spacing, padding and size is a multiple of 4,
/// usually of 8. Pages use a 32 pt margin and 16 pt gutters; rows are 44 pt high.
enum Theme {
    // Grid
    static let xs: CGFloat = 4
    static let s: CGFloat = 8
    static let m: CGFloat = 12
    static let l: CGFloat = 16
    static let xl: CGFloat = 24
    static let xxl: CGFloat = 32
    static let page: CGFloat = 32      // page margin
    static let gutter: CGFloat = 16    // between cards
    static let row: CGFloat = 44       // list row height

    // Radii (continuous corners)
    static let radius: CGFloat = 18    // board nodes
    static let cardRadius: CGFloat = 24
    static let fieldRadius: CGFloat = 12

    // Colours
    static let accent = dynamic(light: "#FF9500", dark: "#FF9F0A")   // iOS orange, the primary colour
    static let green = dynamic(light: "#34C759", dark: "#30D158")
    static let border = Color.primary.opacity(0.07)
    static let borderStrong = Color.primary.opacity(0.16)
    static let muted = Color.primary.opacity(0.05)
    static let fill = Color.primary.opacity(0.06)
    static let mutedText = Color.secondary
    static let ring = accent

    /// Grouped background (iOS systemGroupedBackground).
    static let background = dynamic(light: "#F2F2F7", dark: "#000000")
    /// Cards on the grouped background (iOS secondarySystemGroupedBackground).
    static let cardColor = dynamic(light: "#FFFFFF", dark: "#1C1C1E")
    static var card: some ShapeStyle { cardColor }
    static var canvas: Color { background }

    static func dynamic(light: String, dark: String) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return NSColor(Color(hex: isDark ? dark : light))
        })
    }
}

/// Type scale, one step larger than macOS defaults (closer to iOS).
enum Typo {
    static let largeTitle = Font.system(size: 32, weight: .bold)
    static let title = Font.system(size: 22, weight: .bold)
    static let headline = Font.system(size: 17, weight: .semibold)
    static let body = Font.system(size: 15)
    static let callout = Font.system(size: 14)
    static let subhead = Font.system(size: 13)
    static let caption = Font.system(size: 12)
}

// MARK: - Surfaces

extension View {
    /// Liquid Glass for floating chrome only (tab bar, toolbars, panels). One per element.
    func glassPanel(radius: CGFloat = 20) -> some View {
        self.glassEffect(.regular, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
    }

    /// Solid iOS card: no border in light mode, a faint hairline in dark mode. Cheap to draw.
    func cardStyle(radius: CGFloat = Theme.radius, selected: Bool = false) -> some View {
        self
            .background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Theme.cardColor))
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(selected ? Theme.accent : Theme.border, lineWidth: selected ? 2 : 1)
            )
            .shadow(color: .black.opacity(selected ? 0.12 : 0.04), radius: selected ? 16 : 6, y: selected ? 8 : 2)
    }

    /// Page card: larger radius and padding, used on Start, Notizen, Einkauf.
    func pageCard() -> some View {
        self
            .padding(Theme.l)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).fill(Theme.cardColor))
    }
}

// MARK: - Page header (iOS large title)

struct PageHeader<Trailing: View>: View {
    let title: String
    var subtitle: String? = nil
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(alignment: .lastTextBaseline, spacing: Theme.m) {
            VStack(alignment: .leading, spacing: Theme.xs) {
                if let subtitle {
                    Text(subtitle.uppercased())
                        .font(.system(size: 13, weight: .semibold))
                        .tracking(0.4)
                        .foregroundStyle(Theme.accent)
                }
                Text(title).font(Typo.largeTitle)
            }
            Spacer(minLength: Theme.l)
            trailing()
        }
    }
}

extension PageHeader where Trailing == EmptyView {
    init(title: String, subtitle: String? = nil) {
        self.init(title: title, subtitle: subtitle) { EmptyView() }
    }
}

// MARK: - Badge

struct Badge: View {
    enum Style { case outline, soft(Color), solid(Color) }
    let text: String
    var systemImage: String? = nil
    var style: Style = .outline

    var body: some View {
        HStack(spacing: Theme.xs) {
            if let systemImage { Image(systemName: systemImage).imageScale(.small) }
            Text(text)
        }
        .font(.system(size: 12, weight: .medium))
        .lineLimit(1)
        .padding(.horizontal, Theme.s)
        .frame(height: 24)
        .foregroundStyle(foreground)
        .background(Capsule().fill(background))
    }

    private var foreground: Color {
        switch style {
        case .outline: .primary.opacity(0.75)
        case .soft(let c): c
        case .solid: .white
        }
    }
    private var background: Color {
        switch style {
        case .outline: Theme.fill
        case .soft(let c): c.opacity(0.14)
        case .solid(let c): c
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

/// Borderless icon / text button with a soft hover background.
struct GhostButtonStyle: ButtonStyle {
    var padding: CGFloat = 8
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(padding)
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(configuration.isPressed ? Theme.fill : .clear))
            .modifier(HoverHighlight())
    }
}

/// Filled orange capsule (iOS "borderedProminent").
struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 14, weight: .semibold))
            .padding(.horizontal, Theme.l)
            .frame(height: 36)
            .foregroundStyle(.white)
            .background(Capsule().fill(Theme.accent.opacity(configuration.isPressed ? 0.75 : 1)))
            .contentShape(Capsule())
    }
}

/// Tinted grey capsule (iOS "bordered").
struct OutlineButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .medium))
            .padding(.horizontal, Theme.m)
            .frame(height: 32)
            .background(Capsule().fill(Theme.fill.opacity(configuration.isPressed ? 2 : 1)))
            .contentShape(Capsule())
    }
}

/// Round glass button for floating chrome (36 pt, like iOS 26 toolbar buttons).
struct GlassCircleButtonStyle: ButtonStyle {
    var tint: Color? = nil
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(tint == nil ? Color.primary : Color.white)
            .frame(width: 36, height: 36)
            .background { if let tint { Circle().fill(tint) } }
            .glassEffect(.regular.interactive(), in: Circle())
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .animation(.spring(duration: 0.2), value: configuration.isPressed)
    }
}

struct HoverHighlight: ViewModifier {
    @ViewState private var hover = false
    func body(content: Content) -> some View {
        content
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(hover ? Theme.muted : .clear))
            .onHover { hover = $0 }
            .animation(.easeOut(duration: 0.12), value: hover)
    }
}

// MARK: - Misc

/// iOS section header: sentence case, semibold, secondary.
struct SectionLabel: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.secondary)
    }
}

struct ProgressLine: View {
    let done: Int
    let total: Int
    var color: Color = Theme.accent
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.fill)
                Capsule().fill(color)
                    .frame(width: total == 0 ? 0 : g.size.width * CGFloat(done) / CGFloat(total))
            }
        }
        .frame(height: 6)
        .animation(.spring(duration: 0.35), value: done)
    }
}

/// Round check box like iOS Reminders.
struct CheckCircle: View {
    let done: Bool
    var color: Color = Theme.accent
    var size: CGFloat = 22
    var ring: Color = Color.primary.opacity(0.28)
    var body: some View {
        ZStack {
            Circle().strokeBorder(done ? color : ring, lineWidth: 1.5)
            if done {
                Circle().fill(color)
                Image(systemName: "checkmark").font(.system(size: size * 0.5, weight: .bold)).foregroundStyle(.white)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .frame(width: size, height: size)
        .contentShape(Circle().inset(by: -6))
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
        if scrolls { ScrollView { content() }.scrollIndicators(.never) } else { content() }
    }
}
