import XCTest
@testable import CampusWorkbench

final class ServerAddressTests: XCTestCase {
    func testLANAddressAndOrigin() throws {
        let address = try XCTUnwrap(ServerAddress("192.168.1.100"))
        XCTAssertEqual(address.url.absoluteString, "https://192.168.1.100:8766/")
        XCTAssertNotNil(ServerAddress("https://172.16.2.7:8766/"))
        XCTAssertNotNil(ServerAddress("10.0.0.12:8766"))
        XCTAssertTrue(address.contains(try XCTUnwrap(URL(string: "https://192.168.1.100:8766/api/status"))))
        XCTAssertTrue(address.permitsDownload(try XCTUnwrap(URL(string: "blob:https://192.168.1.100:8766/identifier"))))
        XCTAssertFalse(address.permitsDownload(try XCTUnwrap(URL(string: "blob:https://192.168.1.101:8766/identifier"))))
    }

    func testUnsafeAddressRejected() {
        for value in ["http://192.168.1.100:8766/", "https://example.org", "8.8.8.8", "172.32.1.1",
                      "127.0.0.1", "192.168.1.100:443", "https://192.168.1.100:8766/private",
                      "https://192.168.1.100:8766/?q=1", "https://user@192.168.1.100:8766/",
                      "192.168.001.100", "3232235876", "https://192.168.1.100:8766/#fragment"] {
            XCTAssertNil(ServerAddress(value), value)
        }
    }

    func testDownloadRules() {
        XCTAssertEqual(DownloadRules.safeFileName("期末简历.pdf"), "期末简历.pdf")
        XCTAssertFalse(DownloadRules.safeFileName("../../test.pdf").contains("/"))
        XCTAssertFalse(DownloadRules.safeFileName("..\\test.pdf").contains("\\"))
        XCTAssertNotNil(DownloadRules.decode("aGVsbG8="))
        XCTAssertNil(DownloadRules.decode("invalid!"))
    }
}
