import XCTest
import Compression
@testable import FairyIsland

final class PackageUsageMonitorTests: XCTestCase {
    func testCodexWhamSnapshotParsesCacheEntry() throws {
        let payload = """
        {
          "rate_limit": {
            "primary_window": {
              "used_percent": 6,
              "reset_at": 1776535765
            },
            "secondary_window": {
              "used_percent": 14,
              "reset_at": 1776999163
            }
          }
        }
        """
        let compressedPayload = try XCTUnwrap(compressBrotli(Data(payload.utf8)))
        let cacheEntry = Data("1/0/https://chatgpt.com/backend-api/wham/usage".utf8)
            + compressedPayload
            + Data("HTTP/1.1 200\0date:Sat, 18 Apr 2026 14:18:45 GMT\0content-encoding:br\0".utf8)

        let sampledAt = Date(timeIntervalSince1970: 1_776_521_924)
        let fallbackDate = Date(timeIntervalSince1970: 1_776_521_800)
        let snapshot = PackageUsageMonitor.codexWhamSnapshot(
            from: cacheEntry,
            sampledAt: sampledAt,
            fallbackDate: fallbackDate
        )

        XCTAssertEqual(snapshot?.origin, .codexWhamUsageCache)
        XCTAssertEqual(snapshot?.fiveHour?.usedPercentage, 6)
        XCTAssertEqual(snapshot?.sevenDay?.usedPercentage, 14)
        XCTAssertFalse(snapshot?.isReportedSnapshot ?? true)
    }

    func testUsageDisplaysUsedPercentageForAllSources() {
        let window = UsageSnapshot.Window(
            usedPercentage: 3,
            resetsAt: Date(timeIntervalSince1970: 1_776_535_765)
        )

        XCTAssertEqual(window.formattedPercentage, "3%")
        XCTAssertEqual(window.usageLevel, .low)
    }

    func testRelativeCountdownFormatting() {
        let now = Date(timeIntervalSince1970: 1_776_520_000)

        let shortWindow = UsageSnapshot.Window(
            usedPercentage: 10,
            resetsAt: now.addingTimeInterval(15 * 60)
        )
        XCTAssertEqual(shortWindow.formattedRemaining(relativeTo: now), "15m")

        let sameDayWindow = UsageSnapshot.Window(
            usedPercentage: 10,
            resetsAt: now.addingTimeInterval((4 * 3600) + (12 * 60))
        )
        XCTAssertEqual(sameDayWindow.formattedRemaining(relativeTo: now), "4h12m")

        let multiDayWindow = UsageSnapshot.Window(
            usedPercentage: 10,
            resetsAt: now.addingTimeInterval((5 * 86_400) + (20 * 3600) + (48 * 60))
        )
        XCTAssertEqual(multiDayWindow.formattedRemaining(relativeTo: now), "5d20h")
    }

    private func compressBrotli(_ data: Data) -> Data? {
        guard !data.isEmpty else { return nil }
        let destinationCapacity = max(64 * 1024, data.count * 8)
        var destination = Data(count: destinationCapacity)
        let encodedSize = destination.withUnsafeMutableBytes { destinationBuffer in
            data.withUnsafeBytes { sourceBuffer in
                guard let destinationBase = destinationBuffer.bindMemory(to: UInt8.self).baseAddress,
                      let sourceBase = sourceBuffer.bindMemory(to: UInt8.self).baseAddress
                else { return 0 }
                return compression_encode_buffer(
                    destinationBase,
                    destinationCapacity,
                    sourceBase,
                    sourceBuffer.count,
                    nil,
                    COMPRESSION_BROTLI
                )
            }
        }
        guard encodedSize > 0 else { return nil }
        destination.count = encodedSize
        return destination
    }
}
