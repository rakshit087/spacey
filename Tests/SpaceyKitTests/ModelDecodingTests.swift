import XCTest
@testable import SpaceyKit

final class ModelDecodingTests: XCTestCase {
    func testDecodesSnakeCaseReport() throws {
        let json = #"{"dry_run":true,"freed_bytes":10,"items_removed":1,"categories":[{"name":"Caches","bytes":10,"item_count":1,"items":[{"path":"/a","bytes":10}]}],"warnings":[]}"#
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let report = try decoder.decode(CleanReport.self, from: Data(json.utf8))
        XCTAssertEqual(report.categories.first?.itemCount, 1)
    }
}
