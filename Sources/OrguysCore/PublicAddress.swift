import Darwin
import Foundation

/// Decides whether a host is on the public internet, so a pasted link can never reach this Mac,
/// the local network or cloud metadata services (server-side request forgery).
public enum PublicAddress {
    /// Literal check without DNS: names like localhost/.local and every IPv4 spelling the system accepts
    /// (127.1, 0177.0.0.1, 0x7f000001 …) are judged by the address they really mean. IPv6 literals are refused.
    public static func isPublicHostName(_ rawHost: String) -> Bool {
        let host = rawHost.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
        guard !host.isEmpty, host.count <= 253, !host.contains(":"), !host.contains("%") else { return false }
        let localSuffixes = [".local", ".localhost", ".internal", ".lan", ".home", ".home.arpa", ".corp", ".intranet"]
        if host == "localhost" || localSuffixes.contains(where: { host.hasSuffix($0) }) { return false }
        var a = in_addr()
        if inet_aton(host, &a) != 0 { return isPublicIPv4(UInt32(bigEndian: a.s_addr)) }
        // Anything else that looks numeric (e.g. "1.2.3.4.5") is not a real name either.
        if host.allSatisfy({ $0.isNumber || $0 == "." || $0 == "x" }) { return false }
        return host.contains(".")
    }

    public static func isPublicIPv4(_ ip: UInt32) -> Bool {
        let a = ip >> 24, b = (ip >> 16) & 0xFF
        switch a {
        case 0, 10, 127: return false
        case 100 where (64...127).contains(b): return false          // carrier-grade NAT
        case 169 where b == 254: return false                         // link-local, cloud metadata
        case 172 where (16...31).contains(b): return false
        case 192 where b == 168: return false
        case 192 where b == 0 && ((ip >> 8) & 0xFF) == 0: return false // IETF protocol assignments
        case 198 where b == 18 || b == 19: return false               // benchmarking
        case 224...255: return false                                  // multicast, reserved, broadcast
        default: return true
        }
    }

    public static func isPublicIPv6(_ b: [UInt8]) -> Bool {
        guard b.count == 16 else { return false }
        if b.allSatisfy({ $0 == 0 }) { return false }                                     // ::
        if b[0..<15].allSatisfy({ $0 == 0 }) && b[15] == 1 { return false }                // ::1
        if b[0..<10].allSatisfy({ $0 == 0 }) && b[10] == 0xFF && b[11] == 0xFF {           // ::ffff:a.b.c.d
            return isPublicIPv4(UInt32(b[12]) << 24 | UInt32(b[13]) << 16 | UInt32(b[14]) << 8 | UInt32(b[15]))
        }
        if b[0..<12].allSatisfy({ $0 == 0 }) { return false }                               // IPv4-compatible
        if b[0] == 0x00 && b[1] == 0x64 && b[2] == 0xFF && b[3] == 0x9B { return false }   // 64:ff9b::/32 NAT64 can reach private IPv4
        if b[0] == 0xFE && (b[1] & 0xC0) == 0x80 { return false }                           // fe80::/10 link-local
        if (b[0] & 0xFE) == 0xFC { return false }                                           // fc00::/7 unique local
        if b[0] == 0xFF { return false }                                                    // multicast
        if b[0] == 0x20 && b[1] == 0x02 { return false }                                    // 6to4 can embed private IPv4
        if b[0] == 0x20 && b[1] == 0x01 && b[2] == 0x0D && b[3] == 0xB8 { return false }   // documentation
        return true
    }

    /// Resolves the name and accepts it only when every address is public, so a public-looking name
    /// pointing at 127.0.0.1 or 192.168.x.x (DNS rebinding) is refused. Runs off the main thread.
    public static func resolvesToPublic(_ host: String) async -> Bool {
        guard isPublicHostName(host) else { return false }
        return await Task.detached(priority: .userInitiated) { () -> Bool in
            var hints = addrinfo()
            hints.ai_family = AF_UNSPEC
            hints.ai_socktype = SOCK_STREAM
            var res: UnsafeMutablePointer<addrinfo>?
            guard getaddrinfo(host, "443", &hints, &res) == 0, let first = res else { return false }
            defer { freeaddrinfo(first) }
            var any = false
            var p: UnsafeMutablePointer<addrinfo>? = first
            while let ai = p {
                switch ai.pointee.ai_family {
                case AF_INET:
                    let ip = ai.pointee.ai_addr.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { UInt32(bigEndian: $0.pointee.sin_addr.s_addr) }
                    guard isPublicIPv4(ip) else { return false }
                    any = true
                case AF_INET6:
                    let bytes = ai.pointee.ai_addr.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) { s in
                        withUnsafeBytes(of: s.pointee.sin6_addr) { Array($0) }
                    }
                    guard isPublicIPv6(bytes) else { return false }
                    any = true
                default: break
                }
                p = ai.pointee.ai_next
            }
            return any
        }.value
    }
}
