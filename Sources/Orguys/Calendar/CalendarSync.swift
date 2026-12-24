import Foundation
import OrguysCore

/// Reads Google Calendar events into orguys and writes timeboxed tasks back as all-day events.
@MainActor
@Observable
final class CalendarSync {
    enum Status: Equatable { case idle, connecting, syncing, error(String) }

    private(set) var status: Status = .idle
    @ObservationIgnored let auth = GoogleAuth()
    @ObservationIgnored let store: AppStore
    @ObservationIgnored private var exportTask: Task<Void, Never>?
    @ObservationIgnored private var timer: Timer?

    init(store: AppStore) {
        self.store = store
        store.onTasksChanged = { [weak self] in self?.scheduleExport() }
        timer = Timer.scheduledTimer(withTimeInterval: 15 * 60, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.sync() }
        }
        timer?.tolerance = 3 * 60 // lets macOS bundle the wake-up with others (energy)
        if store.data.calendar.isConnected {
            Task { await sync() }
        }
    }

    var settings: CalendarSettings { store.data.calendar }
    var isBusy: Bool { status == .syncing || status == .connecting }

    // MARK: Connect

    func connect(clientID: String, clientSecret: String) async {
        let id = clientID.trimmingCharacters(in: .whitespacesAndNewlines)
        let secret = clientSecret.trimmingCharacters(in: .whitespacesAndNewlines)
        store.updateCalendar { $0.clientID = id }
        if !secret.isEmpty { auth.clientSecret = secret }
        // Clicking „Verbinden“ is the permission for Google Calendar to use the internet.
        store.setNetwork(.googleCalendar, true)
        status = .connecting
        do {
            try await auth.authorize(clientID: id)
            let calendars = try await api().calendars()
            store.updateCalendar { s in
                s.isConnected = true
                s.calendars = calendars
                if let primary = calendars.first(where: \.isPrimary) {
                    s.accountHint = primary.id
                    if s.readCalendarIDs.isEmpty { s.readCalendarIDs = calendars.map(\.id) }
                    if s.exportCalendarID == "primary" { s.exportCalendarID = primary.id }
                }
            }
            status = .idle
            await sync()
        } catch {
            status = .error(error.localizedDescription)
        }
    }

    func cancelConnect() {
        auth.cancelPendingAuthorization()
    }

    func disconnect() async {
        await auth.disconnect()
        store.updateCalendar { s in
            s.isConnected = false
            s.calendars = []
            s.accountHint = ""
        }
        store.setEvents([], fromMac: false)
        status = .idle
    }

    func refreshCalendarList() async {
        do {
            let calendars = try await api().calendars()
            store.updateCalendar { $0.calendars = calendars }
        } catch { status = .error(error.localizedDescription) }
    }

    // MARK: Sync

    var isAllowed: Bool { store.data.network.googleCalendar }

    func sync() async {
        guard settings.isConnected, isAllowed, !isBusy else { return }
        status = .syncing
        do {
            let api = try await api()
            try await includeNewCalendars(api)
            try await importEvents(api)
            try await exportTasks(api)
            store.updateCalendar { $0.lastSync = Date() }
            status = .idle
        } catch GoogleError.notConnected {
            store.updateCalendar { $0.isConnected = false }
            status = .error("Google-Anmeldung abgelaufen. Bitte neu verbinden.")
        } catch {
            status = .error(error.localizedDescription)
        }
    }

    /// Debounced export after task edits.
    func scheduleExport() {
        guard settings.isConnected, settings.autoExport, isAllowed else { return }
        exportTask?.cancel()
        exportTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled, let self, !self.isBusy else { return }
            self.status = .syncing
            do {
                try await self.exportTasks(try await self.api())
                self.status = .idle
            } catch {
                self.status = .error(error.localizedDescription)
            }
        }
    }

    func api() async throws -> GoogleCalendarAPI {
        let token = try await auth.validAccessToken(clientID: settings.clientID)
        return GoogleCalendarAPI(token: token)
    }

    /// Reads every calendar of the account, not only the primary one (a "Masterarbeit" calendar would stay empty
    /// otherwise): once for calendars chosen earlier, and from then on for each calendar that newly appears.
    /// Unticking a calendar in the settings still works; it stays off.
    private func includeNewCalendars(_ api: GoogleCalendarAPI) async throws {
        let fresh = try await api.calendars()
        let key = "calendars.readAll.v1"
        let migrated = UserDefaults.standard.bool(forKey: key)
        let known = Set(settings.calendars.map(\.id))
        store.updateCalendar { s in
            s.calendars = fresh
            for c in fresh where !migrated || !known.contains(c.id) {
                if !s.readCalendarIDs.contains(c.id) { s.readCalendarIDs.append(c.id) }
            }
            s.readCalendarIDs.removeAll { id in !fresh.contains { $0.id == id } }
        }
        UserDefaults.standard.set(true, forKey: key)
    }

    private func importEvents(_ api: GoogleCalendarAPI) async throws {
        let now = Date()
        let from = Cal.add(days: -30, to: Cal.day(now))
        let to = Cal.add(days: 180, to: Cal.day(now))
        var all: [CalendarEvent] = []
        for id in settings.readCalendarIDs {
            let color = settings.calendars.first { $0.id == id }?.colorHex
            all += try await api.events(calendarID: id, from: from, to: to, calendarColor: color)
        }
        store.setEvents(all, fromMac: false)
    }

    private func exportTasks(_ api: GoogleCalendarAPI) async throws {
        let cal = settings.exportCalendarID.isEmpty ? "primary" : settings.exportCalendarID
        let color = settings.exportColorID

        // Deleted tasks
        let pending = settings.pendingDeletes
        for ev in pending { try? await api.deleteEvent(calendarID: cal, eventID: ev) }
        if !pending.isEmpty { store.updateCalendar { $0.pendingDeletes.removeAll { pending.contains($0) } } }

        for t in store.data.tasks {
            // Tasks that came from a Google event are never written back (that would duplicate the event).
            let wanted = t.exportToCalendar && t.interval != nil && t.sourceEventID == nil
            // A project tied to a Google colour exports its tasks in that colour.
            let rootProject = store.data.projects.first { $0.id == t.projectID }
            let taskColor = store.data.colorID(of: t) ?? rootProject?.googleColorID ?? color
            if wanted {
                let fp = t.exportFingerprint + "|" + taskColor + "|" + cal
                guard t.googleEventID == nil || t.exportedFingerprint != fp else { continue }
                let id = try await api.upsert(task: t, calendarID: cal, colorID: taskColor)
                store.markExported(t.id, eventID: id, fingerprint: fp)
            } else if let ev = t.googleEventID {
                try? await api.deleteEvent(calendarID: cal, eventID: ev)
                store.markExported(t.id, eventID: nil, fingerprint: nil)
            }
        }
    }

    /// Marks every task that has a timebox for export (one click "alles exportieren").
    func exportAllTimeboxed() async {
        for t in store.data.tasks where t.interval != nil && !t.exportToCalendar {
            store.update(t.id) { $0.exportToCalendar = true }
        }
        await sync()
    }
}

// MARK: - REST client

struct GoogleCalendarAPI {
    let token: String
    private let base = "https://www.googleapis.com/calendar/v3"

    private func request(_ path: String, method: String = "GET", query: [URLQueryItem] = [], body: Any? = nil) async throws -> Data {
        var c = URLComponents(string: base + path)!
        if !query.isEmpty { c.queryItems = query }
        var req = URLRequest(url: c.url!)
        req.httpMethod = method
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if let body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (data, http) = try await GoogleHTTP.send(req)
        guard (200..<300).contains(http.statusCode) else {
            if http.statusCode == 401 { throw GoogleError.notConnected }
            throw GoogleError.http(http.statusCode, Self.message(data))
        }
        return data
    }

    static func message(_ data: Data) -> String {
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let err = obj["error"] as? [String: Any], let msg = err["message"] as? String { return msg }
        return String(data: data, encoding: .utf8) ?? ""
    }

    private static func enc(_ s: String) -> String {
        s.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.subtracting(CharacterSet(charactersIn: "/@#"))) ?? s
    }

    func calendars() async throws -> [GoogleCalendarInfo] {
        let data = try await request("/users/me/calendarList", query: [.init(name: "maxResults", value: "250")])
        let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let items = obj?["items"] as? [[String: Any]] ?? []
        return items.compactMap { i in
            guard let id = i["id"] as? String else { return nil }
            let role = i["accessRole"] as? String ?? "reader"
            return GoogleCalendarInfo(id: id, name: (i["summaryOverride"] ?? i["summary"]) as? String ?? id,
                                      colorHex: i["backgroundColor"] as? String,
                                      isPrimary: i["primary"] as? Bool ?? false,
                                      canWrite: role == "owner" || role == "writer")
        }
        .sorted { ($0.isPrimary ? 0 : 1, $0.name) < ($1.isPrimary ? 0 : 1, $1.name) }
    }

    func events(calendarID: String, from: Date, to: Date, calendarColor: String?) async throws -> [CalendarEvent] {
        let iso = ISO8601DateFormatter()
        var out: [CalendarEvent] = []
        var pageToken: String?
        repeat {
            var q: [URLQueryItem] = [
                .init(name: "timeMin", value: iso.string(from: from)),
                .init(name: "timeMax", value: iso.string(from: to)),
                .init(name: "singleEvents", value: "true"),
                .init(name: "orderBy", value: "startTime"),
                .init(name: "maxResults", value: "250"),
            ]
            if let pageToken { q.append(.init(name: "pageToken", value: pageToken)) }
            let data = try await request("/calendars/\(Self.enc(calendarID))/events", query: q)
            let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            for i in obj?["items"] as? [[String: Any]] ?? [] {
                if let e = Self.event(i, calendarID: calendarID, calendarColor: calendarColor) { out.append(e) }
            }
            pageToken = obj?["nextPageToken"] as? String
        } while pageToken != nil
        return out
    }

    /// Creates or changes an ordinary event and returns it as Google stored it.
    func saveEvent(_ d: EventDraft, color: String?) async throws -> CalendarEvent {
        // PATCH merges objects, so the unused kind of date has to be cleared explicitly.
        func when(_ date: Date) -> [String: Any] {
            d.allDay ? ["date": Self.dayFormatter.string(from: date), "dateTime": NSNull()]
                     : ["dateTime": Self.timeFormatter.string(from: date), "date": NSNull(), "timeZone": TimeZone.current.identifier]
        }
        var body: [String: Any] = ["summary": d.title, "start": when(d.realStart), "end": when(d.realEnd)]
        // Untouched long texts stay as they are: orguys only keeps the beginning of a description.
        if d.location != (d.original?.location ?? "") { body["location"] = d.location }
        if d.details != (d.original?.details ?? "") { body["description"] = d.details }
        let path = "/calendars/\(Self.enc(d.calendarID))/events"
        let data = if let o = d.original {
            try await request(path + "/\(Self.enc(o.id))", method: "PATCH", body: body)
        } else {
            try await request(path, method: "POST", body: body)
        }
        guard let i = try JSONSerialization.jsonObject(with: data) as? [String: Any], let e = Self.event(i, calendarID: d.calendarID, calendarColor: color) else {
            throw GoogleError.badResponse
        }
        return e
    }

    private static func event(_ i: [String: Any], calendarID: String, calendarColor: String?) -> CalendarEvent? {
        guard let id = i["id"] as? String, (i["status"] as? String) != "cancelled",
              let s = i["start"] as? [String: Any], let e = i["end"] as? [String: Any],
              let (start, allDay) = parse(s), let (end, _) = parse(e) else { return nil }
        let props = (i["extendedProperties"] as? [String: Any])?["private"] as? [String: Any]
        let colorID = i["colorId"] as? String
        var out = CalendarEvent(id: id, calendarID: calendarID, title: i["summary"] as? String ?? "(Ohne Titel)",
                                start: start, end: end, isAllDay: allDay,
                                colorHex: colorID.map { GoogleEventColor.byID($0).hex } ?? calendarColor,
                                isFromOrgize: props?["orgizeID"] != nil,
                                colorID: colorID,
                                location: (i["location"] as? String).map { String($0.prefix(300)) },
                                details: (i["description"] as? String).map { String($0.prefix(2000)) })
        let points = (i["conferenceData"] as? [String: Any])?["entryPoints"] as? [[String: Any]]
        out.link = i["hangoutLink"] as? String ?? points?.first { $0["entryPointType"] as? String == "video" }?["uri"] as? String
        return out
    }

    /// RFC 3339 with offset, for timed events ("2026-12-27T10:00:00+01:00").
    nonisolated(unsafe) private static let timeFormatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.timeZone = .current
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Cal.shared
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .current
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    private static func parse(_ d: [String: Any]) -> (Date, Bool)? {
        if let s = d["date"] as? String, let date = dayFormatter.date(from: s) { return (date, true) }
        if let s = d["dateTime"] as? String {
            let f = ISO8601DateFormatter()
            if let date = f.date(from: s) { return (date, false) }
            f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = f.date(from: s) { return (date, false) }
        }
        return nil
    }

    /// Creates or updates the event for a task (all-day, or timed when it has a slot). Returns the event id.
    func upsert(task t: TaskItem, calendarID: String, colorID: String) async throws -> String {
        guard let i = t.interval else { throw GoogleError.badResponse }
        let prefix: String = switch t.kind {
        case .milestone: "◆ "
        case .presentation: "◆ "
        case .deadline: "⚑ "
        default: ""
        }
        var description = t.exportText
        if !description.isEmpty { description += "\n\n" }
        description += "\(t.kind.label) · Priorität \(t.priority.label) · \(t.status.label)\nAus orguys exportiert."
        let body: [String: Any] = [
            "summary": prefix + (t.title.isEmpty ? "Ohne Titel" : t.title) + (t.isDone ? " ✓" : ""),
            "description": description,
            "start": t.slot.map { ["dateTime": Self.timeFormatter.string(from: $0.start)] } ?? ["date": Self.dayFormatter.string(from: i.start)],
            "end": t.slot.map { ["dateTime": Self.timeFormatter.string(from: $0.end)] } ?? ["date": Self.dayFormatter.string(from: Cal.add(days: 1, to: i.end))],
            "colorId": colorID,
            "transparency": "transparent",
            "extendedProperties": ["private": ["orgizeID": t.id.uuidString]],
        ]
        let path = "/calendars/\(Self.enc(calendarID))/events"
        if let existing = t.googleEventID {
            do {
                _ = try await request(path + "/\(Self.enc(existing))", method: "PATCH", body: body)
                return existing
            } catch GoogleError.http(let code, _) where code == 404 || code == 410 {
                // Event was deleted in Google: create it again below.
            }
        }
        let data = try await request(path, method: "POST", body: body)
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any], let id = obj["id"] as? String else {
            throw GoogleError.badResponse
        }
        return id
    }

    func deleteEvent(calendarID: String, eventID: String) async throws {
        do {
            _ = try await request("/calendars/\(Self.enc(calendarID))/events/\(Self.enc(eventID))", method: "DELETE")
        } catch GoogleError.http(let code, _) where code == 404 || code == 410 {
            // already gone
        }
    }
}
