import XCTest
@testable import SpaceyKit

final class ReviewSelectionTests: XCTestCase {
    private let caches = CleanCategory(name: "Caches", bytes: 30, itemCount: 2,
                                       items: [CleanItem(path: "/a", bytes: 10), CleanItem(path: "/b", bytes: 20)])
    private let logs = CleanCategory(name: "Logs", bytes: 5, itemCount: 1, items: [CleanItem(path: "/l", bytes: 5)])

    func testStartsFullySelected() {
        let s = ReviewSelection(categories: [caches, logs])
        XCTAssertEqual(s.selectedBytes, 35)
        XCTAssertEqual(s.state, .all)
        XCTAssertEqual(s.state(of: caches), .all)
        XCTAssertTrue(s.excludedPaths.isEmpty)
    }

    func testItemToggleMakesCategoryMixed() {
        var s = ReviewSelection(categories: [caches, logs])
        s.toggle(caches.items[0], in: caches)
        XCTAssertEqual(s.state(of: caches), .some)
        XCTAssertEqual(s.state, .some)
        XCTAssertEqual(s.selectedBytes(in: caches), 20)
        XCTAssertEqual(s.selectedBytes, 25)
        XCTAssertEqual(s.excludedPaths, ["/a"])
        s.toggle(caches.items[0], in: caches)
        XCTAssertEqual(s.state(of: caches), .all)
        XCTAssertEqual(s.selectedBytes, 35)
    }

    func testMixedCategoryToggleSelectsAll() {
        var s = ReviewSelection(categories: [caches])
        s.toggle(caches.items[1], in: caches)
        s.toggle(caches)
        XCTAssertEqual(s.state(of: caches), .all)
        s.toggle(caches)
        XCTAssertEqual(s.state(of: caches), .none)
        XCTAssertEqual(s.selectedBytes(in: caches), 0)
        XCTAssertEqual(s.excludedPaths, ["/a", "/b"])
    }

    func testSelectNoneAndAll() {
        var s = ReviewSelection(categories: [caches, logs])
        s.selectAll(false)
        XCTAssertTrue(s.isEmpty)
        XCTAssertEqual(s.state, .none)
        XCTAssertEqual(s.selectedBytes, 0)
        s.selectAll(true)
        XCTAssertEqual(s.selectedItems, 3)
        XCTAssertEqual(s.selectedBytes, 35)
    }

    func testRepeatedSetIsIdempotent() {
        var s = ReviewSelection(categories: [caches])
        s.set(caches.items[0], in: caches, selected: false)
        s.set(caches.items[0], in: caches, selected: false)
        XCTAssertEqual(s.selectedBytes, 20)
        s.set(caches.items[0], in: caches, selected: true)
        s.set(caches.items[0], in: caches, selected: true)
        XCTAssertEqual(s.selectedBytes, 30)
    }
}

final class FormattingTests: XCTestCase {
    func testPathAbbreviatesHome() {
        XCTAssertEqual(Fmt.path("/Users/me/Library/Caches", home: "/Users/me"), "~/Library/Caches")
        XCTAssertEqual(Fmt.path("/Users/meow/x", home: "/Users/me"), "/Users/meow/x")
        XCTAssertEqual(Fmt.path("/tmp/x", home: "/Users/me"), "/tmp/x")
    }

    func testByteParts() {
        let parts = Fmt.byteParts(4_200_000_000)
        XCTAssertEqual(parts.unit, "GB")
        XCTAssertTrue(parts.number.hasPrefix("4"))
    }

    func testGigabytesKeepTwoDecimals() {
        XCTAssertEqual(Fmt.bytes(1_900_000_000), "1.90 GB")
        XCTAssertEqual(Fmt.bytes(1_320_000_000), "1.32 GB")
    }

    func testBytePartsPinnedUnit() {
        XCTAssertEqual(Fmt.byteParts(0, unitOf: 4_200_000_000).unit, "GB")
        XCTAssertEqual(Fmt.byteParts(0, unitOf: 4_200_000_000).number, "0")
        XCTAssertEqual(Fmt.byteParts(2_100_000_000, unitOf: 4_200_000_000).unit, "GB")
        XCTAssertEqual(Fmt.byteParts(0, unitOf: 5_000_000).unit, "MB")
    }

    func testHistoryDateRoundTrip() {
        let date = Fmt.historyDate("2026-12-07")!
        XCTAssertEqual(Fmt.historyString(date), "2026-12-07")
        XCTAssertNil(Fmt.historyDate("nope"))
    }

    func testDayLabels() {
        let now = Fmt.historyDate("2026-12-07")!.addingTimeInterval(3600 * 12)
        XCTAssertEqual(Fmt.day("2026-12-07", now: now), "Today")
        XCTAssertEqual(Fmt.day("2026-12-06", now: now), "Yesterday")
    }

    func testItems() {
        XCTAssertEqual(Fmt.items(1), "1 item")
        XCTAssertEqual(Fmt.items(3), "3 items")
    }
}

final class MockBackendTests: XCTestCase {
    func testScanThenCleanHonoursExclusions() async throws {
        let backend = MockBackend(scanDuration: 0, cleanDuration: 0, history: false, home: "/Users/test")
        let report = try await backend.scan { _ in }
        XCTAssertEqual(report.categories.count, 8)
        let excluded = report.categories[0].items[0]
        let result = try await backend.clean(excluding: [excluded.path]) { _ in }
        XCTAssertEqual(result.report.freedBytes, report.freedBytes - excluded.bytes)
        XCTAssertEqual(result.totalCleans, 1)
        XCTAssertEqual(result.history.count, 1)
        let state = try await backend.state()
        XCTAssertEqual(state.lifetimeBytes, result.lifetimeBytes)
    }

    func testCleanWithoutScanFails() async {
        let backend = MockBackend(scanDuration: 0, cleanDuration: 0)
        do {
            _ = try await backend.clean(excluding: []) { _ in }
            XCTFail("expected an error")
        } catch {}
    }

    func testCancelStopsScan() async {
        let backend = MockBackend(scanDuration: 2, cleanDuration: 0)
        let task = Task { try await backend.scan { _ in } }
        try? await Task.sleep(for: .milliseconds(100))
        backend.cancel()
        do {
            _ = try await task.value
            XCTFail("expected cancellation")
        } catch let error as CleanerError {
            XCTAssertTrue(error.isCancelled)
        } catch {
            XCTFail("unexpected \(error)")
        }
    }
}
