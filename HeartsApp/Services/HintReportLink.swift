// TESTING ONLY: remove before the App Store release, together with the flag button on HintBubble,
// HintReport (engine), HintReportTests and scripts/fetch-hint-reports.sh.

import Foundation
import HeartsEngine

/// Turns a "Seems wrong?" report into a pre-filled GitHub issue on the project's repo: you add your
/// note on the GitHub page and tap Submit. The exact position rides along as base64 JSON in a
/// ```hint-report block, which the engine tests read back (see HintReportTests).
enum HintReportLink {
    static let newIssue = "https://github.com/simonpfeif/Hearts/issues/new"
    /// Longer links can fail to open on GitHub; past this the position goes to the clipboard instead.
    static let maxLength = 7_500
    static let titlePrefix = "Hint report: "
    static let reviewTitlePrefix = "Review report: "
    static let fence = "hint-report"

    /// The position as one base64 line (JSON inside).
    static func encodedPosition(_ report: HintReport) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return ((try? encoder.encode(report)) ?? Data()).base64EncodedString()
    }

    static func title(for report: HintReport) -> String {
        guard let hint = report.hint else {
            return reviewTitlePrefix + "hand \(report.state.handNumber + 1)"
        }
        let cards = hint.cards.map(\.description).joined(separator: " ")
        let reason = hint.reason.count > 70 ? String(hint.reason.prefix(70)) + "…" : hint.reason
        return titlePrefix + (cards.isEmpty ? "" : cards + " · ") + reason
    }

    /// The issue text. `position` nil means it's on the clipboard, to paste in.
    static func body(for report: HintReport, position: String?) -> String {
        let state = report.state
        let block = position.map { "```\(fence)\n\($0)\n```" }
            ?? "```\(fence)\n(paste the position from your clipboard here)\n```"
        let said: String
        let where_: String
        if let hint = report.hint {
            said = "**The coach said:** \(hint.reason)\n" + hint.details.map { "- \($0)" }.joined(separator: "\n")
            where_ = state.phase == .passing ? "passing" : "trick \(state.completedTricks.count + 1)"
        } else {
            said = "**The coach's review:**\n" + (report.review ?? []).map { "> \($0)" }.joined(separator: "\n")
            where_ = "end of hand"
        }
        return """
        **What seems wrong?**


        \(said)

        App \(report.appVersion) · hand \(state.handNumber + 1) · \(where_)

        <details><summary>Position (for the tests)</summary>

        \(block)

        </details>
        """
    }

    /// Only unreserved characters pass: base64's "+" "/" "=" must not reach GitHub unescaped.
    private static func escape(_ text: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return text.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
    }

    private static func url(title: String, body: String) -> URL {
        URL(string: "\(newIssue)?title=\(escape(title))&labels=\(fence)&body=\(escape(body))")!
    }

    /// The link to open, and the position to put on the clipboard when it doesn't fit in the link.
    static func link(for report: HintReport) -> (url: URL, clipboard: String?) {
        let position = encodedPosition(report)
        let title = title(for: report)
        let full = url(title: title, body: body(for: report, position: position))
        if full.absoluteString.count <= maxLength { return (full, nil) }
        return (url(title: title, body: body(for: report, position: nil)), position)
    }

    /// Reads a report back from an issue body (or a pasted block). For tests.
    static func report(fromIssueBody body: String) -> HintReport? {
        guard let start = body.range(of: "```\(fence)\n"),
              let end = body.range(of: "\n```", range: start.upperBound..<body.endIndex),
              let data = Data(base64Encoded: String(body[start.upperBound..<end.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines))
        else { return nil }
        return try? JSONDecoder().decode(HintReport.self, from: data)
    }
}
