import XCTest
@testable import HoneyBox

final class ServerConnectionResolverTests: XCTestCase {
    func testNormalizeBaseURL() {
        XCTAssertEqual(
            ServerConnectionManager.normalizeBaseURL("http://honeybase.local:8420/")?.absoluteString,
            "http://honeybase.local:8420"
        )
        XCTAssertEqual(
            ServerConnectionManager.normalizeBaseURL("honeybase.local:8420")?.absoluteString,
            "http://honeybase.local:8420"
        )
        XCTAssertNil(ServerConnectionManager.normalizeBaseURL("   "))
    }

    func testInferLANAndTailscaleModes() {
        let lan = URL(string: "http://honeybase.local:8420")!
        let lanIP = URL(string: "http://192.168.1.10:8420")!
        let tsDNS = URL(string: "http://honeybase.your-tailnet.ts.net:8420")!
        let tsIP = URL(string: "http://100.64.0.1:8420")!

        XCTAssertTrue(ServerConnectionManager.looksLikeLAN(lan))
        XCTAssertTrue(ServerConnectionManager.looksLikeLAN(lanIP))
        XCTAssertEqual(ServerConnectionManager.inferMode(for: lan), .lan)

        XCTAssertTrue(ServerConnectionManager.looksLikeTailscale(tsDNS))
        XCTAssertTrue(ServerConnectionManager.looksLikeTailscale(tsIP))
        XCTAssertEqual(ServerConnectionManager.inferMode(for: tsDNS), .tailscale)
    }

    func testPriorityFallbackSelectsFirstReachable() {
        let candidates = [
            "http://offline.local:8420",
            "http://honeybase.local:8420",
            "http://honeybase.your-tailnet.ts.net:8420",
        ]
        let reachableHosts: Set<String> = ["honeybase.local"]
        let selected = ServerConnectionManager.selectReachableBaseURL(candidates: candidates) { url in
            reachableHosts.contains(url.host ?? "")
        }
        XCTAssertEqual(selected?.host, "honeybase.local")
    }

    func testFallbackToTailscaleWhenLANFails() {
        let candidates = [
            "http://offline.local:8420",
            "http://192.168.1.10:8420",
            "http://honeybase.your-tailnet.ts.net:8420",
        ]
        let selected = ServerConnectionManager.selectReachableBaseURL(candidates: candidates) { url in
            (url.host ?? "").hasSuffix(".ts.net")
        }
        XCTAssertEqual(selected?.host, "honeybase.your-tailnet.ts.net")
        XCTAssertEqual(ServerConnectionManager.inferMode(for: selected!), .tailscale)
    }
}
