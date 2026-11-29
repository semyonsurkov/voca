// Тонкая обёртка над C-интерфейсом onnxruntime: загрузить модель и прогнать
// через неё тензоры. Больше от неё ничего не требуется.
//
// Перенесено из проекта «Писарь» (github.com/moznoazachem/giga-pisar, MIT,
// Copyright (c) 2026 moznoazachem) и адаптировано под строгую конкурентность
// Swift 6. Состав зависимости описан в docs/dependencies.md.

import Foundation
import os

enum OnnxRuntimeError: LocalizedError {
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .failed(let message): return message
        }
    }
}

/// Таблица функций и окружение onnxruntime, общие на весь процесс.
///
/// Окружение у onnxruntime одно на процесс по требованию самой библиотеки,
/// поэтому оно живёт до конца работы приложения и не освобождается: освободить
/// его раньше живых сессий значит уронить процесс.
enum OnnxRuntime {
    /// Таблица функций неизменна после инициализации, а сама библиотека
    /// потокобезопасна, поэтому глобальный доступ к ней безопасен. Компилятор
    /// этого не выводит, отсюда `nonisolated(unsafe)`.
    private nonisolated(unsafe) static var cached: Handle?
    private static let lock = NSLock()

    struct Handle {
        let api: UnsafePointer<OrtApi>
        let environment: OpaquePointer
    }

    /// Готовит таблицу функций и окружение при первом обращении.
    /// Отказ возвращается ошибкой: сорванная загрузка модели не должна ронять
    /// приложение, диктовка обязана пережить её и сказать об этом человеку.
    static func handle() throws -> Handle {
        lock.lock()
        defer { lock.unlock() }
        if let cached { return cached }

        guard let base = OrtGetApiBase(),
            let api = base.pointee.GetApi(UInt32(ORT_API_VERSION))
        else {
            throw OnnxRuntimeError.failed(
                "onnxruntime не отдал таблицу функций версии \(ORT_API_VERSION): библиотека в сборке старше, чем ждёт код"
            )
        }

        var environment: OpaquePointer?
        try check(api, api.pointee.CreateEnv(ORT_LOGGING_LEVEL_ERROR, "voca", &environment))
        guard let environment else {
            throw OnnxRuntimeError.failed("onnxruntime не создал окружение")
        }

        let handle = Handle(api: api, environment: environment)
        cached = handle
        return handle
    }

    /// Разбирает статус onnxruntime: `nil` означает успех, иначе внутри лежит
    /// текст ошибки, а сам статус надо вернуть библиотеке.
    static func check(_ api: UnsafePointer<OrtApi>, _ status: OpaquePointer?) throws {
        guard let status else { return }
        let message = api.pointee.GetErrorMessage(status).map { String(cString: $0) } ?? "неизвестная ошибка"
        api.pointee.ReleaseStatus(status)
        throw OnnxRuntimeError.failed(message)
    }
}

/// Тензор: числа плюс их форма.
struct OnnxTensor {
    private(set) var floats: [Float] = []
    private(set) var ints: [Int64] = []
    let shape: [Int64]

    init(floats: [Float], shape: [Int64]) {
        self.floats = floats
        self.shape = shape
    }

    init(ints: [Int64], shape: [Int64]) {
        self.ints = ints
        self.shape = shape
    }
}

/// Загруженная модель. Держит сессию открытой, имена входов и выходов узнаёт
/// сама у onnxruntime.
final class OnnxSession {
    private let api: UnsafePointer<OrtApi>
    private let session: OpaquePointer
    private let memoryInfo: OpaquePointer
    private let inputNames: [UnsafePointer<CChar>?]
    private let outputNames: [UnsafePointer<CChar>?]

    init(path: String, options: OpaquePointer, handle: OnnxRuntime.Handle) throws {
        let api = handle.api

        // Всё нативное собирается в локальных переменных и присваивается полям
        // только когда отработали все шаги, способные бросить. У падающего
        // инициализатора Swift не зовёт deinit, поэтому иначе уже созданная
        // сессия, описание памяти и скопированные имена утекали бы на каждой
        // неудачной попытке загрузить модель.
        var createdSession: OpaquePointer?
        var createdMemoryInfo: OpaquePointer?
        var copiedInputNames: [UnsafePointer<CChar>?] = []
        var copiedOutputNames: [UnsafePointer<CChar>?] = []

        func releaseCaptured() {
            for name in copiedInputNames { name.map { free(UnsafeMutableRawPointer(mutating: $0)) } }
            for name in copiedOutputNames { name.map { free(UnsafeMutableRawPointer(mutating: $0)) } }
            if let createdMemoryInfo { api.pointee.ReleaseMemoryInfo(createdMemoryInfo) }
            if let createdSession { api.pointee.ReleaseSession(createdSession) }
        }

        do {
            try OnnxRuntime.check(api, api.pointee.CreateSession(handle.environment, path, options, &createdSession))
            guard let session = createdSession else {
                throw OnnxRuntimeError.failed("onnxruntime не создал сессию для \(path)")
            }

            try OnnxRuntime.check(
                api, api.pointee.CreateCpuMemoryInfo(OrtArenaAllocator, OrtMemTypeDefault, &createdMemoryInfo))
            guard createdMemoryInfo != nil else {
                throw OnnxRuntimeError.failed("onnxruntime не отдал описание памяти")
            }

            var allocator: UnsafeMutablePointer<OrtAllocator>?
            try OnnxRuntime.check(api, api.pointee.GetAllocatorWithDefaultOptions(&allocator))

            var inputCount = 0
            var outputCount = 0
            try OnnxRuntime.check(api, api.pointee.SessionGetInputCount(session, &inputCount))
            try OnnxRuntime.check(api, api.pointee.SessionGetOutputCount(session, &outputCount))

            // Имена нужны C-строками на каждом прогоне, поэтому берутся один раз
            // при открытии сессии. Память под них выдаёт onnxruntime и ждёт её
            // обратно, отсюда копия через strdup и AllocatorFree сразу следом.
            func copyNames(
                _ count: Int,
                into names: inout [UnsafePointer<CChar>?],
                _ read: (Int, UnsafeMutablePointer<OrtAllocator>?, inout UnsafeMutablePointer<CChar>?) -> OpaquePointer?
            ) throws {
                for index in 0..<count {
                    var raw: UnsafeMutablePointer<CChar>?
                    try OnnxRuntime.check(api, read(index, allocator, &raw))
                    guard let raw else {
                        throw OnnxRuntimeError.failed("onnxruntime не отдал имя входа или выхода модели")
                    }
                    // Имя копируется до AllocatorFree и сразу попадает в
                    // накопитель, чтобы откат на следующей итерации увидел его
                    // и освободил.
                    names.append(UnsafePointer(strdup(raw)))
                    _ = api.pointee.AllocatorFree(allocator, raw)
                }
            }

            try copyNames(inputCount, into: &copiedInputNames) { index, allocator, raw in
                api.pointee.SessionGetInputName(session, index, allocator, &raw)
            }
            try copyNames(outputCount, into: &copiedOutputNames) { index, allocator, raw in
                api.pointee.SessionGetOutputName(session, index, allocator, &raw)
            }
        } catch {
            releaseCaptured()
            throw error
        }

        guard let session = createdSession, let memoryInfo = createdMemoryInfo else {
            releaseCaptured()
            throw OnnxRuntimeError.failed("onnxruntime не отдал сессию для \(path)")
        }

        self.api = api
        self.session = session
        self.memoryInfo = memoryInfo
        self.inputNames = copiedInputNames
        self.outputNames = copiedOutputNames
    }

    deinit {
        for name in inputNames { name.map { free(UnsafeMutableRawPointer(mutating: $0)) } }
        for name in outputNames { name.map { free(UnsafeMutableRawPointer(mutating: $0)) } }
        api.pointee.ReleaseMemoryInfo(memoryInfo)
        api.pointee.ReleaseSession(session)
    }

    /// Прогоняет входы в том порядке, в каком их объявляет сама модель.
    func run(_ inputs: [OnnxTensor]) throws -> [OnnxTensor] {
        guard inputs.count == inputNames.count else {
            throw OnnxRuntimeError.failed("модель ждёт \(inputNames.count) входов, передано \(inputs.count)")
        }

        var values: [OpaquePointer?] = []
        defer { for value in values { api.pointee.ReleaseValue(value) } }

        // onnxruntime не копирует переданные буферы, поэтому они должны дожить
        // до конца прогона. Массивы Swift такой гарантии не дают, отсюда ручное
        // выделение с освобождением после Run.
        var floatBuffers: [UnsafeMutablePointer<Float>] = []
        var intBuffers: [UnsafeMutablePointer<Int64>] = []
        defer {
            for buffer in floatBuffers { buffer.deallocate() }
            for buffer in intBuffers { buffer.deallocate() }
        }

        for tensor in inputs {
            var value: OpaquePointer?
            var shape = tensor.shape
            if tensor.floats.isEmpty && !tensor.ints.isEmpty {
                let buffer = UnsafeMutablePointer<Int64>.allocate(capacity: max(1, tensor.ints.count))
                buffer.update(from: tensor.ints, count: tensor.ints.count)
                intBuffers.append(buffer)
                try OnnxRuntime.check(
                    api,
                    api.pointee.CreateTensorWithDataAsOrtValue(
                        memoryInfo, buffer, tensor.ints.count * MemoryLayout<Int64>.size,
                        &shape, shape.count,
                        ONNX_TENSOR_ELEMENT_DATA_TYPE_INT64, &value))
            } else {
                let buffer = UnsafeMutablePointer<Float>.allocate(capacity: max(1, tensor.floats.count))
                buffer.update(from: tensor.floats, count: tensor.floats.count)
                floatBuffers.append(buffer)
                try OnnxRuntime.check(
                    api,
                    api.pointee.CreateTensorWithDataAsOrtValue(
                        memoryInfo, buffer, tensor.floats.count * MemoryLayout<Float>.size,
                        &shape, shape.count,
                        ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT, &value))
            }
            values.append(value)
        }

        var outputs = [OpaquePointer?](repeating: nil, count: outputNames.count)
        var inputNames = inputNames
        var outputNames = outputNames
        try OnnxRuntime.check(
            api,
            api.pointee.Run(
                session, nil,
                &inputNames, &values, values.count,
                &outputNames, outputNames.count, &outputs))
        defer { for output in outputs { api.pointee.ReleaseValue(output) } }

        return try outputs.map { try read($0) }
    }

    private func read(_ value: OpaquePointer?) throws -> OnnxTensor {
        var info: OpaquePointer?
        try OnnxRuntime.check(api, api.pointee.GetTensorTypeAndShape(value, &info))
        defer { api.pointee.ReleaseTensorTypeAndShapeInfo(info) }

        var dimensions = 0
        try OnnxRuntime.check(api, api.pointee.GetDimensionsCount(info, &dimensions))
        var shape = [Int64](repeating: 0, count: dimensions)
        try OnnxRuntime.check(api, api.pointee.GetDimensions(info, &shape, dimensions))

        var type = ONNX_TENSOR_ELEMENT_DATA_TYPE_UNDEFINED
        try OnnxRuntime.check(api, api.pointee.GetTensorElementType(info, &type))

        var count = 0
        try OnnxRuntime.check(api, api.pointee.GetTensorShapeElementCount(info, &count))

        var raw: UnsafeMutableRawPointer?
        try OnnxRuntime.check(api, api.pointee.GetTensorMutableData(value, &raw))
        guard let raw else {
            throw OnnxRuntimeError.failed("onnxruntime вернул выход модели без данных")
        }

        switch type {
        case ONNX_TENSOR_ELEMENT_DATA_TYPE_INT64:
            let typed = raw.assumingMemoryBound(to: Int64.self)
            return OnnxTensor(ints: Array(UnsafeBufferPointer(start: typed, count: count)), shape: shape)
        case ONNX_TENSOR_ELEMENT_DATA_TYPE_INT32:
            let typed = raw.assumingMemoryBound(to: Int32.self)
            return OnnxTensor(ints: UnsafeBufferPointer(start: typed, count: count).map(Int64.init), shape: shape)
        default:
            let typed = raw.assumingMemoryBound(to: Float.self)
            return OnnxTensor(floats: Array(UnsafeBufferPointer(start: typed, count: count)), shape: shape)
        }
    }
}
