import Foundation

public struct TextSnippet: Codable, Equatable, Identifiable {
    public var id: UUID
    public var trigger: String
    public var replacement: String
    public var enabled: Bool

    public init(id: UUID = UUID(), trigger: String, replacement: String, enabled: Bool = true) {
        self.id = id
        self.trigger = trigger
        self.replacement = replacement
        self.enabled = enabled
    }

    public static let defaults: [TextSnippet] = [
        TextSnippet(trigger: ";date", replacement: "{{date}}"),
        TextSnippet(trigger: ";iso", replacement: "{{iso_date}}"),
        TextSnippet(trigger: ";time", replacement: "{{time}}"),
        TextSnippet(trigger: ";shrug", replacement: "¯\\_(ツ)_/¯")
    ]
}

public struct SnippetMatch: Equatable {
    public let snippet: TextSnippet
    public let expandedText: String
    public let deleteCount: Int

    public init(snippet: TextSnippet, expandedText: String, deleteCount: Int) {
        self.snippet = snippet
        self.expandedText = expandedText
        self.deleteCount = deleteCount
    }
}

public final class SnippetMatcher {
    private var buffer: String = ""
    private let maxBufferLength: Int

    public init(maxBufferLength: Int = 64) {
        self.maxBufferLength = max(8, maxBufferLength)
    }

    public func reset() {
        buffer.removeAll(keepingCapacity: true)
    }

    public func backspace() {
        if !buffer.isEmpty {
            buffer.removeLast()
        }
    }

    public func append(
        _ characters: String,
        snippets: [TextSnippet],
        now: Date = Date(),
        locale: Locale = Locale(identifier: "tr_TR")
    ) -> SnippetMatch? {
        guard !characters.isEmpty else { return nil }
        buffer.append(characters)
        if buffer.count > maxBufferLength {
            buffer = String(buffer.suffix(maxBufferLength))
        }

        let candidates = snippets
            .filter { $0.enabled && !$0.trigger.isEmpty }
            .sorted { $0.trigger.count > $1.trigger.count }

        for snippet in candidates {
            if buffer.hasSuffix(snippet.trigger) {
                let expanded = Self.expandPlaceholders(snippet.replacement, now: now, locale: locale)
                let match = SnippetMatch(
                    snippet: snippet,
                    expandedText: expanded,
                    deleteCount: snippet.trigger.count
                )
                reset()
                return match
            }
        }
        return nil
    }

    public static func expandPlaceholders(_ template: String, now: Date = Date(), locale: Locale = Locale(identifier: "tr_TR")) -> String {
        var output = template

        if output.contains("{{date}}") {
            let fmt = DateFormatter()
            fmt.locale = locale
            fmt.dateFormat = "dd.MM.yyyy"
            output = output.replacingOccurrences(of: "{{date}}", with: fmt.string(from: now))
        }

        if output.contains("{{iso_date}}") {
            let fmt = DateFormatter()
            fmt.locale = Locale(identifier: "en_US_POSIX")
            fmt.dateFormat = "yyyy-MM-dd"
            output = output.replacingOccurrences(of: "{{iso_date}}", with: fmt.string(from: now))
        }

        if output.contains("{{time}}") {
            let fmt = DateFormatter()
            fmt.locale = locale
            fmt.dateFormat = "HH:mm"
            output = output.replacingOccurrences(of: "{{time}}", with: fmt.string(from: now))
        }

        return output
    }
}
