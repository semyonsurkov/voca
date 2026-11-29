// Кто получит системный запрос доступа к микрофону, когда движок запущен из
// чужого процесса.
//
// macOS выдаёт разрешения приложению, а не дочернему процессу: движок,
// запущенный из терминала или редактора, запрашивает доступ от их имени, и в
// диалоге человек видит их название. Своё имя движка в сообщении об отказе
// сбивало бы с толку: в списке настроек его нет.

import AppKit
import Darwin

enum ResponsibleApplication {
    /// Ближайший процесс выше по дереву, который является обычным приложением.
    /// Оболочка между движком и терминалом приложением не является, поэтому
    /// поднимаемся до первого с `activationPolicy == .regular`. Если приложения
    /// в цепочке нет (движок запущен из фонового CLI), называется верхний
    /// процесс перед launchd: именно ему система и выдаёт доступ.
    static var localizedName: String {
        var pid = getppid()
        var fallback: String?
        for _ in 0..<16 {
            if let app = NSRunningApplication(processIdentifier: pid),
               app.activationPolicy == .regular,
               app.bundleURL != nil,
               let name = app.localizedName {
                return name
            }
            if let path = executablePath(of: pid) {
                fallback = URL(fileURLWithPath: path).lastPathComponent
            }
            guard let parent = parentPID(of: pid), parent > 1 else { break }
            pid = parent
        }
        return fallback ?? "вызывающее приложение"
    }

    private static func executablePath(of pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: 4096)
        guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return nil }
        return String(cString: buffer)
    }

    private static func parentPID(of pid: pid_t) -> pid_t? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var management: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        let result = management.withUnsafeMutableBufferPointer { buffer in
            sysctl(buffer.baseAddress, u_int(buffer.count), &info, &size, nil, 0)
        }
        guard result == 0, size == MemoryLayout<kinfo_proc>.stride else { return nil }
        return info.kp_eproc.e_ppid
    }
}
