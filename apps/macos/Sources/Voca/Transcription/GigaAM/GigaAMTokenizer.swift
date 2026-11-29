// Номера, которые выдаёт модель, обратно в текст.
//
// Модель говорит кусочками слов (SentencePiece), и чтобы собрать из них текст,
// нужен только список этих кусочков. Он лежит в файле токенизатора в формате
// protobuf, но нужно оттуда одно повторяющееся поле, поэтому разбор свой:
//
//   ModelProto    { repeated SentencePiece pieces = 1 }
//   SentencePiece { optional string piece = 1 }
//
// Тянуть ради одного поля генерацию кода и рантайм protobuf было бы тем
// случаем, когда готовое решение тяжелее задачи.
//
// Перенесено из проекта «Писарь» (github.com/moznoazachem/giga-pisar, MIT,
// Copyright (c) 2026 moznoazachem).

import Foundation

struct GigaAMTokenizer: Sendable {
    private let pieces: [String]

    /// Номер пустышки: модель выдаёт его, когда сказать на этом кадре нечего.
    var blankId: Int { pieces.count }

    init(path: String) throws {
        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        var collected: [String] = []
        var offset = 0

        while offset < data.count {
            guard let (tag, afterTag) = Self.varint(data, offset) else { break }
            offset = afterTag
            let field = tag >> 3
            let wire = tag & 7

            if field == 1 && wire == 2 {
                guard let (length, afterLength) = Self.varint(data, offset) else { break }
                offset = afterLength
                // Длина сверяется с остатком файла до превращения в Int:
                // на битом файле UInt64 больше Int.max ловит ловушку Swift,
                // то есть роняет процесс вместо объявленной ошибки.
                guard length <= UInt64(data.count - offset) else { break }
                let end = offset + Int(length)
                collected.append(Self.piece(data, from: offset, to: end))
                offset = end
            } else {
                guard let skipped = Self.skip(data, offset, wire) else { break }
                offset = skipped
            }
        }

        guard !collected.isEmpty else {
            throw OnnxRuntimeError.failed("не разобрался токенизатор модели: \(path)")
        }
        pieces = collected
    }

    /// Кусочки склеиваются подряд, знак ▁ означает пробел перед словом.
    func decode(_ ids: [Int]) -> String {
        var text = ""
        for id in ids where id >= 0 && id < pieces.count { text += pieces[id] }
        return
            text
            .replacingOccurrences(of: "\u{2581}", with: " ")
            .trimmingCharacters(in: .whitespaces)
    }

    /// Внутри SentencePiece берётся первое поле, сама строка кусочка.
    private static func piece(_ data: Data, from: Int, to: Int) -> String {
        var offset = from
        while offset < to {
            guard let (tag, afterTag) = varint(data, offset) else { break }
            offset = afterTag
            let field = tag >> 3
            let wire = tag & 7
            if field == 1 && wire == 2 {
                guard let (length, afterLength) = varint(data, offset) else { break }
                offset = afterLength
                guard length <= UInt64(data.count - offset) else { break }
                let end = min(offset + Int(length), to)
                return String(data: data.subdata(in: offset..<end), encoding: .utf8) ?? ""
            }
            guard let skipped = skip(data, offset, wire) else { break }
            offset = skipped
        }
        return ""
    }

    private static func varint(_ data: Data, _ from: Int) -> (UInt64, Int)? {
        var result: UInt64 = 0
        var shift: UInt64 = 0
        var offset = from
        while offset < data.count {
            let byte = data[data.startIndex + offset]
            result |= UInt64(byte & 0x7F) << shift
            offset += 1
            if byte & 0x80 == 0 { return (result, offset) }
            shift += 7
            if shift > 63 { return nil }
        }
        return nil
    }

    private static func skip(_ data: Data, _ from: Int, _ wire: UInt64) -> Int? {
        switch wire {
        case 0: return varint(data, from)?.1
        case 1: return from + 8 <= data.count ? from + 8 : nil
        case 2:
            guard let (length, after) = varint(data, from) else { return nil }
            guard length <= UInt64(data.count - after) else { return nil }
            return after + Int(length)
        case 5: return from + 4 <= data.count ? from + 4 : nil
        default: return nil
        }
    }
}
