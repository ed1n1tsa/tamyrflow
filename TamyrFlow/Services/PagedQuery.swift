import Foundation

/// The server caps one reply at 1000 rows. A week of watch history is longer than that.
@MainActor
enum PagedQuery {
    static let pageSize = 1000
    private static let maxPages = 40

    /// `page` must return rows newest first, so an interrupted or capped load keeps the fresh ones.
    static func rows<Row>(_ page: (_ from: Int, _ to: Int) async throws -> [Row]) async throws -> [Row] {
        var result: [Row] = []
        for index in 0..<maxPages {
            let rows = try await page(index * pageSize, (index + 1) * pageSize - 1)
            result += rows
            if rows.count < pageSize { break }
        }
        return result
    }
}
