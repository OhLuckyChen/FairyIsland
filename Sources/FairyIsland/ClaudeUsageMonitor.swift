import Foundation
import Compression
import os.log
import FairyIslandCore

enum UsagePackageSource: String, CaseIterable, Hashable {
    case claude
    case codex

    static let displayOrder: [UsagePackageSource] = [.claude, .codex]
}

struct UsageSnapshot: Equatable {
    let source: UsagePackageSource
    let fiveHour: Window?
    let sevenDay: Window?
    let fetchedAt: Date
    let sampledAt: Date
    let isReportedSnapshot: Bool
    let origin: Origin

    var hasData: Bool {
        fiveHour != nil || sevenDay != nil
    }

    var staleAgeText: String? {
        guard isReportedSnapshot else { return nil }
        let seconds = max(0, Int(sampledAt.timeIntervalSince(fetchedAt)))
        if seconds < 60 { return "· now" }
        if seconds < 3600 { return "· \(seconds / 60)m ago" }
        if seconds < 86_400 { return "· \(seconds / 3600)h ago" }
        return "· \(seconds / 86_400)d ago"
    }

    struct Window: Equatable {
        let usedPercentage: Double
        let resetsAt: Date?

        var formattedPercentage: String {
            "\(Int(usedPercentage.rounded()))%"
        }

        func formattedRemaining(relativeTo now: Date) -> String {
            guard let resetsAt else { return "--" }
            let seconds = max(0, Int(resetsAt.timeIntervalSince(now)))
            if seconds < 3600 {
                let minutes = max(1, seconds / 60)
                return "\(minutes)m"
            }
            if seconds < 86_400 {
                let hours = seconds / 3600
                let minutes = (seconds % 3600) / 60
                return minutes > 0 ? "\(hours)h\(minutes)m" : "\(hours)h"
            }
            let days = seconds / 86_400
            let hours = (seconds % 86_400) / 3600
            return hours > 0 ? "\(days)d\(hours)h" : "\(days)d"
        }

        var usageLevel: UsageLevel {
            switch usedPercentage {
            case ..<50:
                return .low
            case ..<80:
                return .medium
            default:
                return .high
            }
        }
    }

    enum Origin: String, Equatable {
        case codeIslandCache
        case vibeIslandRateLimits
        case vibeIslandPersistedUsage
        case codexWhamUsageCache
        case codexSession
        case codexArchivedSession
    }
}

enum UsageLevel: Equatable {
    case low
    case medium
    case high
}

@MainActor
final class PackageUsageMonitor {
    nonisolated private static let log = Logger(subsystem: AppBrand.bundleIdentifier, category: "PackageUsage")

    private let onUpdate: @MainActor ([UsagePackageSource: UsageSnapshot]) -> Void
    private var refreshTimer: Timer?
    /// Re-read local package usage sources once per minute so percentages and reset
    /// countdowns stay fresh even when no new session event arrives.
    private let refreshInterval: TimeInterval = 60

    init(onUpdate: @escaping @MainActor ([UsagePackageSource: UsageSnapshot]) -> Void) {
        self.onUpdate = onUpdate
    }

    func start() {
        stop()
        refresh()
        let timer = Timer(timeInterval: refreshInterval, repeats: true) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor [self] in
                self.refresh()
            }
        }
        refreshTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    func stop() {
        refreshTimer?.invalidate()
        refreshTimer = nil
    }

    func refresh() {
        onUpdate(Self.loadSnapshots())
    }

    private nonisolated static func loadSnapshots() -> [UsagePackageSource: UsageSnapshot] {
        let sampledAt = Date()
        var snapshots: [UsagePackageSource: UsageSnapshot] = [:]

        if let claudeSnapshot = loadClaudeSnapshot(sampledAt: sampledAt) {
            snapshots[.claude] = claudeSnapshot
        }
        if let codexSnapshot = loadCodexSnapshot(sampledAt: sampledAt) {
            snapshots[.codex] = codexSnapshot
        }

        return snapshots
    }

    private nonisolated static func loadClaudeSnapshot(sampledAt: Date) -> UsageSnapshot? {
        let candidates: [(String, UsageSnapshot.Origin)] = [
            (AppBrand.supportFile("claude-rate-limits.json"), .codeIslandCache),
            (NSHomeDirectory() + "/.vibe-island/cache/rl.json", .vibeIslandRateLimits),
            (NSHomeDirectory() + "/.vibe-island/cache/usage-persist.json", .vibeIslandPersistedUsage),
        ].filter { !$0.0.isEmpty }

        var best: UsageSnapshot?
        for (path, origin) in candidates {
            guard let snapshot = claudeSnapshot(at: path, origin: origin, sampledAt: sampledAt) else { continue }
            guard snapshot.hasData else { continue }
            if let best, best.fetchedAt >= snapshot.fetchedAt {
                continue
            }
            best = snapshot
        }
        return best
    }

    private nonisolated static func claudeSnapshot(
        at path: String,
        origin: UsageSnapshot.Origin,
        sampledAt: Date
    ) -> UsageSnapshot? {
        guard let data = FileManager.default.contents(atPath: path) else { return nil }
        do {
            let payload = try JSONDecoder().decode(ClaudeCachePayload.self, from: data)
            let fallbackDate = fileModificationDate(at: path) ?? sampledAt
            let fetchedAt = payload.fetchedAt.map(Date.init(timeIntervalSince1970:)) ?? fallbackDate
            let snapshot = UsageSnapshot(
                source: .claude,
                fiveHour: payload.fiveHour?.window,
                sevenDay: payload.sevenDay?.window,
                fetchedAt: fetchedAt,
                sampledAt: sampledAt,
                isReportedSnapshot: false,
                origin: origin
            )
            return snapshot.hasData ? snapshot : nil
        } catch {
            log.debug("Failed to parse Claude usage cache at \(path, privacy: .public): \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    private nonisolated static func loadCodexSnapshot(sampledAt: Date) -> UsageSnapshot? {
        if let whamSnapshot = loadCodexWhamCacheSnapshot(sampledAt: sampledAt) {
            return whamSnapshot
        }
        return loadCodexSessionSnapshot(sampledAt: sampledAt)
    }

    private nonisolated static func loadCodexWhamCacheSnapshot(sampledAt: Date) -> UsageSnapshot? {
        let directories = [
            URL(fileURLWithPath: NSHomeDirectory() + "/Library/Application Support/Codex/Cache/Cache_Data", isDirectory: true),
            URL(fileURLWithPath: NSHomeDirectory() + "/Library/Application Support/Codex/Partitions/codex-browser-app/Cache/Cache_Data", isDirectory: true),
        ]
        let resourceKeys: Set<URLResourceKey> = [.contentModificationDateKey]

        for directory in directories {
            guard let urls = try? FileManager.default.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: Array(resourceKeys),
                options: [.skipsHiddenFiles]
            ) else { continue }

            let cacheFiles = urls
                .filter { $0.hasDirectoryPath == false && $0.lastPathComponent != "index" }
                .sorted {
                    let lhs = (try? $0.resourceValues(forKeys: resourceKeys).contentModificationDate) ?? .distantPast
                    let rhs = (try? $1.resourceValues(forKeys: resourceKeys).contentModificationDate) ?? .distantPast
                    return lhs > rhs
                }

            for url in cacheFiles {
                let fallbackDate = (try? url.resourceValues(forKeys: resourceKeys).contentModificationDate) ?? sampledAt
                guard let data = try? Data(contentsOf: url),
                      let snapshot = codexWhamSnapshot(from: data, sampledAt: sampledAt, fallbackDate: fallbackDate)
                else { continue }
                return snapshot
            }
        }

        return nil
    }

    nonisolated static func codexWhamSnapshot(from data: Data, sampledAt: Date, fallbackDate: Date) -> UsageSnapshot? {
        let needle = Data("https://chatgpt.com/backend-api/wham/usage".utf8)
        let httpNeedle = Data("HTTP/1.1".utf8)

        guard let bodyURLRange = data.range(of: needle),
              let httpRange = data.range(of: httpNeedle, options: [], in: bodyURLRange.upperBound..<data.count)
        else { return nil }

        let startUpperBound = min(bodyURLRange.upperBound + 32, httpRange.lowerBound)
        guard bodyURLRange.upperBound < startUpperBound else { return nil }

        let bodySearchRange = bodyURLRange.upperBound..<startUpperBound
        let endSearchRange = bodySearchRange.lowerBound..<httpRange.lowerBound

        for start in bodySearchRange {
            guard start < endSearchRange.upperBound else { break }
            for end in stride(from: endSearchRange.upperBound, to: start, by: -1) {
                let compressedBody = data[start..<end]
                guard let decodedBody = decompressBrotli(Data(compressedBody)),
                      decodedBody.first == UInt8(ascii: "{"),
                      let payload = try? JSONDecoder().decode(CodexWhamUsagePayload.self, from: decodedBody)
                else { continue }

                let headerDate = httpHeaderValue(named: "date", in: data, startingAt: httpRange.lowerBound)
                    .flatMap(rfc1123DateFormatter.date(from:))
                let fetchedAt = headerDate ?? fallbackDate

                let snapshot = UsageSnapshot(
                    source: .codex,
                    fiveHour: payload.rateLimit?.primaryWindow?.window,
                    sevenDay: payload.rateLimit?.secondaryWindow?.window,
                    fetchedAt: fetchedAt,
                    sampledAt: sampledAt,
                    isReportedSnapshot: false,
                    origin: .codexWhamUsageCache
                )
                return snapshot.hasData ? snapshot : nil
            }
        }

        return nil
    }

    private nonisolated static func loadCodexSessionSnapshot(sampledAt: Date) -> UsageSnapshot? {
        let directories: [(URL, UsageSnapshot.Origin)] = [
            (URL(fileURLWithPath: NSHomeDirectory() + "/.codex/sessions", isDirectory: true), .codexSession),
            (URL(fileURLWithPath: NSHomeDirectory() + "/.codex/archived_sessions", isDirectory: true), .codexArchivedSession),
        ]
        let resourceKeys: Set<URLResourceKey> = [.contentModificationDateKey]
        var bestSnapshot: UsageSnapshot?

        for (directory, origin) in directories {
            guard let enumerator = FileManager.default.enumerator(
                at: directory,
                includingPropertiesForKeys: Array(resourceKeys),
                options: [.skipsHiddenFiles]
            ) else { continue }

            for case let url as URL in enumerator where url.pathExtension == "jsonl" {
                guard let candidate = latestCodexRateLimits(in: url) else { continue }
                let snapshot = UsageSnapshot(
                    source: .codex,
                    fiveHour: candidate.fiveHour,
                    sevenDay: candidate.sevenDay,
                    fetchedAt: candidate.timestamp,
                    sampledAt: sampledAt,
                    isReportedSnapshot: true,
                    origin: origin
                )
                guard snapshot.hasData else { continue }
                if let bestSnapshot, bestSnapshot.fetchedAt >= snapshot.fetchedAt {
                    continue
                }
                bestSnapshot = snapshot
            }
        }

        return bestSnapshot
    }

    private nonisolated static func latestCodexRateLimits(
        in url: URL
    ) -> (timestamp: Date, fiveHour: UsageSnapshot.Window?, sevenDay: UsageSnapshot.Window?)? {
        guard let contents = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        let iso8601WithFractionalSeconds = ISO8601DateFormatter()
        iso8601WithFractionalSeconds.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let iso8601 = ISO8601DateFormatter()
        iso8601.formatOptions = [.withInternetDateTime]

        var best: (timestamp: Date, fiveHour: UsageSnapshot.Window?, sevenDay: UsageSnapshot.Window?)?
        contents.enumerateLines { line, _ in
            guard line.contains("\"rate_limits\""),
                  let data = line.data(using: .utf8),
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let payload = object["payload"] as? [String: Any],
                  let rateLimits = payload["rate_limits"] as? [String: Any],
                  let timestampString = object["timestamp"] as? String,
                  let timestamp = iso8601WithFractionalSeconds.date(from: timestampString) ?? iso8601.date(from: timestampString)
            else { return }

            let fiveHour = codexWindow(from: rateLimits["primary"] as? [String: Any])
            let sevenDay = codexWindow(from: rateLimits["secondary"] as? [String: Any])
            guard fiveHour != nil || sevenDay != nil else { return }

            if let best, best.timestamp >= timestamp {
                return
            }
            best = (timestamp: timestamp, fiveHour: fiveHour, sevenDay: sevenDay)
        }

        return best
    }

    private nonisolated static func codexWindow(from payload: [String: Any]?) -> UsageSnapshot.Window? {
        guard let payload,
              let usedPercentage = doubleValue(payload["used_percent"])
        else { return nil }

        var resetsAt: Date?
        if let epoch = doubleValue(payload["resets_at"]) {
            resetsAt = Date(timeIntervalSince1970: epoch)
        }

        return UsageSnapshot.Window(
            usedPercentage: usedPercentage,
            resetsAt: resetsAt
        )
    }

    private nonisolated static func doubleValue(_ value: Any?) -> Double? {
        switch value {
        case let double as Double:
            return double
        case let int as Int:
            return Double(int)
        case let number as NSNumber:
            return number.doubleValue
        case let string as String:
            return Double(string)
        default:
            return nil
        }
    }

    private nonisolated static func fileModificationDate(at path: String) -> Date? {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: path) else { return nil }
        return attributes[.modificationDate] as? Date
    }

    private nonisolated static func decompressBrotli(_ data: Data) -> Data? {
        guard !data.isEmpty else { return nil }
        let destinationCapacity = max(64 * 1024, data.count * 32)
        var destination = Data(count: destinationCapacity)
        let decodedSize = destination.withUnsafeMutableBytes { destinationBuffer in
            data.withUnsafeBytes { sourceBuffer in
                guard let destinationBase = destinationBuffer.bindMemory(to: UInt8.self).baseAddress,
                      let sourceBase = sourceBuffer.bindMemory(to: UInt8.self).baseAddress
                else { return 0 }
                return compression_decode_buffer(
                    destinationBase,
                    destinationCapacity,
                    sourceBase,
                    sourceBuffer.count,
                    nil,
                    COMPRESSION_BROTLI
                )
            }
        }
        guard decodedSize > 0 else { return nil }
        destination.count = decodedSize
        return destination
    }

    private nonisolated static func httpHeaderValue(named name: String, in data: Data, startingAt offset: Int) -> String? {
        let upperBound = min(data.count, offset + 2048)
        let headerBytes = data[offset..<upperBound]
        let normalized = String(decoding: headerBytes, as: UTF8.self)
            .split(separator: "\0")
            .map(String.init)

        let prefix = "\(name.lowercased()):"
        for line in normalized {
            let lowercaseLine = line.lowercased()
            guard lowercaseLine.hasPrefix(prefix) else { continue }
            return String(line.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return nil
    }

    nonisolated private static let rfc1123DateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        return formatter
    }()
}

private struct ClaudeCachePayload: Decodable {
    let fetchedAt: Double?
    let fiveHour: ClaudeLimitPayload?
    let sevenDay: ClaudeLimitPayload?

    enum CodingKeys: String, CodingKey {
        case fetchedAt = "fetched_at"
        case fiveHour = "five_hour"
        case sevenDay = "seven_day"
    }
}

private struct ClaudeLimitPayload: Decodable {
    let usedPercentage: Double?
    let utilization: Double?
    let resetsAtEpoch: Double?
    let resetsAtString: String?

    enum CodingKeys: String, CodingKey {
        case usedPercentage = "used_percentage"
        case utilization
        case resetsAt = "resets_at"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        usedPercentage = try container.decodeIfPresent(Double.self, forKey: .usedPercentage)
        utilization = try container.decodeIfPresent(Double.self, forKey: .utilization)

        if let doubleValue = try? container.decodeIfPresent(Double.self, forKey: .resetsAt) {
            resetsAtEpoch = doubleValue
            resetsAtString = nil
            return
        }
        if let intValue = try? container.decodeIfPresent(Int.self, forKey: .resetsAt) {
            resetsAtEpoch = Double(intValue)
            resetsAtString = nil
            return
        }

        resetsAtEpoch = nil
        resetsAtString = try container.decodeIfPresent(String.self, forKey: .resetsAt)
    }

    var window: UsageSnapshot.Window? {
        guard let percentage = normalizedPercentage else { return nil }
        return UsageSnapshot.Window(
            usedPercentage: percentage,
            resetsAt: normalizedResetDate
        )
    }

    private var normalizedPercentage: Double? {
        if let usedPercentage { return usedPercentage }
        if let utilization { return utilization }
        return nil
    }

    private var normalizedResetDate: Date? {
        if let resetsAtEpoch {
            return Date(timeIntervalSince1970: resetsAtEpoch)
        }
        guard let resetsAtString, !resetsAtString.isEmpty else { return nil }
        return ISO8601DateFormatter().date(from: resetsAtString)
    }
}

private struct CodexWhamUsagePayload: Decodable {
    let rateLimit: CodexWhamRateLimitPayload?

    enum CodingKeys: String, CodingKey {
        case rateLimit = "rate_limit"
    }
}

private struct CodexWhamRateLimitPayload: Decodable {
    let primaryWindow: CodexWhamWindowPayload?
    let secondaryWindow: CodexWhamWindowPayload?

    enum CodingKeys: String, CodingKey {
        case primaryWindow = "primary_window"
        case secondaryWindow = "secondary_window"
    }
}

private struct CodexWhamWindowPayload: Decodable {
    let usedPercent: Double?
    let resetAt: Double?

    enum CodingKeys: String, CodingKey {
        case usedPercent = "used_percent"
        case resetAt = "reset_at"
    }

    var window: UsageSnapshot.Window? {
        guard let usedPercent else { return nil }
        let resetsAt = resetAt.map(Date.init(timeIntervalSince1970:))
        return UsageSnapshot.Window(usedPercentage: usedPercent, resetsAt: resetsAt)
    }
}
