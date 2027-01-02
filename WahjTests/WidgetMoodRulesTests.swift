//
//  WidgetMoodRulesTests.swift
//  WahjTests
//
//  2026-12-24: her standing product rule is that gold means an achievement or celebration and
//  must never be used for urgency/at-risk states. Source-scan, not behavioral — WidgetKit's
//  rendering isn't something a unit test can observe from the running app — but a simple regex
//  guard is enough to catch anyone later wiring gold into the nudge mood by mistake.
//
//  2026-12-29 redesign: the background is now one fixed scene regardless of mood (`WidgetSkyBackground`,
//  a free-standing view, not a per-mood computed property), so the strongest version of this rule
//  is now structural — confirm the background never references mood at all, rather than scanning a
//  `case .nudge:` branch that no longer exists. The title/subtitle text block still varies by mood
//  (WahjWidgetEntryView's `title`/`subtitle`), and still must never reach for gold there either —
//  gold stays reserved for the counter and the constellation's own lit stars, real earned progress
//  in every mood, never a word's color.
//
import Foundation
import Testing

struct WidgetMoodRulesTests {
    private func source(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    // Finds a line declaring `declaration` (e.g. "private var title: String {") and returns
    // everything up to its own matching closing brace, by depth — robust to however the
    // surrounding file happens to be indented, unlike guessing at the next declaration's spacing.
    private func body(of declaration: String, in source: String) throws -> String {
        let lines = source.components(separatedBy: "\n")
        guard let startIndex = lines.firstIndex(where: { $0.contains(" \(declaration)") &&
            ($0.contains("var \(declaration)") || $0.contains("func \(declaration)") || $0.contains("struct \(declaration)")) })
        else {
            Issue.record("expected to find a declaration of `\(declaration)` to scan")
            return ""
        }
        var depth = 0
        var collected: [String] = []
        for line in lines[startIndex...] {
            depth += line.filter { $0 == "{" }.count
            depth -= line.filter { $0 == "}" }.count
            collected.append(line)
            if depth <= 0, collected.count > 1 { break }
        }
        return collected.joined(separator: "\n")
    }

    @Test func backgroundNeverVariesByMoodOrReachesForGold() throws {
        let widget = try source("WahjWidget/WahjWidget.swift")
        let background = try body(of: "WidgetSkyBackground", in: widget)
        #expect(!background.isEmpty)
        #expect(!background.contains("mood"),
                "the background is meant to be fixed in every mood now — if it references `mood` again, it's no longer unconditional")
        #expect(!background.lowercased().contains("gold"),
                "the background must never reach for gold — gold is reward/celebration-only, never used to signal urgency")
    }

    @Test func titleAndSubtitleTextNeverUseGold() throws {
        let widget = try source("WahjWidget/WahjWidget.swift")
        let title = try body(of: "title", in: widget)
        let subtitle = try body(of: "subtitle", in: widget)
        #expect(!title.isEmpty && !subtitle.isEmpty)
        // Checking the color *usage*, not the word "gold" in general — `gold` the constant is
        // declared once, elsewhere, for the counter and the constellation glyph; what must never
        // happen is `title`/`subtitle`'s own `foregroundStyle` reaching for it.
        #expect(!title.contains("foregroundStyle(gold"), "the title text must never be colored gold")
        #expect(!subtitle.contains("foregroundStyle(gold"), "the subtitle text must never be colored gold")
    }
}
