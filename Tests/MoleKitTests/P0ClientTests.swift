import XCTest
@testable import MoleKit

/// Unit tests for the P0 clients: brew outdated parsing, version comparison,
/// and LaunchAgent plist scanning. Pure / temp-dir based (no live brew needed).
final class P0ClientTests: XCTestCase {
    func testBrewOutdatedParsesFormulaeAndCasks() throws {
        let json = """
        {
          "formulae": [
            {"name":"ffmpeg","installed_versions":["9.0.2_1"],"current_version":"9.1","pinned":false},
            {"name":"llhttp","installed_versions":["9.4.3","9.4.4"],"current_version":"9.5.0","pinned":true}
          ],
          "casks": [
            {"name":"visual-studio-code","installed_versions":["1.90.0"],"current_version":"1.91.0","pinned":false}
          ]
        }
        """
        let packages = BrewOutdatedParser.parse(json)
        XCTAssertEqual(packages.count, 3)

        let ffmpeg = packages.first { $0.name == "ffmpeg" }
        XCTAssertEqual(ffmpeg?.kind, .formula)
        XCTAssertEqual(ffmpeg?.installedVersion, "9.0.2_1")
        XCTAssertEqual(ffmpeg?.latestVersion, "9.1")

        let llhttp = packages.first { $0.name == "llhttp" }
        XCTAssertEqual(llhttp?.installedVersion, "9.4.4") // last installed wins
        XCTAssertEqual(llhttp?.pinned, true)

        let cask = packages.first { $0.name == "visual-studio-code" }
        XCTAssertEqual(cask?.kind, .cask)
    }

    func testBrewOutdatedBareArrayFallback() throws {
        let json = """
        [{"name":"gh","installed_versions":["2.103.3"],"current_version":"2.106.1","pinned":false}]
        """
        let packages = BrewOutdatedParser.parse(json)
        XCTAssertEqual(packages.count, 1)
        XCTAssertEqual(packages.first?.kind, .formula)
    }

    func testBrewOutdatedEmptyAndInvalid() throws {
        XCTAssertEqual(BrewOutdatedParser.parse("").count, 0)
        XCTAssertEqual(BrewOutdatedParser.parse("not json").count, 0)
        XCTAssertEqual(BrewOutdatedParser.parse("{\"formulae\":[],\"casks\":[]}").count, 0)
    }

    func testVersionCompare() throws {
        XCTAssertEqual(UpdateChecker.compareVersions("1.22.0", "1.21.0"), 1)
        XCTAssertEqual(UpdateChecker.compareVersions("1.21.0", "1.22.0"), -1)
        XCTAssertEqual(UpdateChecker.compareVersions("1.22.0", "1.22.0"), 0)
        XCTAssertEqual(UpdateChecker.compareVersions("2.0", "1.99.99"), 1)
    }

    func testNormalizeStripsLeadingV() throws {
        XCTAssertEqual(UpdateChecker.normalize("v1.76.0"), "1.76.0")
        XCTAssertEqual(UpdateChecker.normalize("V1.76.0"), "1.76.0")
        XCTAssertEqual(UpdateChecker.normalize("1.76.0"), "1.76.0")
    }

    func testUpdateStateCompare() throws {
        XCTAssertEqual(
            UpdateChecker.compare(latestTag: "v1.76.0", currentVersion: "1.75.0"),
            .available(latest: "v1.76.0")
        )
        XCTAssertEqual(UpdateChecker.compare(latestTag: "v1.75.0", currentVersion: "1.75.0"), .upToDate)
        XCTAssertEqual(UpdateChecker.compare(latestTag: "v1.74.0", currentVersion: "1.75.0"), .currentIsNewer)
    }

    func testStartupScanDirParsesPlist() throws {
        let tmp = NSTemporaryDirectory() + "mole-startup-test-\(UUID().uuidString)"
        try FileManager.default.createDirectory(atPath: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: tmp) }

        let plist = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0"><dict>
          <key>Label</key><string>com.example.test</string>
          <key>ProgramArguments</key><array><string>/bin/echo</string></array>
          <key>RunAtLoad</key><true/>
          <key>Disabled</key><false/>
        </dict></plist>
        """
        try plist.write(toFile: tmp + "/com.example.test.plist", atomically: true, encoding: .utf8)

        let items = StartupItemsClient.scanDir(tmp, source: .userLaunchAgent)
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items.first?.label, "com.example.test")
        XCTAssertEqual(items.first?.program, "/bin/echo")
        XCTAssertEqual(items.first?.runAtLoad, true)
        XCTAssertEqual(items.first?.programExists, true) // /bin/echo exists
    }
}