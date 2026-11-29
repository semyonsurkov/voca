import Foundation

/// Где лежит запущенная копия приложения и куда её переносить.
struct AppLocation {
    enum Kind: Equatable {
        /// `/Applications` или `~/Applications`, включая вложенные папки.
        case applications
        /// Каталог сборки Xcode: при разработке перенос только мешает.
        case buildProducts
        /// Смонтированный образ: том только для чтения, приложение копируется.
        case diskImage(volume: URL)
        /// Любая другая папка, в том числе исходник временной копии App Translocation.
        case elsewhere
    }

    let kind: Kind
    /// Бандл, который копируется: у временной копии это она сама, оригинал
    /// в «Загрузках» может быть недоступен.
    let bundle: URL
    /// Исходный бандл, который можно убрать после переноса. `nil`, если его
    /// нельзя трогать (образ) или не удалось узнать (временная копия без
    /// функций `SecTranslocate*`).
    let removableOriginal: URL?

    static func current(bundle: URL = Bundle.main.bundleURL) -> AppLocation {
        let running = bundle.resolvingSymlinksInPath().standardizedFileURL
        let original = Translocation.originalURL(of: running)
        let path = (original ?? running).path

        let kind: Kind
        if path.contains("/Build/Products/") || path.contains("/DerivedData/") {
            kind = .buildProducts
        } else if applicationFolders.contains(where: { path.hasPrefix($0.resolvingSymlinksInPath().path + "/") }) {
            kind = .applications
        } else if let volume = readOnlyVolume(containing: original ?? running) {
            kind = .diskImage(volume: volume)
        } else {
            kind = .elsewhere
        }

        let removable: URL?
        switch kind {
        case .elsewhere:
            // У временной копии без известного оригинала убирать нечего:
            // сама копия исчезнет вместе с сеансом App Translocation.
            let translocated = Translocation.isTranslocated(running) || running.path.contains("/AppTranslocation/")
            removable = translocated ? original : running
        default:
            removable = nil
        }
        return AppLocation(kind: kind, bundle: running, removableOriginal: removable)
    }

    var needsRelocation: Bool {
        switch kind {
        case .applications, .buildProducts: false
        case .diskImage, .elsewhere: true
        }
    }

    static let systemApplications = URL(fileURLWithPath: "/Applications", isDirectory: true)
    static let userApplications = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Applications", isDirectory: true)
    /// Тот же `/Applications` через фирмлинк тома данных: так путь бандла
    /// иногда приходит от Launch Services.
    private static let dataVolumeApplications = URL(
        fileURLWithPath: "/System/Volumes/Data/Applications", isDirectory: true)
    private static let applicationFolders = [systemApplications, userApplications, dataVolumeApplications]

    /// Общая папка, если в неё можно писать без пароля (так у администратора),
    /// иначе личная. Пароль администратора приложение не запрашивает.
    static var destinationFolder: URL {
        FileManager.default.isWritableFile(atPath: systemApplications.path) ? systemApplications : userApplications
    }

    private static func readOnlyVolume(containing url: URL) -> URL? {
        guard url.path.hasPrefix("/Volumes/"),
            let values = try? url.resourceValues(forKeys: [.volumeURLKey, .volumeIsReadOnlyKey]),
            values.volumeIsReadOnly == true
        else { return nil }
        return values.volume
    }
}

/// Доступ к функциям App Translocation из Security.framework.
///
/// В заголовках SDK их нет, поэтому они ищутся через `dlsym`. Если в будущей
/// macOS их не станет, исходный путь считается неизвестным: приложение
/// скопирует себя из временной копии, а оригинал в «Загрузках» останется.
private enum Translocation {
    private typealias IsTranslocated =
        @convention(c) (CFURL, UnsafeMutablePointer<DarwinBoolean>, UnsafeMutablePointer<Unmanaged<CFError>?>?) ->
        DarwinBoolean
    private typealias OriginalPath =
        @convention(c) (CFURL, UnsafeMutablePointer<Unmanaged<CFError>?>?) -> Unmanaged<CFURL>?

    /// Security.framework уже загружен AppKit, поэтому символ ищется во всех
    /// загруженных образах (`RTLD_DEFAULT`), без своего `dlopen`.
    private static func symbol(_ name: String) -> UnsafeMutableRawPointer? {
        dlsym(UnsafeMutableRawPointer(bitPattern: -2), name)
    }

    static func isTranslocated(_ url: URL) -> Bool {
        guard let symbol = symbol("SecTranslocateIsTranslocatedURL") else { return false }
        let function = unsafeBitCast(symbol, to: IsTranslocated.self)
        var translocated: DarwinBoolean = false
        return function(url as CFURL, &translocated, nil).boolValue && translocated.boolValue
    }

    static func originalURL(of url: URL) -> URL? {
        guard isTranslocated(url),
            let symbol = symbol("SecTranslocateCreateOriginalPathForURL")
        else { return nil }
        let function = unsafeBitCast(symbol, to: OriginalPath.self)
        return function(url as CFURL, nil)?.takeRetainedValue() as URL?
    }
}
