// Где лежит GigaAM.
//
// Отдельным файлом, потому что путь нужен и приложению, и инструменту замера,
// а весь остальной установщик инструменту не нужен: ему незачем ни манифесты,
// ни ошибки приложения. Раньше замер держал свою копию пути, и смена каталога
// расходилась бы молча, оставляя замер мерить то, чего у людей уже нет.

import Foundation

enum GigaAMLocation {
    static let directoryName = "gigaam-v3"

    /// Каталог моделей, которыми распоряжается приложение.
    static var modelsDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Voca/models", isDirectory: true)
    }

    static var modelDirectory: URL {
        modelsDirectory.appendingPathComponent(directoryName, isDirectory: true)
    }
}
