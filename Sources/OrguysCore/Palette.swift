import SwiftUI
import AppKit

public extension Color {
    init(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#") { s.removeFirst() }
        var v: UInt64 = 0
        Scanner(string: s).scanHexInt64(&v)
        let r, g, b, a: Double
        if s.count == 8 {
            r = Double((v >> 24) & 0xFF) / 255; g = Double((v >> 16) & 0xFF) / 255
            b = Double((v >> 8) & 0xFF) / 255; a = Double(v & 0xFF) / 255
        } else {
            r = Double((v >> 16) & 0xFF) / 255; g = Double((v >> 8) & 0xFF) / 255
            b = Double(v & 0xFF) / 255; a = 1
        }
        self.init(.sRGB, red: r, green: g, blue: b, opacity: a)
    }
}

/// Colors from the Gantt reference (Figma "Methodensammlung – Gantt Chart").
public enum Palette {
    /// Brand (assets/Logo.svg): beige replaces white in dark mode, lime is the highlight.
    public static let beige = Color(nsColor: NSColor(name: nil) { a in
        NSColor(Color(hex: a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? "#ECECD4" : "#FFFFFF"))
    })
    /// Lime in dark mode, darker olive lime in light mode (readable on light backgrounds).
    public static let accent = Color(nsColor: NSColor(name: nil) { a in
        NSColor(Color(hex: a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? "#D1E91F" : "#5E6E00"))
    })
    public static let level1 = Color(hex: "#7F14F0")     // Gesamttask (purple)
    public static let level2 = Color(hex: "#FFCD29")     // Subtask (yellow)
    public static let level3 = Color(hex: "#FFE299")     // Sub-subtask (light yellow)
    public static let appointment = Color(hex: "#66D575")// Termin (green)
    public static let review = Color(hex: "#FFA629")     // Review (orange)
    public static let deadline = Color(hex: "#F24822")   // Abgabe / Meilenstein (red)
    public static let presentation = Color(hex: "#0D99FF")
    /// Saturday/Sunday columns: a light wash that stays visible in light and dark mode.
    public static let weekend = Color.primary.opacity(0.085)
    /// Weekend cell in the day header (a touch stronger than the column).
    public static let weekendHeader = Color.primary.opacity(0.13)
    public static let holiday = Color(hex: "#F24822").opacity(0.13) // BW holidays: soft red in light and dark
    public static let phase = Color(hex: "#DCCCFF").opacity(0.55)
    public static let today = Color(hex: "#F24822")

    /// Bar / accent color for a task, by kind and nesting depth.
    public static func color(kind: TaskKind, depth: Int, hasChildren: Bool) -> Color {
        switch kind {
        case .milestone, .deadline: return deadline
        case .presentation: return presentation
        case .appointment: return appointment
        case .review: return review
        case .phase: return Color(hex: "#B69CFF")
        case .task:
            if depth == 0 && hasChildren { return level1 }
            return depth <= 1 ? level2 : level3
        }
    }

    public static let priority: [Priority: Color] = [
        .low: Color(hex: "#A1A1AA"),
        .normal: Color(hex: "#3B82F6"),
        .high: Color(hex: "#F59E0B"),
        .urgent: Color(hex: "#EF4444"),
    ]

    /// Avatar background colors (muted, readable with white monograms).
    public static let avatars: [Color] = [
        "#6366F1", "#0EA5E9", "#14B8A6", "#22C55E", "#EAB308",
        "#F97316", "#EF4444", "#EC4899", "#A855F7", "#64748B",
    ].map { Color(hex: $0) }

    public static func avatar(_ index: Int) -> Color { avatars[((index % avatars.count) + avatars.count) % avatars.count] }
}

/// Diamond marker used for milestones and presentations.
public struct Diamond: Shape {
    public init() {}
    public func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.midX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.midY))
        p.addLine(to: CGPoint(x: r.midX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.midY))
        p.closeSubpath()
        return p
    }
}

/// Small shape that represents a task kind (diamond for markers, circle for appointments, rounded bar otherwise).
public struct KindGlyph: View {
    let kind: TaskKind
    let color: Color
    let size: CGFloat
    public init(kind: TaskKind, color: Color, size: CGFloat = 12) {
        self.kind = kind; self.color = color; self.size = size
    }
    public var body: some View {
        Group {
            switch kind {
            case .milestone, .presentation:
                Diamond().fill(color).overlay(Diamond().stroke(Palette.beige.opacity(0.9), lineWidth: size * 0.1))
            case .appointment:
                Circle().fill(color)
            default:
                RoundedRectangle(cornerRadius: size * 0.3).fill(color)
            }
        }
        .frame(width: size, height: size)
    }
}

public struct MonogramAvatar: View {
    let person: Person
    let size: CGFloat
    public init(_ person: Person, size: CGFloat = 22) { self.person = person; self.size = size }
    public var body: some View {
        Text(person.monogram)
            .font(.system(size: size * 0.4, weight: .semibold, design: .rounded))
            .foregroundStyle(Palette.beige)
            .frame(width: size, height: size)
            .background(Circle().fill(Palette.avatar(person.colorIndex).gradient))
            .overlay(Circle().strokeBorder(.background, lineWidth: max(1, size * 0.08)))
            .help(person.name)
    }
}

public struct AvatarStack: View {
    let people: [Person]
    let size: CGFloat
    let max: Int
    public init(_ people: [Person], size: CGFloat = 22, max: Int = 4) {
        self.people = people; self.size = size; self.max = max
    }
    public var body: some View {
        HStack(spacing: -size * 0.3) {
            ForEach(people.prefix(max)) { MonogramAvatar($0, size: size) }
            if people.count > max {
                Text("+\(people.count - max)")
                    .font(.system(size: size * 0.38, weight: .semibold, design: .rounded))
                    .frame(width: size, height: size)
                    .background(Circle().fill(.quaternary))
            }
        }
    }
}
