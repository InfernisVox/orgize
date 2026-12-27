import AppKit
import FoundationModels
import OrguysCore

/// Imports a recipe from a pasted link: one GET for the page, one for its photo, and only when the user
/// allowed „Rezepte aus Links laden“ (Einstellungen › Datenschutz).
enum RecipeImporter {
    enum ImportError: LocalizedError {
        case badURL, http(Int), notHTML, tooLarge, blocked
        var errorDescription: String? {
            switch self {
            case .badURL: "Das ist kein gültiger Link (https://…)."
            case .http(let c): "Die Seite hat mit Fehler \(c) geantwortet."
            case .notHTML: "Unter dem Link liegt keine Webseite."
            case .tooLarge: "Die Seite ist ungewöhnlich groß und wurde nicht geladen."
            case .blocked: "Dieser Link zeigt auf ein lokales Netzwerk und wird nicht geladen."
            }
        }
    }

    static let maxPageBytes = 5 * 1024 * 1024
    static let maxImageBytes = 12 * 1024 * 1024

    /// Hardened like the Google client: HTTPS only, TLS 1.2+, no cookies/cache/credentials,
    /// redirects only to other public HTTPS addresses.
    private static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 20
        c.timeoutIntervalForResource = 45
        c.httpCookieStorage = nil
        c.httpShouldSetCookies = false
        c.urlCredentialStorage = nil
        c.urlCache = nil
        c.tlsMinimumSupportedProtocolVersion = .TLSv12
        c.httpAdditionalHeaders = [
            "User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15",
            "Accept-Language": "de-DE,de;q=0.9",
        ]
        return URLSession(configuration: c, delegate: SafeRedirects.shared, delegateQueue: nil)
    }()

    /// Pasted text → https URL. Plain http is upgraded to https; local/private addresses are refused.
    static func normalized(_ text: String) -> URL? {
        var t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.lowercased().hasPrefix("http://") { t = "https://" + t.dropFirst(7) }
        if !t.lowercased().hasPrefix("https://") { t = "https://" + t }
        guard let u = URL(string: t), isPublicHTTPS(u) else { return nil }
        return u
    }

    /// True for https URLs on public host names (no IP literals in private ranges, no localhost, no user:pass@).
    static func isPublicHTTPS(_ u: URL) -> Bool {
        guard u.scheme?.lowercased() == "https", let host = u.host, u.user == nil, u.password == nil,
              u.port == nil || u.port == 443 else { return false }
        return PublicAddress.isPublicHostName(host)
    }

    /// Downloads at most `limit` bytes; refuses bigger responses.
    private static func fetch(_ url: URL, limit: Int, accept: String) async throws -> (Data, HTTPURLResponse) {
        try NetworkPolicy.check(.recipeImport)
        // The name must also resolve to public addresses only (no rebinding into the local network).
        guard isPublicHTTPS(url), let host = url.host, await PublicAddress.resolvesToPublic(host) else { throw ImportError.blocked }
        var req = URLRequest(url: url)
        req.setValue(accept, forHTTPHeaderField: "Accept")
        req.httpShouldHandleCookies = false
        let (bytes, response) = try await session.bytes(for: req)
        guard let http = response as? HTTPURLResponse, let final = http.url, isPublicHTTPS(final) else { throw ImportError.blocked }
        guard (200..<300).contains(http.statusCode) else { throw ImportError.http(http.statusCode) }
        if http.expectedContentLength > Int64(limit) { throw ImportError.tooLarge }
        var data = Data()
        for try await b in bytes {
            data.append(b)
            if data.count > limit { throw ImportError.tooLarge }
        }
        return (data, http)
    }

    static func importRecipe(from text: String, simplifyWithAI: Bool) async throws -> Recipe {
        guard let url = normalized(text) else { throw ImportError.badURL }
        let (data, response) = try await fetch(url, limit: maxPageBytes, accept: "text/html,application/xhtml+xml")
        let type = (response.value(forHTTPHeaderField: "Content-Type") ?? "text/html").lowercased()
        guard type.contains("html") || type.contains("xml") || type.contains("text/plain") else { throw ImportError.notHTML }
        guard let html = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else { throw ImportError.notHTML }
        var page = try RecipeParser.parse(html: html, url: url)
        if let img = page.imageURL, let file = await downloadImage(img, id: page.recipe.id) {
            page.recipe.imageFile = file
        }
        page.recipe.galleryFiles = await downloadGallery(page.galleryURLs, id: page.recipe.id, main: page.recipe.imageFile)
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

    /// More photos for a recipe saved before orguys kept them: loads its page once more.
    /// nil = could not look (offline, not allowed, page gone); [] = the page has no further photos.
    static func loadGallery(for r: Recipe) async -> [String]? {
        guard NetworkPolicy.allows(.recipeImport), let s = r.sourceURL, let url = normalized(s),
              let (data, _) = try? await fetch(url, limit: maxPageBytes, accept: "text/html,application/xhtml+xml"),
              let html = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1)
        else { return nil }
        return await downloadGallery(RecipeParser.galleryURLs(html: html, url: url), id: r.id, main: r.imageFile)
    }

    /// Downloads the photos side by side; drops tiny pictures and ones that look like the main photo
    /// or an earlier one (the same shot in another crop).
    static func downloadGallery(_ urls: [URL], id: UUID, main: String?) async -> [String] {
        guard !urls.isEmpty else { return [] }
        let loaded = await withTaskGroup(of: (Int, Data?).self) { group in
            for (i, u) in urls.enumerated() { group.addTask { (i, await downloadData(u)) } }
            var out: [Int: Data] = [:]
            for await (i, d) in group { if let d { out[i] = d } }
            return out
        }
        var hashes = [RecipeImages.image(main).flatMap(RecipeImages.fingerprint)].compactMap { $0 }
        var files: [String] = []
        for i in urls.indices {
            // Decoded only through the size-checked path, never as the full original.
            guard let data = loaded[i], let size = RecipeImages.pixelSize(data), size.w >= 320, size.h >= 200,
                  let small = RecipeImages.safeDownscaled(data, maxSide: 960), let img = NSImage(data: small),
                  let h = RecipeImages.fingerprint(img), !hashes.contains(where: { RecipeImages.similar($0, h) }),
                  let file = RecipeImages.store(data, name: "\(id.uuidString)-\(files.count + 1)") else { continue }
            hashes.append(h)
            files.append(file)
        }
        return files
    }

    private static func downloadData(_ url: URL) async -> Data? {
        var url = url
        if url.scheme?.lowercased() == "http", var c = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            c.scheme = "https"; url = c.url ?? url
        }
        guard isPublicHTTPS(url),
              let (data, response) = try? await fetch(url, limit: maxImageBytes, accept: "image/*"),
              (response.value(forHTTPHeaderField: "Content-Type") ?? "image/").lowercased().hasPrefix("image/")
        else { return nil }
        return data
    }

    private static func downloadImage(_ url: URL, id: UUID) async -> String? {
        var url = url
        if url.scheme?.lowercased() == "http", var c = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            c.scheme = "https"; url = c.url ?? url
        }
        guard isPublicHTTPS(url),
              let (data, response) = try? await fetch(url, limit: maxImageBytes, accept: "image/*"),
              (response.value(forHTTPHeaderField: "Content-Type") ?? "image/").lowercased().hasPrefix("image/")
        else { return nil }
        // Re-encoded as a downscaled JPEG: nothing of the original file (metadata, scripts) is kept.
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

/// Follows redirects only to public HTTPS addresses (at most 5).
final class SafeRedirects: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    static let shared = SafeRedirects()
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? {
        guard let u = request.url, RecipeImporter.isPublicHTTPS(u), (task.currentRequest?.url).map(RecipeImporter.isPublicHTTPS) ?? true,
              let host = u.host, await PublicAddress.resolvesToPublic(host)
        else { return nil }
        return request
    }
}

/// Recipe photos: downscaled JPEGs in ~/Library/Application Support/Orgize/images.
enum RecipeImages {
    static var folder: URL { DataFile.folder.appendingPathComponent("images", isDirectory: true) }
    /// A decoded photo takes about 3 MB, a film cover 1 MB; the ones on screen plus some is enough.
    private static let cache: NSCache<NSString, NSImage> = { let c = NSCache<NSString, NSImage>(); c.countLimit = 100; c.totalCostLimit = 160_000_000; return c }()

    static func store(_ data: Data, id: UUID) -> String? { store(data, name: id.uuidString) }

    static func store(_ data: Data, name base: String, maxSide: Int = 960) -> String? {
        guard let jpeg = safeDownscaled(data, maxSide: maxSide) else { return nil }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let name = "\(base).jpg"
        do { try jpeg.write(to: folder.appendingPathComponent(name), options: .atomic) } catch { return nil }
        DataFile.protect(folder.appendingPathComponent(name))
        return name
    }

    /// Stored names are plain file names; anything else (a path, "..") never reaches the file system.
    static func safeName(_ file: String) -> String? {
        let name = (file as NSString).lastPathComponent
        guard name == file, !name.hasPrefix("."), !name.isEmpty, name.count <= 120 else { return nil }
        return name
    }

    static func image(_ file: String?) -> NSImage? {
        guard let file = file.flatMap(safeName) else { return nil }
        if let img = cache.object(forKey: file as NSString) { return img }
        guard let img = NSImage(contentsOf: folder.appendingPathComponent(file)) else { return nil }
        let px = img.representations.first.map { $0.pixelsWide * $0.pixelsHigh } ?? 0
        cache.setObject(img, forKey: file as NSString, cost: px * 4)
        return img
    }

    static func remove(_ file: String) {
        guard let file = safeName(file) else { return }
        cache.removeObject(forKey: file as NSString)
        try? FileManager.default.removeItem(at: folder.appendingPathComponent(file))
    }

    /// 8×8 brightness pattern (difference hash): the same photo in another size or crop gives nearly the same bits.
    static func fingerprint(_ img: NSImage) -> UInt64? {
        guard let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let ctx = CGContext(data: nil, width: 9, height: 8, bitsPerComponent: 8, bytesPerRow: 9,
                                  space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        ctx.interpolationQuality = .medium
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: 9, height: 8))
        guard let px = ctx.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        var h: UInt64 = 0
        for y in 0..<8 { for x in 0..<8 { h = h << 1 | (px[y * 9 + x] > px[y * 9 + x + 1] ? 1 : 0) } }
        return h
    }

    static func similar(_ a: UInt64, _ b: UInt64) -> Bool { (a ^ b).nonzeroBitCount <= 10 }

    /// Largest picture decoded at all (a tiny file can claim huge dimensions and exhaust memory).
    static let maxPixels = 60_000_000

    /// Pixel size from the file header only (no decoding).
    static func pixelSize(_ data: Data) -> (w: Int, h: Int)? {
        let opts = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let src = CGImageSourceCreateWithData(data as CFData, opts),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, opts) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? Int, let h = props[kCGImagePropertyPixelHeight] as? Int else { return nil }
        return (w, h)
    }

    /// Reads only the header first, refuses absurd sizes, then lets ImageIO decode straight to the small size.
    static func safeDownscaled(_ data: Data, maxSide: Int) -> Data? {
        let opts = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let src = CGImageSourceCreateWithData(data as CFData, opts), CGImageSourceGetCount(src) >= 1,
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, opts) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? Int, let h = props[kCGImagePropertyPixelHeight] as? Int,
              w > 0, h > 0, w <= 40_000, h <= 40_000, w * h <= maxPixels else { return nil }
        let thumbOpts = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                         kCGImageSourceCreateThumbnailWithTransform: true,
                         kCGImageSourceShouldCacheImmediately: false,
                         kCGImageSourceThumbnailMaxPixelSize: maxSide] as CFDictionary
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, thumbOpts) else { return nil }
        return downscaled(NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height)), maxSide: CGFloat(maxSide))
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
