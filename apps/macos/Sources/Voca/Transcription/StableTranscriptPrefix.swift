/// Выделяет растущий префикс, который совпал в двух соседних обновлениях
/// потоковой модели. Его можно дописывать в чужое поле без отката текста.
struct StableTranscriptPrefix {
    private var previous = ""
    private(set) var delivered = ""

    mutating func update(with partial: String) -> String? {
        defer { previous = partial }
        let candidate = Self.commonPrefix(previous, partial)
        guard candidate.count > delivered.count, candidate.hasPrefix(delivered) else { return nil }
        delivered = candidate
        return delivered
    }

    private static func commonPrefix(_ first: String, _ second: String) -> String {
        String(zip(first, second).prefix { $0 == $1 }.map(\.0))
    }
}
