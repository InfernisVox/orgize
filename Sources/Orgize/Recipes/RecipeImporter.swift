import AppKit
import FoundationModels
import OrgizeCore

/// Imports a recipe from a pasted link. The only network access besides Google Calendar,
/// and only when the user pastes a link: one GET for the page, one for its photo.
enum RecipeImporter {
    enum ImportError: LocalizedError {
        case badURL, http(Int), notHTML
        var errorDescription: String? {
            switch self {
            case .badURL: "Das ist kein gültiger Link (https://…)."
            case .http(let c): "Die Seite hat mit Fehler \(c) geantwortet."
            case .notHTML: "Unter dem Link liegt keine Webseite."
            }
        }
    }

    private static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 20
        c.httpCookieStorage = nil
        c.urlCache = nil
        c.httpAdditionalHeaders = [
            "User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15",
            "Accept-Language": "de-DE,de;q=0.9",
        ]
        return URLSession(configuration: c)
    }()

    static func normalized(_ text: String) -> URL? {
        var t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !t.lowercased().hasPrefix("http") { t = "https://" + t }
        guard let u = URL(string: t), let scheme = u.scheme?.lowercased(), ["https", "http"].contains(scheme),
              let host = u.host, host.contains(".") else { return nil }
        return u
    }

    static func importRecipe(from text: String, simplifyWithAI: Bool) async throws -> Recipe {
        guard let url = normalized(text) else { throw ImportError.badURL }
        let (data, response) = try await session.data(from: url)
        if let h = response as? HTTPURLResponse, !(200..<300).contains(h.statusCode) { throw ImportError.http(h.statusCode) }
        guard let html = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else { throw ImportError.notHTML }
        var page = try RecipeParser.parse(html: html, url: url)
        if let img = page.imageURL, let file = await downloadImage(img, id: page.recipe.id) {
            page.recipe.imageFile = file
        }
        if simplifyWithAI, let steps = await simplify(page.recipe.steps.map(\.text)) {
            page.recipe.steps = steps.map { RecipeStep(text: $0) }
        }
        return page.recipe
    }

    static func importText(_ text: String, simplifyWithAI: Bool) async -> Recipe {
        var r = RecipeParser.parse(text: text)
        if simplifyWithAI, let steps = await simplify(r.steps.map(\.text)) { r.steps = steps.map { RecipeStep(text: $0) } }
        return r
    }

    private static func downloadImage(_ url: URL, id: UUID) async -> String? {
        guard let scheme = url.scheme?.lowercased(), ["https", "http"].contains(scheme),
              let (data, _) = try? await session.data(from: url) else { return nil }
        return RecipeImages.store(data, id: id)
    }

    /// Optional: the on-device model rewrites the steps into short imperative sentences.
    static func simplify(_ steps: [String]) async -> [String]? {
        guard NoteAI.isAvailable, !steps.isEmpty else { return nil }
        let session = LanguageModelSession(instructions: """
        Schreibe die Kochschritte auf Deutsch als kurze, klare Anweisungen um.
        Eine Zeile pro Schritt, jede Zeile beginnt mit "- ". Höchstens 10 Schritte.
        Mengen, Zeiten und Temperaturen behalten. Nichts erfinden, keine Einleitung.
        """)
        guard let r = try? await session.respond(to: steps.joined(separator: "\n")) else { return nil }
        let lines = r.content.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.hasPrefix("- ") }
            .map { String($0.dropFirst(2)) }
        return lines.count >= 2 ? lines : nil
    }
}

/// Recipe photos: downscaled JPEGs in ~/Library/Application Support/Orgize/images.
enum RecipeImages {
    static var folder: URL { DataFile.folder.appendingPathComponent("images", isDirectory: true) }
    private static let cache = NSCache<NSString, NSImage>()

    static func store(_ data: Data, id: UUID) -> String? {
        guard let src = NSImage(data: data), let jpeg = downscaled(src, maxSide: 960) else { return nil }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = "\(id.uuidString).jpg"
        do { try jpeg.write(to: folder.appendingPathComponent(name), options: .atomic) } catch { return nil }
        return name
    }

    static func image(_ file: String?) -> NSImage? {
        guard let file else { return nil }
        if let img = cache.object(forKey: file as NSString) { return img }
        guard let img = NSImage(contentsOf: folder.appendingPathComponent(file)) else { return nil }
        cache.setObject(img, forKey: file as NSString)
        return img
    }

    static func remove(_ file: String) {
        cache.removeObject(forKey: file as NSString)
        try? FileManager.default.removeItem(at: folder.appendingPathComponent(file))
    }

    private static func downscaled(_ img: NSImage, maxSide: CGFloat) -> Data? {
        guard let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let w = CGFloat(cg.width), h = CGFloat(cg.height)
        let scale = min(1, maxSide / max(w, h))
        let size = CGSize(width: (w * scale).rounded(), height: (h * scale).rounded())
        guard let ctx = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(cg, in: CGRect(origin: .zero, size: size))
        guard let out = ctx.makeImage() else { return nil }
        return NSBitmapImageRep(cgImage: out).representation(using: .jpeg, properties: [.compressionFactor: 0.8])
    }
}
