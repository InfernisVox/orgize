import Foundation
import Testing
@testable import OrguysCore

@Suite struct PublicAddressTests {
    @Test func refusesEverySpellingOfLocalAddresses() {
        for h in ["localhost", "LOCALHOST.", "127.0.0.1", "127.1", "0177.0.0.1", "0x7f.0.0.1", "2130706433",
                  "10.0.0.5", "192.168.1.1", "172.16.0.1", "172.31.255.255", "169.254.169.254", "100.64.0.1",
                  "0.0.0.0", "224.0.0.1", "255.255.255.255", "printer.local", "nas.lan", "fritz.box.home.arpa",
                  "[::1]", "::1", "fe80::1", "1.2.3.4.5", "", "router.internal"] {
            #expect(!PublicAddress.isPublicHostName(h), "\(h)")
        }
    }

    @Test func acceptsPublicNamesAndAddresses() {
        for h in ["www.chefkoch.de", "instagram.com", "8.8.8.8", "172.32.0.1", "kitchen-stories.com."] {
            #expect(PublicAddress.isPublicHostName(h), "\(h)")
        }
    }

    @Test func ipv6Ranges() {
        func v6(_ s: String) -> [UInt8] {
            var a = in6_addr(); _ = inet_pton(AF_INET6, s, &a)
            return withUnsafeBytes(of: a) { Array($0) }
        }
        #expect(!PublicAddress.isPublicIPv6(v6("::1")))
        #expect(!PublicAddress.isPublicIPv6(v6("::ffff:192.168.0.1")))
        #expect(!PublicAddress.isPublicIPv6(v6("fd00::1")))
        #expect(!PublicAddress.isPublicIPv6(v6("fe80::1")))
        #expect(!PublicAddress.isPublicIPv6(v6("64:ff9b::a00:1")))
        #expect(PublicAddress.isPublicIPv6(v6("2a00:1450:4001::200e")))
        #expect(PublicAddress.isPublicIPv6(v6("::ffff:8.8.8.8")))
    }

    @Test func clipboardLimits() {
        #expect(TaskClip.decode(Data(count: 5 * 1024 * 1024)) == nil)
        #expect(EventClip.decode(Data("{\"events\":[]}".utf8))?.events.isEmpty == true)
    }
}
