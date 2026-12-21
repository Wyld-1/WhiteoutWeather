/* Prose.swift
 * Whiteout Weather
 *
 * NOAA's own words, cut where a page needs them cut. Nothing is reworded.
 */

import Foundation

nonisolated enum Prose {
    /* The first sentence leads the page, and the rest follows under it.
     * "Snow." says too little alone, so a very short one brings the next along. */
    static func split(_ text: String) -> (lead: String, rest: String) {
        var end = text.startIndex
        while let stop = text.range(of: ". ", range: end..<text.endIndex) {
            end = stop.upperBound
            let lead = text[..<stop.lowerBound] + "."
            if lead.count >= 8 { return (String(lead), text[end...].trimmingCharacters(in: .whitespaces)) }
        }
        return (text, "")
    }

    struct Section: Equatable, Sendable {
        var title: String?
        var text: String
    }

    /* NOAA writes alerts as "* WHAT...Heavy snow" and breaks every line at 66 columns.
     * This gives back "What" and its paragraph, with the lines rejoined. */
    static func sections(ofAlert raw: String) -> [Section] {
        raw.replacingOccurrences(of: "\r", with: "").components(separatedBy: "\n\n").compactMap { block in
            var text = ""
            for line in block.split(separator: "\n").map({ $0.trimmingCharacters(in: .whitespaces) }) where !line.isEmpty {
                // A list inside a paragraph keeps its lines.
                text += text.isEmpty ? line : (line.hasPrefix("- ") ? "\n" : " ") + line
            }
            if text.hasPrefix("* ") { text.removeFirst(2) }
            var title: String?
            if let m = text.prefixMatch(of: /([A-Z][A-Z ,\/&'-]+)\.\.\.\s*/) {
                title = m.1.prefix(1) + m.1.dropFirst().lowercased()
                text = String(text[m.range.upperBound...])
            }
            text = text.trimmingCharacters(in: .whitespaces)
            return text.isEmpty && title == nil ? nil : Section(title: title, text: text)
        }
    }
}
