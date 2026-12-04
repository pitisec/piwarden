import Foundation

public enum FuzzyMatcher {
    /// Candidates are matched on at most this many normalized scalars.
    static let maxCandidateLength = 256

    /// A normalized search pattern. Build it once per query.
    public struct Pattern: Sendable {
        fileprivate let scalars: [UInt32]
        fileprivate let mask: UInt64

        public init(_ text: String) {
            var scalars: [UInt32] = []
            scalars.reserveCapacity(text.utf8.count)
            for character in text { FuzzyMatcher.fold(character, into: &scalars) }
            self.scalars = scalars
            self.mask = FuzzyMatcher.mask(of: scalars)
        }

        public var isEmpty: Bool { scalars.isEmpty }
    }

    /// A normalized text to match against, with its word boundaries. Build it once at index time.
    public struct Candidate: Sendable {
        /// The first `maxCandidateLength` normalized scalars.
        fileprivate let scalars: [UInt32]
        /// 1 where a word starts, aligned with `scalars`.
        fileprivate let wordStarts: [UInt8]
        fileprivate let mask: UInt64
        /// The normalized scalars past the cap. Never matched; only used to tell whether a
        /// pattern longer than the cap equals the whole text.
        fileprivate let tail: [UInt32]
        /// Normalized length of the whole text, including the part that is not matched.
        fileprivate var fullLength: Int { scalars.count + tail.count }

        public init(_ text: String) {
            let limit = FuzzyMatcher.maxCandidateLength
            var scalars: [UInt32] = []
            var wordStarts: [UInt8] = []
            scalars.reserveCapacity(min(text.utf8.count, limit))
            wordStarts.reserveCapacity(min(text.utf8.count, limit))
            var tail: [UInt32] = []
            var previous = CharacterClass.other

            for character in text {
                guard scalars.count < limit else {
                    FuzzyMatcher.fold(character, into: &tail)
                    continue
                }
                // Boundaries come from the original characters; a character that folds into
                // several scalars ("ß" → "ss") marks only the first of them.
                let current = CharacterClass(character)
                let startsWord = current.startsWord(after: previous)
                previous = current
                let start = scalars.count
                FuzzyMatcher.fold(character, into: &scalars)
                for offset in start..<scalars.count {
                    wordStarts.append(startsWord && offset == start ? 1 : 0)
                }
            }
            if scalars.count > limit {
                // The character that crossed the cap folded into several scalars; the excess
                // comes before whatever later characters added to the tail.
                tail.insert(contentsOf: scalars[limit...], at: 0)
                scalars.removeLast(scalars.count - limit)
                wordStarts.removeLast(wordStarts.count - limit)
            }
            self.scalars = scalars
            self.wordStarts = wordStarts
            self.mask = FuzzyMatcher.mask(of: scalars)
            self.tail = tail
        }
    }

    /// nil when `pattern` is empty or not a subsequence of `candidate`; otherwise `0 < score <= 1`,
    /// higher is better. Exactly 1.0 only when both are equal after normalization. A pattern
    /// longer than the matched part of the candidate matches only when it equals the whole text.
    ///
    /// Scoring: every matched character earns 1 point, plus one bonus of 2 when it starts a word
    /// or directly follows the previous matched character (the two do not stack). The best
    /// alignment is found with a DP in O(pattern * candidate) over two rolling rows. The ratio
    /// to the maximum possible points is damped by how much of the candidate the pattern
    /// covers, so shorter candidates win ties, and capped below 1 for non-exact matches.
    public static func score(_ pattern: Pattern, in candidate: Candidate) -> Double? {
        let m = pattern.scalars.count
        let n = candidate.scalars.count
        guard m > 0 else { return nil }
        if m > n {
            let equal = m == candidate.fullLength
                && pattern.scalars[..<n].elementsEqual(candidate.scalars)
                && pattern.scalars[n...].elementsEqual(candidate.tail)
            return equal ? 1.0 : nil
        }
        // Cheap rejection first: the set of scalars used.
        guard pattern.mask & ~candidate.mask == 0 else { return nil }

        return pattern.scalars.withUnsafeBufferPointer { p in
            candidate.scalars.withUnsafeBufferPointer { c in
                // Subsequence pre-check, before any DP rows are set up.
                var matched = 0
                for j in 0..<n where c[j] == p[matched] {
                    matched += 1
                    if matched == m { break }
                }
                guard matched == m else { return nil }
                // Same length and a subsequence: equal, no alignment to look for.
                if m == candidate.fullLength { return 1.0 }

                let raw = candidate.wordStarts.withUnsafeBufferPointer { starts in
                    bestPoints(pattern: p, candidate: c, wordStarts: starts)
                }
                let ratio = Double(raw) / Double(3 * m)
                let coverage = Double(m) / Double(candidate.fullLength)
                return 0.95 * ratio * (0.7 + 0.3 * coverage)
            }
        }
    }

    /// Convenience for one-off matching; prefer the prepared types on hot paths.
    public static func score(_ pattern: String, in candidate: String) -> Double? {
        score(Pattern(pattern), in: Candidate(candidate))
    }

    /// Folds case, diacritics and width, and maps letters that have no decomposition:
    /// ł→l, ø→o, đ→d, æ→ae, œ→oe, ß→ss.
    public static func normalize(_ s: String) -> String {
        var scalars: [UInt32] = []
        scalars.reserveCapacity(s.utf8.count)
        for character in s { fold(character, into: &scalars) }
        var view = String.UnicodeScalarView()
        view.reserveCapacity(scalars.count)
        for value in scalars {
            if let scalar = Unicode.Scalar(value) { view.append(scalar) }
        }
        return String(view)
    }

    // MARK: - Internals

    /// Best total points of an alignment; the caller guarantees `pattern` is a subsequence.
    private static func bestPoints(
        pattern p: UnsafeBufferPointer<UInt32>,
        candidate c: UnsafeBufferPointer<UInt32>,
        wordStarts: UnsafeBufferPointer<UInt8>
    ) -> Int32 {
        let m = p.count
        let n = c.count
        // Two rows on the stack. row[j]: best points with the pattern so far matched and its
        // last character at candidate position j; -1 = impossible.
        return withUnsafeTemporaryAllocation(of: Int32.self, capacity: 2 * n) { rows in
            var previous = UnsafeMutableBufferPointer(rebasing: rows[0..<n])
            var current = UnsafeMutableBufferPointer(rebasing: rows[n..<(2 * n)])
            let first = p[0]
            for j in 0..<n {
                previous[j] = c[j] == first ? 1 + 2 * Int32(wordStarts[j]) : -1
            }
            for i in 1..<m {
                let wanted = p[i]
                var bestEarlier: Int32 = -1  // max of previous[k] for k < j - 1
                for j in 0..<n {
                    if j >= 2, previous[j - 2] > bestEarlier { bestEarlier = previous[j - 2] }
                    var value: Int32 = -1
                    if c[j] == wanted {
                        if bestEarlier >= 0 { value = bestEarlier + 1 + 2 * Int32(wordStarts[j]) }
                        if j >= 1, previous[j - 1] >= 0 { value = max(value, previous[j - 1] + 3) }
                    }
                    current[j] = value
                }
                swap(&previous, &current)
            }
            var best: Int32 = -1
            for j in 0..<n where previous[j] > best { best = previous[j] }
            return best
        }
    }

    /// 64-bit set of the scalars used; a pattern can only match when its set is a subset.
    private static func mask(of scalars: [UInt32]) -> UInt64 {
        var mask: UInt64 = 0
        for value in scalars { mask |= 1 << UInt64(value & 63) }
        return mask
    }

    /// Appends the normalized form of one character (zero or more scalars).
    private static func fold(_ character: Character, into out: inout [UInt32]) {
        let utf8 = character.utf8
        if utf8.count == 1, let byte = utf8.first {
            out.append(UInt32(byte >= 65 && byte <= 90 ? byte + 32 : byte))
            return
        }
        let folded = String(character).folding(
            options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        for scalar in folded.unicodeScalars {
            switch scalar {
            case "ł": out.append(0x6C)
            case "ø": out.append(0x6F)
            case "đ": out.append(0x64)
            case "æ": out.append(0x61); out.append(0x65)
            case "œ": out.append(0x6F); out.append(0x65)
            case "ß": out.append(0x73); out.append(0x73)
            default: out.append(scalar.value)
            }
        }
    }

    private enum CharacterClass {
        case other, lowercase, uppercase, caselessLetter, digit

        init(_ character: Character) {
            let utf8 = character.utf8
            if utf8.count == 1, let byte = utf8.first {
                switch byte {
                case 97...122: self = .lowercase
                case 65...90: self = .uppercase
                case 48...57: self = .digit
                default: self = .other
                }
            } else if character.isLetter {
                self = character.isUppercase ? .uppercase : character.isLowercase ? .lowercase : .caselessLetter
            } else if character.isNumber {
                self = .digit
            } else {
                self = .other
            }
        }

        var isLetter: Bool { self == .lowercase || self == .uppercase || self == .caselessLetter }

        /// A word starts at the beginning of the text, after a non-alphanumeric, at a
        /// lower→upper transition (camelCase) and at a letter↔digit transition.
        func startsWord(after previous: CharacterClass) -> Bool {
            switch previous {
            case .other: true
            case .lowercase: self == .uppercase || self == .digit
            case .uppercase, .caselessLetter: self == .digit
            case .digit: isLetter
            }
        }
    }
}
