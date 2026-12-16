import Foundation

enum DraftReview {
    /// A narrow comparison aid, not a factual verifier. Preserve duplicates only
    /// once, and compare the full number token so 12 does not match 120.
    static func numbersToCheck(in draft: String, source: String) -> [String] {
        let sourceNumbers = Set(numbers(in: source))
        var seen = Set<String>()
        return numbers(in: draft).filter { !sourceNumbers.contains($0) && seen.insert($0).inserted }
    }

    private static func numbers(in text: String) -> [String] {
        let pattern = #"(?<![\p{L}\p{N}])\p{N}+(?:[.,]\p{N}+)*(?:%)?(?![\p{L}\p{N}])"#
        guard let expression = try? NSRegularExpression(pattern: pattern) else { return [] }
        return expression.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap {
            Range($0.range, in: text).map { String(text[$0]) }
        }
    }
}
