import SwiftUI
import AppKit
import OrguysCore

/// Design tokens in the style of shadcn/ui (zinc neutrals, lime primary, beige instead of white in dark mode, Geist type).
///
/// Layout follows a 4/8 pt grid. Surfaces are flat with 1 pt borders and small radii;
/// motion is short (120–250 ms) and only on state changes, so the UI stays cheap to draw.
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
    static let row: CGFloat = 40       // list row height

    // Radii
    static let radius: CGFloat = 12    // board nodes
    static let cardRadius: CGFloat = 12
    static let fieldRadius: CGFloat = 8
    static let controlRadius: CGFloat = 8

    // Brand (assets/Logo.svg): green 0A2D14, lime D1E91F, beige ECECD4.
    /// The logo's beige, fixed in both modes (logo, island).
    static let brandBeige = Color(hex: "#ECECD4")
    /// "White" of the app: beige in dark mode, plain white in light mode.
    static let beige = dynamic(light: "#FFFFFF", dark: "#ECECD4")
    static let lime = Color(hex: "#D1E91F")
    static let brandGreen = Color(hex: "#0A2D14")

    // Colours (zinc scale; beige instead of white in dark mode)
    /// Highlight. Lime in dark mode; a darker olive lime in light mode so text and icons stay readable on white.
    static let accent = dynamic(light: "#5E6E00", dark: "#D1E91F")
    /// Text and icons on an `accent` fill.
    static let onAccent = dynamic(light: "#FFFFFF", dark: "#0A2D14")
    static let accentSoft = dynamic(light: "#F1F6D2", dark: "#1C2208")
    static let green = dynamic(light: "#16A34A", dark: "#22C55E")
    static let red = dynamic(light: "#DC2626", dark: "#EF4444")
    /// Time clashes (subtask outside its parent, task before its prerequisite).
    static let conflict = red
    static let border = dynamic(light: "#E4E4E7", dark: "#27272A")
    static let borderStrong = dynamic(light: "#D4D4D8", dark: "#3F3F46")
    /// Outline of an empty checkbox: 3 : 1 against cards, so the box can be seen.
    static let control = dynamic(light: "#8A8A93", dark: "#71717A")
    static let muted = dynamic(light: "#F4F4F5", dark: "#18181B")
    static let fill = dynamic(light: "#F4F4F5", dark: "#232326")
    static let mutedText = dynamic(light: "#71717A", dark: "#A3A391")
    static let foreground = dynamic(light: "#09090B", dark: "#ECECD4")
    static let ring = accent

    /// Main content background.
    static let background = dynamic(light: "#FFFFFF", dark: "#09090B")
    /// Sidebar / rail background.
    static let sidebar = dynamic(light: "#FAFAFA", dark: "#111113")
    /// Cards and popovers.
    static let cardColor = dynamic(light: "#FFFFFF", dark: "#141416")
    static var card: some ShapeStyle { cardColor }
    /// Board / cluster canvas.
    static let canvas = dynamic(light: "#FAFAFA", dark: "#0C0C0E")

    /// Tints of the logo beige, 50 (almost white) … 900 (almost black). 200 is the logo beige.
    enum Beige {
        static let s50 = Color(hex: "#FAFAF3"), s100 = Color(hex: "#F5F5E8"), s200 = Color(hex: "#ECECD4")
        static let s300 = Color(hex: "#DCDCBF"), s400 = Color(hex: "#C4C4A4"), s500 = Color(hex: "#A3A391")
        static let s600 = Color(hex: "#828272"), s700 = Color(hex: "#5F5F53"), s800 = Color(hex: "#3D3D35")
        static let s900 = Color(hex: "#22221D")
    }
    /// From pale lime to the logo green. 300 is the logo lime, 900 the logo green.
    enum Green {
        static let s50 = Color(hex: "#F7FBDF"), s100 = Color(hex: "#EEF6C0"), s200 = Color(hex: "#E2F08A")
        static let s300 = Color(hex: "#D1E91F"), s400 = Color(hex: "#B5CB12"), s500 = Color(hex: "#8FA10C")
        static let s600 = Color(hex: "#6B7A08"), s700 = Color(hex: "#4A5606"), s800 = Color(hex: "#163A12")
        static let s900 = Color(hex: "#0A2D14")
    }

    // Switches and sliders, built from the scales so the thumb always stands off its track.
    static let controlOnTrack = dynamic(light: "#6B7A08", dark: "#D1E91F")    // Green 600 / 300
    static let controlOnThumb = dynamic(light: "#FFFFFF", dark: "#0A2D14")    // white / Green 900
    static let controlOffTrack = dynamic(light: "#E4E4DA", dark: "#3D3D35")   // – / Beige 800
    static let controlOffEdge = dynamic(light: "#C4C4B8", dark: "#5F5F53")    // – / Beige 700
    static let controlOffThumb = dynamic(light: "#FFFFFF", dark: "#DCDCBF")   // white / Beige 300
    static let sliderKnob = dynamic(light: "#FFFFFF", dark: "#F5F5E8")        // white / Beige 100

    static func dynamic(light: String, dark: String) -> Color {
        // Resolved once: AppKit asks again for every view that is drawn, and reading the hex text each time adds up.
        dynamicNS(light: NSColor(Color(hex: light)), dark: NSColor(Color(hex: dark)))
    }

    /// Geist (the shadcn typeface) when installed, otherwise the system font.
    static let hasGeist: Bool = NSFontManager.shared.availableFontFamilies.contains("Geist")

    static let snappy = Animation.spring(duration: 0.22, bounce: 0.15)
    static let quick = Animation.easeOut(duration: 0.14)
}

extension Font {
    /// App font: Geist if available, else SF.
    static func ui(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        Theme.hasGeist ? .custom("Geist", size: size).weight(weight) : .system(size: size, weight: weight)
    }
}

/// Type scale.
enum Typo {
    static let largeTitle = Font.ui(28, .semibold)
    static let title = Font.ui(20, .semibold)
    static let headline = Font.ui(15, .semibold)
    static let body = Font.ui(15)
    static let callout = Font.ui(14)
    static let subhead = Font.ui(13)
    static let caption = Font.ui(12)
}

// MARK: - Surfaces

extension View {
    /// Floating surface (popover look): card colour, border, soft shadow.
    func glassPanel(radius: CGFloat = 12) -> some View {
        self
            .background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Theme.cardColor))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Theme.border))
            .shadow(color: .black.opacity(0.08), radius: 12, y: 4)
    }

    /// Board node / small card.
    func cardStyle(radius: CGFloat = Theme.radius, selected: Bool = false) -> some View {
        self
            .background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Theme.cardColor))
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(selected ? Theme.accent : Theme.border, lineWidth: selected ? 1.5 : 1)
            )
            .background(
                RoundedRectangle(cornerRadius: radius + 3, style: .continuous)
                    .stroke(Theme.accent.opacity(selected ? 0.22 : 0), lineWidth: 4)
                    .padding(-1)
            )
            .shadow(color: .black.opacity(selected ? 0.10 : 0.04), radius: selected ? 10 : 2, y: selected ? 4 : 1)
    }

    /// shadcn Card.
    func pageCard(padding: CGFloat = 20) -> some View {
        self
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).fill(Theme.cardColor))
            .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).strokeBorder(Theme.border))
            .shadow(color: .black.opacity(0.03), radius: 2, y: 1)
    }

    /// Hover: border gets stronger and the card lifts by 1 pt.
    func hoverLift(radius: CGFloat = Theme.cardRadius) -> some View { modifier(HoverLift(radius: radius)) }

    /// Fades + rises in once, staggered by `index`.
    func appear(_ index: Int = 0) -> some View { modifier(AppearIn(index: index)) }
}

struct HoverLift: ViewModifier {
    let radius: CGFloat
    @ViewState private var hover = false
    func body(content: Content) -> some View {
        content
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(Theme.borderStrong.opacity(hover ? 1 : 0)))
            .offset(y: hover ? -1 : 0)
            .shadow(color: .black.opacity(hover ? 0.06 : 0), radius: 8, y: 4)
            .onHover { hover = $0 }
            .animation(Theme.quick, value: hover)
    }
}

struct AppearIn: ViewModifier {
    let index: Int
    @ViewState private var shown = false
    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown ? 0 : 6)
            .onAppear {
                withAnimation(.easeOut(duration: 0.25).delay(min(Double(index), 10) * 0.03)) { shown = true }
            }
    }
}

// MARK: - Page header

struct PageHeader<Trailing: View>: View {
    let title: String
    var subtitle: String? = nil
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(alignment: .center, spacing: Theme.m) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(Typo.largeTitle).tracking(-0.4)
                if let subtitle {
                    Text(subtitle).font(Typo.callout).foregroundStyle(Theme.mutedText)
                        .contentTransition(.numericText())
                }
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
            if let systemImage { Image(systemName: systemImage).font(.system(size: 10, weight: .semibold)) }
            Text(text)
        }
        .font(.ui(12, .medium))
        .lineLimit(1)
        .padding(.horizontal, 7)
        .frame(height: 22)
        .foregroundStyle(foreground)
        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(background))
        .overlay {
            if case .outline = style {
                RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Theme.border)
            }
        }
    }

    private var foreground: Color {
        switch style {
        case .outline: Theme.foreground.opacity(0.8)
        case .soft(let c): c
        case .solid: Theme.beige
        }
    }
    private var background: Color {
        switch style {
        case .outline: .clear
        case .soft(let c): c.opacity(0.12)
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

/// Counter pill used in lists (e.g. "10").
struct CountPill: View {
    let n: Int
    var active = false
    var body: some View {
        Text("\(n)")
            .font(.ui(12, .medium)).monospacedDigit()
            .contentTransition(.numericText())
            .padding(.horizontal, 6)
            .frame(minWidth: 22, minHeight: 20)
            .background(RoundedRectangle(cornerRadius: 6).fill(active ? Theme.borderStrong : Theme.fill))
            .animation(Theme.snappy, value: n)
    }
}

// MARK: - Buttons

/// shadcn "ghost": no border, muted background on hover.
struct GhostButtonStyle: ButtonStyle {
    var padding: CGFloat = 8
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(padding)
            .contentShape(RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous))
            .background(RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous)
                .fill(configuration.isPressed ? Theme.fill : .clear))
            .modifier(HoverHighlight())
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(Theme.quick, value: configuration.isPressed)
    }
}

/// shadcn "default": filled primary.
struct PrimaryButtonStyle: ButtonStyle {
    var height: CGFloat = 36
    func makeBody(configuration: Configuration) -> some View {
        PrimaryBody(configuration: configuration, height: height)
    }
    private struct PrimaryBody: View {
        let configuration: Configuration
        let height: CGFloat
        @Environment(\.isEnabled) private var enabled
        @ViewState private var hover = false
        var body: some View {
            configuration.label
                .font(.ui(14, .medium))
                .padding(.horizontal, Theme.l)
                .frame(height: height)
                .foregroundStyle(Theme.onAccent)
                .background(RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous)
                    .fill(Theme.accent.opacity(configuration.isPressed ? 0.8 : hover ? 0.9 : 1)))
                .contentShape(RoundedRectangle(cornerRadius: Theme.controlRadius))
                .opacity(enabled ? 1 : 0.5)
                .scaleEffect(configuration.isPressed ? 0.97 : 1)
                .onHover { hover = $0 }
                .animation(Theme.quick, value: configuration.isPressed)
                .animation(Theme.quick, value: hover)
        }
    }
}

/// shadcn "outline": bordered, hover muted.
struct OutlineButtonStyle: ButtonStyle {
    var height: CGFloat = 32
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.ui(13, .medium))
            .padding(.horizontal, Theme.m)
            .frame(height: height)
            .background(RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous)
                .fill(configuration.isPressed ? Theme.fill : Theme.cardColor))
            .modifier(HoverHighlight())
            .overlay(RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous).strokeBorder(Theme.border))
            .contentShape(RoundedRectangle(cornerRadius: Theme.controlRadius))
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(Theme.quick, value: configuration.isPressed)
    }
}

/// Square icon button (outline; `tint` makes it a filled primary button).
struct GlassCircleButtonStyle: ButtonStyle {
    var tint: Color? = nil
    var size: CGFloat = 32
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(tint == nil ? Theme.foreground : Theme.onAccent)
            .frame(width: size, height: size)
            .background(RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous)
                .fill(tint ?? (configuration.isPressed ? Theme.fill : Theme.cardColor)))
            .modifier(HoverHighlight(enabled: tint == nil))
            .overlay(RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous)
                .strokeBorder(tint == nil ? Theme.border : .clear))
            .contentShape(RoundedRectangle(cornerRadius: Theme.controlRadius))
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .animation(Theme.quick, value: configuration.isPressed)
    }
}

typealias IconButtonStyle = GlassCircleButtonStyle

struct HoverHighlight: ViewModifier {
    var enabled = true
    @ViewState private var hover = false
    func body(content: Content) -> some View {
        content
            .background(RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous)
                .fill(hover && enabled ? Theme.fill : .clear))
            .onHover { hover = $0 }
            .animation(Theme.quick, value: hover)
    }
}

// MARK: - Segmented control (shadcn Tabs)

struct SegmentedTabs<T: Hashable>: View {
    let items: [(T, String)]
    @Binding var selection: T
    var fill = true
    @Namespace private var ns

    var body: some View {
        HStack(spacing: 2) {
            ForEach(items, id: \.0) { item in
                let on = item.0 == selection
                Button { withAnimation(Theme.snappy) { selection = item.0 } } label: {
                    Text(item.1)
                        .font(.ui(13, .medium))
                        .foregroundStyle(on ? Theme.foreground : Theme.mutedText)
                        .frame(maxWidth: fill ? .infinity : nil)
                        .padding(.horizontal, fill ? 0 : Theme.m)
                        .frame(height: 28)
                        .background {
                            if on {
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(Theme.cardColor)
                                    .shadow(color: .black.opacity(0.08), radius: 1.5, y: 1)
                                    .matchedGeometryEffect(id: "seg", in: ns)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous).fill(Theme.fill))
    }
}

// MARK: - Inputs

/// shadcn Input look for a plain TextField.
struct FieldBox: ViewModifier {
    var height: CGFloat = 36
    var focused = false
    func body(content: Content) -> some View {
        content
            .textFieldStyle(.plain)
            .font(.ui(14))
            .padding(.horizontal, Theme.m)
            .frame(height: height)
            .background(RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous).fill(Theme.cardColor))
            .overlay(RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous)
                .strokeBorder(focused ? Theme.accent.opacity(0.8) : Theme.border, lineWidth: focused ? 1.5 : 1))
            .animation(Theme.quick, value: focused)
    }
}

extension View {
    func fieldBox(height: CGFloat = 36, focused: Bool = false) -> some View { modifier(FieldBox(height: height, focused: focused)) }
}

/// Search field with a magnifier (sidebar style).
struct SearchField: View {
    var prompt = "Suchen …"
    @Binding var text: String
    @FocusState private var focused: Bool
    var body: some View {
        HStack(spacing: Theme.s) {
            Image(systemName: "magnifyingglass").font(.system(size: 13)).foregroundStyle(Theme.mutedText)
            TextField(prompt, text: $text).textFieldStyle(.plain).focused($focused)
            if !text.isEmpty {
                Button { text = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.mutedText) }
                    .buttonStyle(.plain)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .font(.ui(14))
        .padding(.horizontal, Theme.m)
        .frame(height: 36)
        .background(RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous).fill(Theme.cardColor))
        .overlay(RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous)
            .strokeBorder(focused ? Theme.accent.opacity(0.8) : Theme.border, lineWidth: focused ? 1.5 : 1))
        .animation(Theme.quick, value: focused)
        .animation(Theme.quick, value: text.isEmpty)
    }
}

// MARK: - Misc

/// Small muted label above groups (sidebar "Platform", "System").
struct SectionLabel: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text)
            .font(.ui(12, .medium))
            .foregroundStyle(Theme.mutedText)
    }
}

struct ProgressLine: View {
    let done: Int
    let total: Int
    var color: Color = Theme.accent
    var height: CGFloat = 6
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.borderStrong)
                Capsule().fill(color)
                    .frame(width: total == 0 ? 0 : g.size.width * CGFloat(done) / CGFloat(total))
            }
        }
        .frame(height: height)
        .animation(.spring(duration: 0.4, bounce: 0.1), value: done)
    }
}

/// shadcn checkbox: rounded square, the tick draws itself in.
struct CheckCircle: View {
    let done: Bool
    var color: Color = Theme.accent
    var size: CGFloat = 20
    var ring: Color = Theme.control
    var tick: Color = Theme.onAccent
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                .fill(done ? color : Color.clear)
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                .strokeBorder(done ? color : ring, lineWidth: 1.5)
            TickShape()
                .trim(from: 0, to: done ? 1 : 0)
                .stroke(tick, style: StrokeStyle(lineWidth: max(1.6, size * 0.1), lineCap: .round, lineJoin: .round))
                .frame(width: size * 0.52, height: size * 0.4)
        }
        .frame(width: size, height: size)
        .contentShape(Rectangle().inset(by: -6))
        .animation(.spring(duration: 0.3, bounce: 0.35), value: done)
        // Fallback name for buttons that only consist of the box.
        .accessibilityElement().accessibilityLabel(done ? "Erledigt" : "Offen")
    }
}

struct TickShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.midY + r.height * 0.05))
        p.addLine(to: CGPoint(x: r.minX + r.width * 0.36, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        return p
    }
}

/// Small coloured square used for projects.
struct ProjectDot: View {
    let color: Color
    var size: CGFloat = 10
    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.3, style: .continuous).fill(color).frame(width: size, height: size)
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

// MARK: - Settings building blocks

/// shadcn "Switch". On: lime track, dark green thumb (dark mode) / olive track, white thumb (light).
/// Off: muted track with a clearly lighter thumb.
struct ShadSwitch: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        let on = configuration.isOn
        return Button { withAnimation(Theme.snappy) { configuration.isOn.toggle() } } label: {
            HStack(spacing: Theme.m) {
                configuration.label
                Spacer(minLength: Theme.m)
                Capsule()
                    .fill(on ? Theme.controlOnTrack : Theme.controlOffTrack)
                    .overlay(Capsule().strokeBorder(on ? Color.clear : Theme.controlOffEdge, lineWidth: 1))
                    .frame(width: 36, height: 20)
                    .overlay(alignment: on ? .trailing : .leading) {
                        Circle().fill(on ? Theme.controlOnThumb : Theme.controlOffThumb)
                            .frame(width: 16, height: 16).padding(2)
                            .shadow(color: .black.opacity(0.25), radius: 1.5, y: 1)
                    }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Slider in the switch's colours: muted track, lime fill, a plain round knob (no outline) like the system slider.
struct ShadSlider: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step: Double? = nil
    @ViewState private var dragging = false

    var body: some View {
        GeometryReader { g in
            let w = g.size.width, thumb: CGFloat = 18
            let span = range.upperBound - range.lowerBound
            let f = span > 0 ? CGFloat((value - range.lowerBound) / span) : 0
            let x = (w - thumb) * min(max(f, 0), 1)
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.controlOffTrack)
                    .overlay(Capsule().strokeBorder(Theme.controlOffEdge, lineWidth: 1))
                    .frame(height: 6)
                Capsule().fill(Theme.controlOnTrack).frame(width: x + thumb / 2, height: 6)
                Circle().fill(Theme.sliderKnob)
                    .frame(width: thumb, height: thumb)
                    .scaleEffect(dragging ? 1.1 : 1)
                    .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
                    .shadow(color: .black.opacity(0.12), radius: 0.5)
                    .offset(x: x)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { d in
                    dragging = true
                    let t = Double(min(max((d.location.x - thumb / 2) / max(w - thumb, 1), 0), 1))
                    var v = range.lowerBound + t * span
                    if let step, step > 0 { v = (v / step).rounded() * step }
                    value = min(max(v, range.lowerBound), range.upperBound)
                }
                .onEnded { _ in dragging = false })
            .animation(Theme.quick, value: dragging)
        }
        .frame(height: 20)
    }
}

/// One row on a settings card: title + muted description on the left, control on the right.
struct SettingRow<Control: View>: View {
    let title: String
    var detail: String? = nil
    @ViewBuilder var control: () -> Control
    var body: some View {
        HStack(alignment: .center, spacing: Theme.l) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.ui(14, .medium))
                if let detail {
                    Text(detail).font(.ui(13)).foregroundStyle(Theme.mutedText).fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: Theme.l)
            control()
        }
        .padding(.vertical, Theme.m)
    }
}

/// Titled card for a group of settings rows, separated by hairlines.
/// A settings box. Click its title to fold it away (remembered per box), e.g. once a setup is done.
struct SettingsCard<Content: View>: View {
    let title: String
    var subtitle: String? = nil
    @ViewBuilder var content: () -> Content
    @AppStorage private var collapsed: Bool
    @ViewState private var hover = false

    /// `faq`: help text you need once (how-tos, privacy notes): starts folded.
    init(title: String, faq: Bool = false, subtitle: String? = nil, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.subtitle = subtitle
        self.content = content
        _collapsed = AppStorage(wrappedValue: faq, "settings.collapsed." + title)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { withAnimation(Theme.snappy) { collapsed.toggle() } } label: {
                HStack(alignment: .top, spacing: Theme.s) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(title).font(Typo.headline)
                        if let subtitle, !collapsed {
                            Text(subtitle).font(.ui(13)).foregroundStyle(Theme.mutedText).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Spacer(minLength: Theme.s)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 11, weight: .semibold))
                        .rotationEffect(.degrees(collapsed ? -90 : 0))
                        .foregroundStyle(Theme.mutedText.opacity(hover || collapsed ? 1 : 0.45))
                        .padding(.top, 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hover = $0 }
            .help(collapsed ? "Aufklappen" : "Einklappen")
            .padding(.bottom, collapsed ? 0 : Theme.s)
            if !collapsed {
                Divider().overlay(Theme.border)
                Group(subviews: content()) { subs in
                    ForEach(subs.indices, id: \.self) { i in
                        subs[i]
                        if i < subs.count - 1 { Rectangle().fill(Theme.border).frame(height: 1) }
                    }
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .pageCard()
        .clipped()
    }
}

// MARK: - Window backdrop

extension Theme {
    /// Window-level surfaces: see-through so `AppBackdrop` shows; side panels slightly veiled.
    static let surface = dynamicNS(light: .clear, dark: .clear)
    static let sidebarSurface = dynamicNS(light: NSColor.white.withAlphaComponent(0.55), dark: NSColor.black.withAlphaComponent(0.35))
    static let canvasSurface = dynamicNS(light: .clear, dark: .clear)

    static func dynamicNS(light: NSColor, dark: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { a in a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light })
    }
}

/// App background. Dark mode: the app icon's gradient, darker and running diagonally
/// (deep logo green at the bottom left fading to black at the top right), with film grain.
/// Light mode: white with a light diagonal wash towards a pale lime.
struct AppBackdrop: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        if scheme == .dark {
            ZStack {
                LinearGradient(stops: [.init(color: Color(hex: "#021006"), location: 0),
                                       .init(color: Color(hex: "#010703"), location: 0.35),
                                       .init(color: .black, location: 0.75)],
                               startPoint: .bottomLeading, endPoint: .topTrailing)
                Image(decorative: Grain.window, scale: 2).resizable(resizingMode: .tile)
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)
        } else {
            LinearGradient(stops: [.init(color: Color(hex: "#F2F8C8"), location: 0),
                                   .init(color: Color(hex: "#F9FCE6"), location: 0.35),
                                   .init(color: .white, location: 0.8)],
                           startPoint: .bottomLeading, endPoint: .topTrailing)
                .ignoresSafeArea()
                .allowsHitTesting(false)
        }
    }
}

/// A 256×256 tile of deterministic monochrome noise (same recipe as the app icon's grain).
/// White with the noise as its transparency: looks exactly like grey noise blended with "screen", but the window
/// server can lay it over the page without a separate blending pass.
enum Grain {
    static let window = tile(0.05)
    static let island = tile(0.06)

    private static func tile(_ strength: Double) -> CGImage {
        let px = 256
        var seed: UInt64 = 0x9E3779B97F4A7C15
        var bytes = [UInt8](repeating: 0, count: px * px * 4)
        for i in 0..<px * px {
            seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17
            let a = UInt8((Double(UInt8(truncatingIfNeeded: seed >> 56)) * strength).rounded())
            for c in 0..<4 { bytes[i * 4 + c] = a } // premultiplied white
        }
        let provider = CGDataProvider(data: Data(bytes) as CFData)!
        return CGImage(width: px, height: px, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: px * 4,
                       space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
    }
}

// MARK: - Loading, skeletons, hover icons

/// Lime arc that spins; replaces the system spinner so loading matches the brand.
struct LoadingSpinner: View {
    var size: CGFloat = 14
    var color: Color = Theme.accent
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30)) { tl in
            let t = tl.date.timeIntervalSinceReferenceDate
            ZStack {
                Circle().stroke(color.opacity(0.18), lineWidth: max(1.5, size * 0.14))
                Circle().trim(from: 0, to: 0.28 + 0.22 * (sin(t * 2.4) + 1) / 2)
                    .stroke(color, style: StrokeStyle(lineWidth: max(1.5, size * 0.14), lineCap: .round))
                    .rotationEffect(.radians(t * 5.2))
            }
        }
        .frame(width: size, height: size)
        .accessibilityLabel("Lädt")
    }
}

/// A soft highlight band that sweeps across the view (skeletons, "thinking" text).
struct Shimmer: ViewModifier {
    var active = true
    func body(content: Content) -> some View {
        content.overlay {
            if active {
                TimelineView(.animation(minimumInterval: 1 / 30)) { tl in
                    GeometryReader { g in
                        let w = g.size.width
                        let p = CGFloat(tl.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.5) / 1.5)
                        LinearGradient(colors: [.clear, Theme.Beige.s50.opacity(0.10), .clear],
                                       startPoint: .leading, endPoint: .trailing)
                            .frame(width: max(w * 0.5, 80))
                            .offset(x: -max(w * 0.5, 80) + p * (w + max(w * 0.5, 80)))
                    }
                }
                .mask(content)
                .allowsHitTesting(false)
            }
        }
    }
}

extension View {
    func shimmer(_ active: Bool = true) -> some View { modifier(Shimmer(active: active)) }
}

/// Grey placeholder block with a shimmer, for content that is still loading.
struct SkeletonBlock: View {
    var width: CGFloat? = nil
    var height: CGFloat = 12
    var radius: CGFloat = 6
    var body: some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .fill(Theme.fill)
            .frame(width: width, height: height)
            .frame(maxWidth: width == nil ? .infinity : nil, alignment: .leading)
            .shimmer()
    }
}

/// A few text-line placeholders; the last one is shorter, like a paragraph.
struct SkeletonLines: View {
    var count = 3
    var height: CGFloat = 10
    var body: some View {
        GeometryReader { g in
            VStack(alignment: .leading, spacing: height * 0.8) {
                ForEach(0..<count, id: \.self) { i in
                    SkeletonBlock(width: g.size.width * (i == count - 1 ? 0.55 : (i % 2 == 0 ? 1 : 0.85)), height: height, radius: height / 2)
                }
            }
        }
        .frame(height: CGFloat(count) * height * 1.8 - height * 0.8)
    }
}

/// SF Symbol that redraws itself when `hover` turns on (SF Symbols "Draw"): layer by layer in the
/// symbol's own order, so e.g. the calendar draws its outline first and then the details one after another.
/// Symbols without draw data fall back to a short fade.
struct HoverIcon: View {
    let symbol: String
    var hover: Bool
    var size: CGFloat = 15
    var tint: Color = Theme.mutedText
    /// Draws the symbol on a small tinted tile (home cards and stat tiles).
    var tile = true
    @ViewState private var shown = true
    var body: some View {
        let accent = tint == Theme.mutedText ? Theme.accent : tint
        ZStack {
            if shown {
                Image(systemName: symbol)
                    .font(.system(size: size, weight: .medium))
                    .foregroundStyle(hover ? accent : tint)
                    .transition(.symbolEffect(.drawOn.individually, options: .speed(IconDraw.speed)))
            }
        }
        .frame(width: size + 15, height: size + 15)
        .background {
            if tile {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(accent.opacity(hover ? 0.16 : 0.08))
            }
        }
        .animation(Theme.quick, value: hover)
        .onChange(of: hover) { _, on in if on { IconDraw.redraw($shown) } }
    }
}

/// Hover redraw of SF Symbols: hide at once, then draw back on layer by layer.
enum IconDraw {
    /// Below 1 = slower than the system default; each layer finishes before the next one starts.
    static let speed: Double = 1.1

    @MainActor static func redraw(_ shown: Binding<Bool>) {
        var t = Transaction(); t.disablesAnimations = true
        withTransaction(t) { shown.wrappedValue = false }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(16))
            withAnimation(.default) { shown.wrappedValue = true }
        }
    }
}
