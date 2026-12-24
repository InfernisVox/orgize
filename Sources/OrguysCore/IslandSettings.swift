import Foundation

/// Everything about the island the user can adjust: where it sits, how big it is, what it shows, how it opens.
public struct IslandSettings: Codable, Hashable, Sendable {
    public enum Placement: String, Codable, CaseIterable, Sendable { case top, floating }
    public enum Display: String, Codable, CaseIterable, Sendable { case automatic, main, builtIn }
    public enum Trigger: String, Codable, CaseIterable, Sendable { case hover, click }
    public enum Wing: String, Codable, CaseIterable, Sendable { case openCount, nextDue, todayProgress, music, none }
    /// `gradient`: black while closed (blends with the notch), orguys's green → black gradient with grain when open.
    public enum Look: String, Codable, CaseIterable, Sendable { case black, glass, gradient }

    /// Docked at the top edge (default: over the notch) or floating anywhere as a pill.
    public var placement: Placement = .top
    /// Top placement: horizontal position, -1 = far left, 0 = centre (notch), 1 = far right.
    public var topOffset: Double = 0
    /// Floating placement: centre of the island's top edge, as fractions of the screen's visible area (0…1).
    public var floatX: Double = 0.5
    public var floatY: Double = 0.8
    /// Expanded size in points.
    public var width: Double = 640
    public var height: Double = 250
    /// Width of each wing beside the notch while collapsed.
    public var wingWidth: Double = 30
    public var cornerRadius: Double = 26
    public var display: Display = .automatic
    public var trigger: Trigger = .hover
    /// Seconds the pointer has to rest on the island before it opens (hover trigger).
    public var hoverDelay: Double = 0
    public var hideInFullscreen = true
    public var haptics = true
    public var leftWing: Wing = .openCount
    public var rightWing: Wing = .none
    public var showTasks = true
    public var showNotes = true
    public var notesFirst = false
    /// Shows what Music or Spotify is playing, with play/pause and skip.
    public var showMusic = false
    /// Row for files dropped on the island; only shown while something lies there.
    public var showShelf = true
    /// Counts down to the next appointment in the right wing, with "Beitreten" when open.
    public var showEvent = true
    /// Minutes before the start the countdown appears.
    public var eventLead = 15
    public var taskCount = 6
    public var look: Look = .black
    /// Look `gradient`: how strongly the green gradient shows when open (0 = black, 1 = full).
    public var gradientStrength: Double = 0.7

    public static let widthRange: ClosedRange<Double> = 420...980
    public static let heightRange: ClosedRange<Double> = 160...460
    public static let wingRange: ClosedRange<Double> = 0...90
    public static let cornerRange: ClosedRange<Double> = 10...40
    public static let delayRange: ClosedRange<Double> = 0...1
    public static let taskCountRange: ClosedRange<Int> = 2...10
    public static let leads = [5, 10, 15, 30, 60]
    public static let gradientRange: ClosedRange<Double> = 0.1...1

    public init() {}

    /// Values pulled back into their allowed ranges (protects against hand-edited data files).
    public var clamped: IslandSettings {
        var s = self
        s.topOffset = min(max(topOffset, -1), 1)
        s.floatX = min(max(floatX, 0), 1)
        s.floatY = min(max(floatY, 0), 1)
        s.width = min(max(width, Self.widthRange.lowerBound), Self.widthRange.upperBound)
        s.height = min(max(height, Self.heightRange.lowerBound), Self.heightRange.upperBound)
        s.wingWidth = min(max(wingWidth, Self.wingRange.lowerBound), Self.wingRange.upperBound)
        s.cornerRadius = min(max(cornerRadius, Self.cornerRange.lowerBound), Self.cornerRange.upperBound)
        s.hoverDelay = min(max(hoverDelay, Self.delayRange.lowerBound), Self.delayRange.upperBound)
        s.gradientStrength = min(max(gradientStrength, Self.gradientRange.lowerBound), Self.gradientRange.upperBound)
        s.eventLead = min(max(eventLead, 1), 120)
        s.taskCount = min(max(taskCount, Self.taskCountRange.lowerBound), Self.taskCountRange.upperBound)
        if !s.showTasks && !s.showNotes { s.showTasks = true }
        return s
    }

    /// True when the island sits exactly over the notch (centre of the top edge).
    public var centred: Bool { placement == .top && abs(topOffset) < 0.001 }

    /// Size and position settings back to the defaults, content and behaviour unchanged.
    public mutating func resetLayout() {
        let d = IslandSettings()
        placement = d.placement; topOffset = d.topOffset; floatX = d.floatX; floatY = d.floatY
        width = d.width; height = d.height; wingWidth = d.wingWidth; cornerRadius = d.cornerRadius
    }

    enum CodingKeys: String, CodingKey {
        case placement, topOffset, floatX, floatY, width, height, wingWidth, cornerRadius, display, trigger, hoverDelay
        case hideInFullscreen, haptics, leftWing, rightWing, showTasks, showNotes, notesFirst, showMusic, showShelf, taskCount, look, gradientStrength, showEvent, eventLead
    }

    /// Tolerant: every field is optional, unknown enum values fall back to the default.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = IslandSettings()
        func v<T: Decodable>(_ k: CodingKeys, _ fallback: T) -> T { ((try? c.decodeIfPresent(T.self, forKey: k)) ?? nil) ?? fallback }
        placement = v(.placement, d.placement); topOffset = v(.topOffset, d.topOffset)
        floatX = v(.floatX, d.floatX); floatY = v(.floatY, d.floatY)
        width = v(.width, d.width); height = v(.height, d.height)
        wingWidth = v(.wingWidth, d.wingWidth); cornerRadius = v(.cornerRadius, d.cornerRadius)
        display = v(.display, d.display); trigger = v(.trigger, d.trigger); hoverDelay = v(.hoverDelay, d.hoverDelay)
        showShelf = v(.showShelf, d.showShelf)
        hideInFullscreen = v(.hideInFullscreen, d.hideInFullscreen); haptics = v(.haptics, d.haptics)
        leftWing = v(.leftWing, d.leftWing); rightWing = v(.rightWing, d.rightWing)
        showTasks = v(.showTasks, d.showTasks); showNotes = v(.showNotes, d.showNotes); notesFirst = v(.notesFirst, d.notesFirst)
        showMusic = v(.showMusic, d.showMusic)
        taskCount = v(.taskCount, d.taskCount); look = v(.look, d.look)
        showEvent = v(.showEvent, d.showEvent); eventLead = v(.eventLead, d.eventLead)
        gradientStrength = v(.gradientStrength, d.gradientStrength)
        self = self.clamped
    }
}
