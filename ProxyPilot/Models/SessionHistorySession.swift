import Foundation
import ProxyPilotCore

struct SessionHistorySession: Identifiable, Equatable, Sendable {
    struct ModelCount: Equatable, Sendable {
        let model: String
        let count: Int
    }

    private struct Summary: Equatable, Sendable {
        let startedAt: Date?
        let endedAt: Date?
        let requestCount: Int
        let totalPromptTokens: Int
        let totalCompletionTokens: Int
        let totalTokens: Int
        let totalPromptCacheHitTokens: Int
        let totalPromptCacheMissTokens: Int
        let totalPromptCacheWriteTokens: Int
        let tokenAccountingAvailable: Bool
        let cacheAccountingAvailable: Bool
        let cacheHitRate: Double?
        let totalTokensFormatted: String
        let modelDistribution: [ModelCount]
        let p95Latency: TimeInterval?
    }

    let id: String
    let source: String
    let requests: [ProxyPilotCore.RequestRecord]
    private let summary: Summary

    var startedAt: Date? { summary.startedAt }
    var endedAt: Date? { summary.endedAt }
    var requestCount: Int { summary.requestCount }
    var totalPromptTokens: Int { summary.totalPromptTokens }
    var totalCompletionTokens: Int { summary.totalCompletionTokens }
    var totalTokens: Int { summary.totalTokens }
    var totalPromptCacheHitTokens: Int { summary.totalPromptCacheHitTokens }
    var totalPromptCacheMissTokens: Int { summary.totalPromptCacheMissTokens }
    var totalPromptCacheWriteTokens: Int { summary.totalPromptCacheWriteTokens }
    var tokenAccountingAvailable: Bool { summary.tokenAccountingAvailable }
    var cacheAccountingAvailable: Bool { summary.cacheAccountingAvailable }
    var cacheHitRate: Double? { summary.cacheHitRate }
    var totalTokensFormatted: String { summary.totalTokensFormatted }
    var modelDistribution: [ModelCount] { summary.modelDistribution }
    var p95Latency: TimeInterval? { summary.p95Latency }
    static func sourceLabel(for source: String) -> String {
        switch source.lowercased() {
        case "repogps": "RepoGPS"
        case "xcode-agent": "ProxyPilot Agent"
        case "epiphyte": "Epiphyte"
        default: source.uppercased()
        }
    }
    var sourceLabel: String { Self.sourceLabel(for: source) }
    var isRepoGPS: Bool { source.caseInsensitiveCompare("repogps") == .orderedSame }

    init(id: String, source: String, requests: [ProxyPilotCore.RequestRecord]) {
        self.id = id
        self.source = source
        self.requests = requests
        self.summary = Self.makeSummary(for: requests)
    }

    static func build(from events: [SessionReportEvent]) -> [SessionHistorySession] {
        Dictionary(grouping: events, by: \.sessionID)
            .map { sessionID, events in
                let sortedEvents = events.sorted { $0.record.timestamp < $1.record.timestamp }
                let source = sortedEvents.first?.source ?? "unknown"
                return SessionHistorySession(
                    id: sessionID,
                    source: source,
                    requests: sortedEvents.map(\.record)
                )
            }
            .sorted {
                ($0.endedAt ?? .distantPast) > ($1.endedAt ?? .distantPast)
            }
    }

    private static func makeSummary(for requests: [ProxyPilotCore.RequestRecord]) -> Summary {
        var startedAt: Date?
        var endedAt: Date?
        var totalPromptTokens = 0
        var totalCompletionTokens = 0
        var totalPromptCacheHitTokens = 0
        var totalPromptCacheMissTokens = 0
        var totalPromptCacheWriteTokens = 0
        var modelCounts: [String: Int] = [:]
        var durations: [TimeInterval] = []
        var tokenAccountingAvailable = false
        // A failed request used no tokens; that is known, not missing.
        var everyRequestFailed = !requests.isEmpty
        durations.reserveCapacity(requests.count)

        for request in requests {
            if startedAt == nil {
                startedAt = request.timestamp
            }
            endedAt = request.timestamp
            totalPromptTokens += request.promptTokens
            totalCompletionTokens += request.completionTokens
            totalPromptCacheHitTokens += request.promptCacheHitTokens ?? 0
            totalPromptCacheMissTokens += request.promptCacheMissTokens ?? 0
            totalPromptCacheWriteTokens += request.promptCacheWriteTokens ?? 0
            if request.promptTokens > 0
                || request.completionTokens > 0
                || request.promptCacheHitTokens != nil
                || request.promptCacheMissTokens != nil
                || request.promptCacheWriteTokens != nil {
                tokenAccountingAvailable = true
            }
            if request.upstreamFailure == nil { everyRequestFailed = false }
            modelCounts[request.model, default: 0] += 1
            durations.append(request.durationSeconds)
        }

        let totalTokens = totalPromptTokens + totalCompletionTokens
        let measured = requests.filter { $0.promptCacheHitTokens != nil && $0.promptCacheMissTokens != nil }
        let measuredHits = measured.reduce(0) { $0 + ($1.promptCacheHitTokens ?? 0) }
        let cacheHitTotal = measuredHits + measured.reduce(0) { $0 + ($1.promptCacheMissTokens ?? 0) }
        let cacheHitRate = cacheHitTotal > 0 ? Double(measuredHits) / Double(cacheHitTotal) : nil

        return Summary(
            startedAt: startedAt,
            endedAt: endedAt,
            requestCount: requests.count,
            totalPromptTokens: totalPromptTokens,
            totalCompletionTokens: totalCompletionTokens,
            totalTokens: totalTokens,
            totalPromptCacheHitTokens: totalPromptCacheHitTokens,
            totalPromptCacheMissTokens: totalPromptCacheMissTokens,
            totalPromptCacheWriteTokens: totalPromptCacheWriteTokens,
            tokenAccountingAvailable: tokenAccountingAvailable || everyRequestFailed,
            cacheAccountingAvailable: requests.contains { $0.promptCacheHitTokens != nil || $0.promptCacheMissTokens != nil || $0.promptCacheWriteTokens != nil },
            cacheHitRate: cacheHitRate,
            totalTokensFormatted: Self.formatTokens(totalTokens),
            modelDistribution: modelCounts
                .map { ModelCount(model: $0.key, count: $0.value) }
                .sorted {
                    if $0.count != $1.count { return $0.count > $1.count }
                    return $0.model < $1.model
                },
            p95Latency: Self.percentile(durations, percentile: 0.95)
        )
    }

    private static func formatTokens(_ totalTokens: Int) -> String {
        if totalTokens >= 1_000_000 {
            return String(format: "%.1fM", Double(totalTokens) / 1_000_000)
        }
        if totalTokens >= 1_000 {
            return String(format: "%.1fK", Double(totalTokens) / 1_000)
        }
        return "\(totalTokens)"
    }

    private static func percentile(_ values: [TimeInterval], percentile: Double) -> TimeInterval? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        if sorted.count == 1 { return sorted[0] }
        let clamped = min(max(percentile, 0), 1)
        let position = clamped * Double(sorted.count - 1)
        let lower = Int(position.rounded(.down))
        let upper = Int(position.rounded(.up))
        if lower == upper { return sorted[lower] }
        let weight = position - Double(lower)
        return sorted[lower] + ((sorted[upper] - sorted[lower]) * weight)
    }
}

enum SessionInputOutputLogAvailability: Equatable {
    case hasRecords(count: Int)
    case retentionExpired(retention: InputOutputLoggingRetention)
    case masterLoggingDisabled
    case cliCaptureDisabled
    case enabledWaitingForRecords
}

enum SessionHistoryDisplayPolicy {
    static let defaultVisibleRequestLimit = 25
    static let defaultVisibleLogLimit = 20

    static func visibleRequests(for session: SessionHistorySession, showAll: Bool) -> [RequestRecord] {
        guard !showAll else { return session.requests }
        return Array(session.requests.prefix(defaultVisibleRequestLimit))
    }

    static func hiddenRequestCount(for session: SessionHistorySession, showAll: Bool) -> Int {
        guard !showAll else { return 0 }
        return max(0, session.requests.count - defaultVisibleRequestLimit)
    }

    static func visibleLogs(
        _ logs: [SessionHistoryLogRecordViewModel],
        showAll: Bool
    ) -> [SessionHistoryLogRecordViewModel] {
        guard !showAll else { return logs }
        return Array(logs.prefix(defaultVisibleLogLimit))
    }

    static func hiddenLogCount(
        _ logs: [SessionHistoryLogRecordViewModel],
        showAll: Bool
    ) -> Int {
        guard !showAll else { return 0 }
        return max(0, logs.count - defaultVisibleLogLimit)
    }
}

enum SessionHistorySensitiveCopy {
    static let menuSectionTitle = "Decrypted prompt/output logs"
    static let jsonlMenuTitle = "Prompt/output logs as JSONL (decrypted)"
    static let markdownMenuTitle = "Prompt/output logs as Markdown (decrypted)"
    static let inlineNotice = "Prompt/output records may include source snippets, local file paths, credentials pasted into prompts, and other private project context. Copy and export actions produce decrypted content."
}

extension SessionHistorySession {
    var usesCLIInputOutputCapture: Bool {
        let normalizedSource = source.lowercased()
        return normalizedSource == "cli" || normalizedSource == "mcp" || isRepoGPS
    }

    func inputOutputLogAvailability(
        masterLoggingEnabled: Bool,
        cliLoggingEnabled: Bool,
        matchingRecordCount: Int,
        retention: InputOutputLoggingRetention = .twentyFourHoursDefault,
        now: Date = Date()
    ) -> SessionInputOutputLogAvailability {
        if matchingRecordCount > 0 {
            return .hasRecords(count: matchingRecordCount)
        }
        if !masterLoggingEnabled {
            return .masterLoggingDisabled
        }
        if usesCLIInputOutputCapture && !cliLoggingEnabled {
            return .cliCaptureDisabled
        }
        if let duration = retention.durationSeconds,
           let endedAt,
           endedAt.addingTimeInterval(duration) <= now {
            return .retentionExpired(retention: retention)
        }
        return .enabledWaitingForRecords
    }
}

struct SessionHistoryLogRecordViewModel: Identifiable, Equatable {
    let index: Int
    let record: InputOutputLogRecord
    let tokenCounts: SessionHistoryLogTokenCounts?

    var id: UUID { record.id }

    static func matching(
        _ records: [InputOutputLogRecord],
        session: SessionHistorySession
    ) -> [SessionHistoryLogRecordViewModel] {
        let sortedRecords = sortedMatchingRecords(records, sessionID: session.id)
        let sortedRequests = session.requests.sorted { $0.timestamp < $1.timestamp }
        let tokenCountsByRecordID = confidentTokenCountsByRecordID(
            records: sortedRecords,
            requests: sortedRequests
        )
        return sortedRecords
            .enumerated()
            .map { offset, record in
                SessionHistoryLogRecordViewModel(
                    index: offset + 1,
                    record: record,
                    tokenCounts: tokenCountsByRecordID[record.id]
                )
            }
    }

    static func matching(
        _ records: [InputOutputLogRecord],
        sessionID: String
    ) -> [SessionHistoryLogRecordViewModel] {
        sortedMatchingRecords(records, sessionID: sessionID)
            .enumerated()
            .map { offset, record in
                SessionHistoryLogRecordViewModel(index: offset + 1, record: record, tokenCounts: nil)
            }
    }

    private static func sortedMatchingRecords(
        _ records: [InputOutputLogRecord],
        sessionID: String
    ) -> [InputOutputLogRecord] {
        records
            .filter { $0.sessionID == sessionID }
            .sorted {
                if $0.timestamp != $1.timestamp { return $0.timestamp < $1.timestamp }
                return $0.id.uuidString < $1.id.uuidString
            }
    }

    private static func confidentTokenCountsByRecordID(
        records: [InputOutputLogRecord],
        requests: [RequestRecord]
    ) -> [UUID: SessionHistoryLogTokenCounts] {
        guard !records.isEmpty, records.count == requests.count else { return [:] }

        var remainingRequests = requests
        var tokenCountsByRecordID: [UUID: SessionHistoryLogTokenCounts] = [:]
        for record in records {
            let candidates = remainingRequests.enumerated().filter { _, request in
                request.path == record.path
                    && request.wasStreaming == record.wasStreaming
                    && abs(request.timestamp.timeIntervalSince(record.timestamp)) <= 1
            }
            guard candidates.count == 1, let match = candidates.first else {
                return [:]
            }
            if let tokenCounts = SessionHistoryLogTokenCounts(request: match.element) {
                tokenCountsByRecordID[record.id] = tokenCounts
            }
            remainingRequests.remove(at: match.offset)
        }

        return remainingRequests.isEmpty ? tokenCountsByRecordID : [:]
    }
}

struct SessionHistoryLogTokenCounts: Equatable {
    let promptTokens: Int
    let completionTokens: Int
    let promptCacheHitTokens: Int?
    let promptCacheMissTokens: Int?
    let promptCacheWriteTokens: Int?

    init?(request: RequestRecord) {
        guard request.hasTokenTelemetry else { return nil }
        self.promptTokens = request.promptTokens
        self.completionTokens = request.completionTokens
        self.promptCacheHitTokens = request.promptCacheHitTokens
        self.promptCacheMissTokens = request.promptCacheMissTokens
        self.promptCacheWriteTokens = request.promptCacheWriteTokens
    }

    var totalTokens: Int { promptTokens + completionTokens }
}

private extension RequestRecord {
    var hasTokenTelemetry: Bool {
        promptTokens > 0
            || completionTokens > 0
            || promptCacheHitTokens != nil
            || promptCacheMissTokens != nil
            || promptCacheWriteTokens != nil
    }
}

extension InputOutputLogContent {
    var sessionHistoryText: String {
        switch encoding {
        case .utf8:
            return text ?? ""
        case .base64:
            return base64 ?? ""
        }
    }

    var sessionHistoryEncodingLabel: String {
        switch encoding {
        case .utf8:
            return "UTF-8"
        case .base64:
            return "Base64"
        }
    }
}

struct SessionHistorySessionExport: Codable {
    let sessionID: String
    let source: String
    let startedAt: Date?
    let endedAt: Date?
    let requestCount: Int
    let totalPromptTokens: Int
    let totalCompletionTokens: Int
    let totalTokens: Int
    let requests: [ProxyPilotCore.RequestRecord]

    init(session: SessionHistorySession) {
        sessionID = session.id
        source = session.source
        startedAt = session.startedAt
        endedAt = session.endedAt
        requestCount = session.requestCount
        totalPromptTokens = session.totalPromptTokens
        totalCompletionTokens = session.totalCompletionTokens
        totalTokens = session.totalTokens
        requests = session.requests
    }
}

enum SessionHistoryFileExport {
    static func json(for session: SessionHistorySession) throws -> String {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return String(decoding: try encoder.encode(SessionHistorySessionExport(session: session)), as: UTF8.self)
    }

    static let csvHeader = "sessionID,source,timestamp,model,promptTokens,completionTokens,promptCacheHitTokens,promptCacheMissTokens,promptCacheWriteTokens,durationSeconds,path,wasStreaming,promptCachingMode,promptCacheStrategy,promptCacheApplied"

    static func csv(for session: SessionHistorySession) -> String {
        let formatter = ISO8601DateFormatter()
        var lines = [csvHeader]
        for request in session.requests {
            let cacheHitTokens = request.promptCacheHitTokens.map { String($0) } ?? ""
            let cacheMissTokens = request.promptCacheMissTokens.map { String($0) } ?? ""
            let cacheWriteTokens = request.promptCacheWriteTokens.map { String($0) } ?? ""
            let cacheApplied = request.promptCacheApplied.map { String($0) } ?? ""
            let fields: [String] = [
                session.id,
                session.source,
                formatter.string(from: request.timestamp),
                request.model,
                String(request.promptTokens),
                String(request.completionTokens),
                cacheHitTokens,
                cacheMissTokens,
                cacheWriteTokens,
                String(request.durationSeconds),
                request.path,
                String(request.wasStreaming),
                request.promptCachingMode ?? "",
                request.promptCacheStrategy ?? "",
                cacheApplied
            ]
            lines.append(fields.map(csvEscapedField).joined(separator: ","))
        }
        return lines.joined(separator: "\r\n")
    }

    private static func csvEscapedField(_ field: String) -> String {
        let formulaSafeValue: String
        switch field.unicodeScalars.first {
        case "=", "+", "-", "@", "\t", "\r", "\n":
            formulaSafeValue = "'" + field
        default:
            formulaSafeValue = field
        }

        if formulaSafeValue.contains(",") || formulaSafeValue.contains("\"") || formulaSafeValue.contains("\n") || formulaSafeValue.contains("\r") {
            let escaped = formulaSafeValue.replacingOccurrences(of: "\"", with: "\"\"")
            return "\"\(escaped)\""
        }
        return formulaSafeValue
    }
}

enum SessionHistoryLogExport {
    static func json(for record: InputOutputLogRecord) throws -> String {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return String(decoding: try encoder.encode(record), as: UTF8.self)
    }

    static func jsonl(for records: [InputOutputLogRecord]) throws -> String {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return try records
            .map { String(decoding: try encoder.encode($0), as: UTF8.self) }
            .joined(separator: "\n") + (records.isEmpty ? "" : "\n")
    }

    static func markdown(for records: [InputOutputLogRecord]) -> String {
        records.enumerated()
            .map { offset, record in
                "# Log \(offset + 1)\n\n" + markdown(for: record)
            }
            .joined(separator: "\n\n---\n\n")
    }

    static func markdown(for record: InputOutputLogRecord) -> String {
        var lines: [String] = [
            "- ID: `\(record.id.uuidString)`",
            "- Time: \(record.timestamp.formatted(date: .abbreviated, time: .standard))",
            "- Source: \(record.source)",
            "- Provider: \(record.provider)",
            "- Model: `\(record.model)`",
            "- Path: `\(record.path)`",
            "- Streaming: \(record.wasStreaming ? "Yes" : "No")",
            "- Status: \(record.statusCode.map(String.init) ?? "Unknown")",
            ""
        ]

        if record.outputTruncated == true {
            lines.append("> Output captured up to the streaming cap and was truncated. JSONL export preserves the truncation flag.")
            lines.append("")
        }

        if let input = record.input {
            let fence = markdownFence(for: input.sessionHistoryText)
            lines.append("## Prompt")
            lines.append("")
            lines.append("\(fence)\(markdownFenceLanguage(for: input))")
            lines.append(input.sessionHistoryText)
            lines.append(fence)
            lines.append("")
        }

        if let output = record.output {
            let fence = markdownFence(for: output.sessionHistoryText)
            lines.append("## Output")
            lines.append("")
            lines.append("\(fence)\(markdownFenceLanguage(for: output))")
            lines.append(output.sessionHistoryText)
            lines.append(fence)
        }

        return lines.joined(separator: "\n")
    }

    private static func markdownFenceLanguage(for content: InputOutputLogContent) -> String {
        guard content.encoding == .utf8 else { return "text" }
        let trimmed = content.sessionHistoryText.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.hasPrefix("{") || trimmed.hasPrefix("[") ? "json" : "text"
    }

    /// CommonMark requires the closing fence to be at least as long as the
    /// opening fence and longer than any inner backtick run. Captured LLM
    /// output routinely contains ` ```swift ` blocks; a fixed 3-backtick
    /// outer fence would close early on the first inner ```. Emit a fence
    /// of length max(3, longestInnerRun + 1).
    static func markdownFence(for text: String) -> String {
        var longestRun = 0
        var currentRun = 0
        for character in text {
            if character == "`" {
                currentRun += 1
                if currentRun > longestRun { longestRun = currentRun }
            } else {
                currentRun = 0
            }
        }
        return String(repeating: "`", count: max(3, longestRun + 1))
    }
}
