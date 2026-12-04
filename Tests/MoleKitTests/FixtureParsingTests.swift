import XCTest
@testable import MoleKit

final class FixtureParsingTests: XCTestCase {
    private func fixture(_ name: String) -> String? {
        let url = Bundle.module.url(forResource: name, withExtension: nil, subdirectory: "Fixtures")
        return url.flatMap { try? String(contentsOf: $0, encoding: .utf8) }
    }

    func testStatusSnapshotParses() throws {
        guard let text = fixture("status.json") else {
            throw XCTSkip("fixture not captured")
        }
        let snap = try XCTUnwrap(StatusSnapshot.parse(text))
        XCTAssertNotNil(snap.healthScore)
        XCTAssertNotNil(snap.cpu?.coreCount)
        XCTAssertNotNil(snap.memory?.usedPercent)
        XCTAssertNotNil(snap.disks?.first?.total)
        XCTAssertNotNil(snap.topProcesses?.first?.pid)
    }

    func testStatusNDJSONLinesParse() throws {
        guard let text = fixture("status.ndjson") else {
            throw XCTSkip("fixture not captured")
        }
        let lines = text.split(separator: "\n").map(String.init).filter { !$0.isEmpty }
        XCTAssertFalse(lines.isEmpty)
        for line in lines {
            XCTAssertNotNil(StatusSnapshot.parse(line), "line failed to parse: \(line.prefix(80))")
        }
    }

    func testAppListParses() throws {
        guard let text = fixture("apps.json") else {
            throw XCTSkip("fixture not captured")
        }
        let apps = AppListParser.parse(text)
        XCTAssertFalse(apps.isEmpty)
        XCTAssertNotNil(apps.first?.name)
        XCTAssertNotNil(apps.first?.path)
    }

    func testAnalyzeParses() throws {
        guard let text = fixture("analyze.json") else {
            throw XCTSkip("fixture not captured")
        }
        let output = try XCTUnwrap(AnalyzeOutput.parse(text))
        XCTAssertFalse(output.entries?.isEmpty ?? true)
        XCTAssertNotNil(output.totalSize)
    }

    func testHistoryParses() throws {
        guard let text = fixture("history.json") else {
            throw XCTSkip("fixture not captured")
        }
        XCTAssertNotNil(HistoryOutput.parse(text))
    }

    func testCleanPreviewParsesGroups() throws {
        guard let text = fixture("clean-dry.txt") else {
            throw XCTSkip("fixture not captured")
        }
        let preview = CleanTextParser.parsePreview(text)
        XCTAssertFalse(preview.groups.isEmpty, "expected at least one group")
        let hasEntries = preview.groups.contains { !$0.entries.isEmpty }
        XCTAssertTrue(hasEntries, "expected at least one entry")
    }

    func testCleanListParsesPaths() throws {
        guard let text = fixture("clean-list.txt") else {
            throw XCTSkip("fixture not captured")
        }
        let sections = CleanTextParser.parseCleanList(text)
        XCTAssertFalse(sections.isEmpty)
        XCTAssertFalse(sections.first?.paths.isEmpty ?? true)
    }

    func testSizeFormatRoundTrip() {
        XCTAssertEqual(SizeFormatTest.bytes("1.59GB"), 1_590_000_000)
        XCTAssertEqual(SizeFormatTest.bytes("504KB"), 504_000)
        XCTAssertEqual(SizeFormatTest.bytes("999.9 MB"), 999_900_000)
        XCTAssertNil(SizeFormatTest.bytes("--"))
        XCTAssertNil(SizeFormatTest.bytes(nil))
    }

    func testStripANSI() {
        let dirty = "\u{1B}[32m➤ Group\u{1B}[0m Enter confirm, ESC cancel: "
        let clean = UninstallClient.stripANSI(dirty)
        XCTAssertEqual(clean, "➤ Group Enter confirm, ESC cancel: ")
    }
}

/// Exposes SizeFormat (app-layer) logic via a copy to keep MoleKit tests independent.
enum SizeFormatTest {
    static func bytes(_ text: String?) -> Int64? {
        guard let text else { return nil }
        let cleaned = text.replacingOccurrences(of: " ", with: "").uppercased()
        let units: [(String, Int64)] = [
            ("TB", 1_000_000_000_000), ("GB", 1_000_000_000), ("MB", 1_000_000), ("KB", 1_000), ("B", 1),
        ]
        for (unit, factor) in units {
            if cleaned.hasSuffix(unit) {
                if let value = Double(String(cleaned.dropLast(unit.count))) {
                    return Int64(value * Double(factor))
                }
            }
        }
        return nil
    }
}