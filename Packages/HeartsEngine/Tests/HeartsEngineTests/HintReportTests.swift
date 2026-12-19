import Foundation
import Testing
@testable import HeartsEngine

// TESTING ONLY: remove before the App Store release (see HintReportLink in the app).

/// "Seems wrong?" reports from the app (GitHub issues saved by scripts/fetch-hint-reports.sh, or JSON). Each JSON file in HintReports/ is replayed through the coach,
/// printing what it said then and says now, so the position can be turned into a puzzle test.
@Suite("Hint reports")
struct HintReportTests {
    private static let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "HintReports")

    private func sample() -> HintReport {
        var state = GameState(seed: 5)
        state.debugSetHands(state.hands)
        var rng = SeededRNG(seed: 5)
        let seat = state.turn!
        let hint = Coach.playHint(state: state, seat: seat, names: ["You", "Maya", "Leo", "Kai"], rng: &rng,
                                  search: SearchBot(minSamples: 8, maxSamples: 8, timeBudget: nil))!
        return HintReport(appVersion: "1.0 (1)", created: "2026-12-18T10:00:00Z", note: "Should duck instead",
                          seat: seat, names: ["You", "Maya", "Leo", "Kai"], state: state, hint: hint)
    }

    @Test func aReportSurvivesTheTripThroughJSON() throws {
        let report = sample()
        let data = try JSONEncoder().encode(report)
        let back = try JSONDecoder().decode(HintReport.self, from: data)
        #expect(back == report)
        #expect(back.format == HintReport.currentFormat)
    }

    /// The base64 JSON inside an issue's ```hint-report block (as HintReportLink writes it).
    static func report(fromIssueBody body: String) -> HintReport? {
        guard let start = body.range(of: "```hint-report\n"),
              let end = body.range(of: "\n```", range: start.upperBound..<body.endIndex),
              let data = Data(base64Encoded: body[start.upperBound..<end.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines))
        else { return nil }
        return try? JSONDecoder().decode(HintReport.self, from: data)
    }

    @Test func aReportReadsBackFromAnIssueBody() throws {
        let report = sample()
        let base64 = try JSONEncoder().encode(report).base64EncodedString()
        let body = "**What seems wrong?**\nIt wins for sure\n\n<details>\n\n```hint-report\n\(base64)\n```\n\n</details>"
        #expect(Self.report(fromIssueBody: body) == report)
        #expect(Self.report(fromIssueBody: "no block here") == nil)
    }

    @Test func everyReportInTheFolderReplays() throws {
        let files = (try? FileManager.default.contentsOfDirectory(at: Self.folder, includingPropertiesForKeys: nil)) ?? []
        for file in files where ["json", "md"].contains(file.pathExtension) && file.lastPathComponent != "README.md" {
            let report: HintReport
            if file.pathExtension == "json" {
                report = try JSONDecoder().decode(HintReport.self, from: Data(contentsOf: file))
            } else {
                let body = try String(contentsOf: file, encoding: .utf8)
                guard let parsed = Self.report(fromIssueBody: body) else {
                    print("Skipping \(file.lastPathComponent): no position (was it pasted from the clipboard?)")
                    continue
                }
                report = parsed
            }
            #expect(report.format <= HintReport.currentFormat, "\(file.lastPathComponent) is from a newer app")
            var rng = SeededRNG(seed: 1)
            let now: Hint? = report.state.phase == .passing
                ? Coach.passHint(state: report.state, seat: report.seat, rng: &rng)
                : Coach.playHint(state: report.state, seat: report.seat, names: report.names, rng: &rng,
                                 search: SearchBot(minSamples: 160, maxSamples: 160, timeBudget: nil))
            let hint = try #require(now, "\(file.lastPathComponent): no hint for this position")
            print("""
            Report \(file.lastPathComponent) (app \(report.appVersion)): "\(report.note)"
              then: \(report.hint.cards) \(report.hint.reason) \(report.hint.details)
              now:  \(hint.cards) \(hint.reason) \(hint.details)
            """)
            if report.state.phase == .playing {
                #expect(hint.cards.allSatisfy(report.state.legalPlays(for: report.seat).contains))
            }
        }
    }
}
