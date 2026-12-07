import Foundation
import XCTest
@testable import SpaceyKit

/// Runs against the linked Rust core (scripts/build-core.sh). Only reads and dry-runs: clean()
/// is never called here, because it would delete real files. Deletion is tested in Rust with
/// temporary directories.
final class RustBackendTests: XCTestCase {
    private var stateDirectory: URL!
    private var backend: RustBackend!

    override func setUpWithError() throws {
        guard RustBackend.coreVersion != "stub" else {
            throw XCTSkip("Rust core not built; run scripts/build-core.sh")
        }
        stateDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("spacey-tests-\(UUID().uuidString)", isDirectory: true)
        backend = RustBackend(stateDirectory: stateDirectory)
    }

    override func tearDownWithError() throws {
        backend?.cancel()
        if let stateDirectory { try? FileManager.default.removeItem(at: stateDirectory) }
    }

    func testLinksTheRustCore() {
        let version = RustBackend.coreVersion
        XCTAssertNotEqual(version, "stub")
        XCTAssertNotNil(version.range(of: #"^\d+\.\d+\.\d+"#, options: .regularExpression), version)
    }

    func testFreshStateIsEmpty() async throws {
        let state = try await backend.state()
        XCTAssertEqual(state, SpaceyState())
        XCTAssertTrue(FileManager.default.fileExists(atPath: stateDirectory.path))
    }

    func testDryRunScanReportsProgressAndDecodes() async throws {
        let events = Recorder<ScanProgress>()
        let report = try await backend.scan { events.append($0) }

        XCTAssertTrue(report.dryRun)
        XCTAssertEqual(report.itemsRemoved, report.categories.reduce(0) { $0 + $1.itemCount })
        XCTAssertEqual(report.freedBytes, report.categories.reduce(0) { $0 + $1.bytes })
        for category in report.categories {
            XCTAssertEqual(category.itemCount, category.items.count)
        }

        let progress = events.values
        XCTAssertFalse(progress.isEmpty, "no scan progress arrived")
        XCTAssertEqual(progress.first?.categoriesDone, 0)
        XCTAssertGreaterThan(progress.first?.categoriesTotal ?? 0, 0)
        XCTAssertFalse(progress.first?.category.isEmpty ?? true)
        // bytes_found only grows.
        XCTAssertEqual(progress.map(\.bytesFound), progress.map(\.bytesFound).sorted())
    }

    func testCancelStopsScan() async throws {
        let backend = try XCTUnwrap(backend)
        let started = expectation(description: "scan started")
        started.assertForOverFulfill = false
        let scan = Task { try await backend.scan { _ in started.fulfill() } }
        await fulfillment(of: [started], timeout: 30)
        backend.cancel()
        do {
            _ = try await scan.value
            XCTFail("a cancelled scan must not return a report")
        } catch let error as CleanerError {
            XCTAssertTrue(error.isCancelled, error.message)
        }
    }

    func testErrorEnvelopeBecomesCleanerError() {
        let data = Data(#"{"error":"another scan or clean is already running"}"#.utf8)
        XCTAssertThrowsError(try RustBackend.decodeEnvelope(SpaceyState.self, from: data)) { error in
            XCTAssertEqual(error as? CleanerError, CleanerError("another scan or clean is already running"))
        }
    }
}

private final class Recorder<T: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [T] = []
    func append(_ value: T) { lock.lock(); stored.append(value); lock.unlock() }
    var values: [T] { lock.lock(); defer { lock.unlock() }; return stored }
}
