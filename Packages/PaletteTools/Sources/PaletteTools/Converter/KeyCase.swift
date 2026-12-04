import Foundation

public enum KeyStyle: Sendable, Equatable {
    case snake, camel, unknown
}

/// Detects and converts the naming style of JSON object keys. Only keys made of letters, digits
/// and `_` take part; leading and trailing underscores are kept as they are; one-word keys never change.
public enum KeyCase {
    /// Over all multi-word keys (recursively): all snake_case → `.snake`, all camelCase → `.camel`,
    /// otherwise or none → `.unknown`.
    public static func style(of value: JSONValue) -> KeyStyle {
        var sawSnake = false
        var sawCamel = false
        visitKeys(value) { key in
            switch classify(key) {
            case .snake: sawSnake = true
            case .camel: sawCamel = true
            case .unknown: break
            }
            return !(sawSnake && sawCamel)
        }
        switch (sawSnake, sawCamel) {
        case (true, false): return .snake
        case (false, true): return .camel
        default: return .unknown
        }
    }

    /// `user_name` → `userName`, `ID_number` → `idNumber`, `__meta` → `__meta`. A later word is
    /// lowercased only when it is all uppercase; otherwise its inner capitals stay:
    /// `user_firstName` → `userFirstName`, `user_HTMLParser` → `userHTMLParser`. The first word
    /// loses its leading capitals, except the last one when a lowercase letter follows it (it
    /// starts the next inner word): `HTMLParser_id` → `htmlParserId`, `XMLHttp_request` →
    /// `xmlHttpRequest`, `Name_x` → `nameX`.
    public static func camel(_ key: String) -> String {
        guard let parts = Parts(key), parts.core.contains("_") else { return key }
        let words = parts.core.split(separator: "_")
        guard words.count > 1 else { return key }
        func isAllUppercase(_ word: Substring) -> Bool { !word.contains(where: \.isLowercase) }
        let first = words[0]
        var out = parts.leading + (isAllUppercase(first) ? first.lowercased() : lowercasingLeadingCapitals(first))
        for word in words.dropFirst() {
            let rest = isAllUppercase(word) ? word.dropFirst().lowercased() : String(word.dropFirst())
            out += word.prefix(1).uppercased() + rest
        }
        return out + parts.trailing
    }

    /// The first word of a key, not all uppercase: `HTMLParser` → `htmlParser`, `Name` → `name`,
    /// `ID2x` → `id2x`, `userName` → `userName`.
    private static func lowercasingLeadingCapitals(_ word: Substring) -> String {
        let run = word.prefix(while: \.isUppercase)
        guard run.count > 1, let next = word.dropFirst(run.count).first, next.isLowercase else {
            return run.lowercased() + word.dropFirst(run.count)
        }
        return run.dropLast().lowercased() + word.dropFirst(run.count - 1)
    }

    /// True when some object key (recursively) has more than one word, so that renaming to
    /// camelCase or snake_case can change it.
    public static func hasMultiWordKeys(_ value: JSONValue) -> Bool {
        var found = false
        visitKeys(value) { key in
            found = camel(key) != key || snake(key) != key
            return !found
        }
        return found
    }

    /// `userName` → `user_name`, `userID` → `user_id`, `HTMLParser` → `html_parser`,
    /// `item2Count` → `item2_count`.
    public static func snake(_ key: String) -> String {
        guard let parts = Parts(key), !parts.core.contains("_") else { return key }
        let words = camelWords(in: parts.core)
        guard words.count > 1 else { return key }
        return parts.leading + words.map { $0.lowercased() }.joined(separator: "_") + parts.trailing
    }

    /// Splits at camelCase boundaries: an uppercase letter after a lowercase letter or a digit, or
    /// the last capital of a run followed by a lowercase letter. `HTMLParser` → `HTML`, `Parser`;
    /// `item2Count` → `item2`, `Count`; `userID` → `user`, `ID`. Linear in the length; an empty
    /// text gives one empty word.
    static func camelWords(in text: Substring) -> [Substring] {
        var words: [Substring] = []
        var start = text.startIndex
        var previous: Character?
        var index = text.startIndex
        while index < text.endIndex {
            let char = text[index]
            let nextIndex = text.index(after: index)
            if let previous, char.isUppercase {
                let nextIsLower = nextIndex < text.endIndex && text[nextIndex].isLowercase
                if previous.isLowercase || previous.isNumber || (previous.isUppercase && nextIsLower) {
                    words.append(text[start..<index])
                    start = index
                }
            }
            previous = char
            index = nextIndex
        }
        words.append(text[start...])
        return words
    }

    /// Renames every object key (recursively); values stay untouched. Keys that do not change keep
    /// their raw (escaped) form. nil when two keys of one object would collide.
    public static func renamingKeys(_ value: JSONValue, using rename: (String) -> String) -> JSONValue? {
        switch value {
        case let .object(members):
            var originals = Set<String>()
            var results = Set<String>()
            var renamed: [(key: String, value: JSONValue)] = []
            renamed.reserveCapacity(members.count)
            for member in members {
                let decoded = JSONDocument.decodeString(raw: member.key)
                let newName = rename(decoded)
                originals.insert(decoded)
                results.insert(newName)
                guard let child = renamingKeys(member.value, using: rename) else { return nil }
                let raw = newName == decoded ? member.key : JSONDocument.encodeString(newName)
                renamed.append((key: raw, value: child))
            }
            // Renaming is a function of the name, so fewer distinct results means two keys merged.
            guard results.count == originals.count else { return nil }
            return .object(renamed)
        case let .array(items):
            var out: [JSONValue] = []
            out.reserveCapacity(items.count)
            for item in items {
                guard let child = renamingKeys(item, using: rename) else { return nil }
                out.append(child)
            }
            return .array(out)
        default:
            return value
        }
    }

    /// `.unknown` here means the key does not count (one word or unsupported characters).
    static func classify(_ key: String) -> KeyStyle {
        guard let parts = Parts(key) else { return .unknown }
        if parts.core.contains("_") {
            let chars = Array(parts.core)
            let lowerToUpper = zip(chars, chars.dropFirst()).contains { $0.isLowercase && $1.isUppercase }
            return lowerToUpper ? .unknown : .snake
        }
        return snake(key) != key ? .camel : .unknown
    }

    /// Calls `body` with each decoded key until it returns false.
    private static func visitKeys(_ value: JSONValue, _ body: (String) -> Bool) {
        var stack = [value]
        while let next = stack.popLast() {
            switch next {
            case let .object(members):
                for member in members {
                    guard body(JSONDocument.decodeString(raw: member.key)) else { return }
                    stack.append(member.value)
                }
            case let .array(items):
                stack.append(contentsOf: items)
            default:
                break
            }
        }
    }

    /// A key split into leading underscores, the core and trailing underscores.
    private struct Parts {
        let leading: String
        let core: Substring
        let trailing: String

        init?(_ key: String) {
            guard key.allSatisfy({ $0 == "_" || $0.isLetter || $0.isNumber }) else { return nil }
            let start = key.firstIndex { $0 != "_" }
            guard let start, let last = key.lastIndex(where: { $0 != "_" }) else { return nil }
            let end = key.index(after: last)
            leading = String(key[..<start])
            core = key[start..<end]
            trailing = String(key[end...])
        }
    }
}
