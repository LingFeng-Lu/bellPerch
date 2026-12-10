import Darwin
import Foundation

/// Spawn from the app's main actor. Observe exit on the same queue so even a long
/// script never blocks the reminder window or requires a detached Swift task.
@MainActor final class ExpiryScript: ObservableObject {
    @Published private(set) var status: String?
    private var children: [pid_t: DispatchSourceProcess] = [:]
    private var latest: pid_t?

    func runIfEnabled(_ preferences: ReminderPreferences) {
        guard preferences.scriptEnabled else { return }
        latest = nil
        do {
            let pid = try launch(preferences.scriptPath)
            latest = pid
            status = "脚本运行中"
            let observer = DispatchSource.makeProcessSource(identifier: pid, eventMask: .exit, queue: .main)
            children[pid] = observer
            observer.setEventHandler { [weak self] in self?.finished(pid) }
            observer.resume()
        } catch {
            status = "脚本启动失败：\(error.localizedDescription)"
        }
    }

    private func launch(_ path: String) throws -> pid_t {
        let file = URL(fileURLWithPath: path)
        guard path.hasPrefix("/"), try file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
            throw CocoaError(.fileReadInvalidFileName)
        }
        let args: [String]
        if FileManager.default.isExecutableFile(atPath: path) {
            args = [path]
        } else if ["sh", "zsh", "command"].contains(file.pathExtension.lowercased()) {
            args = ["/bin/zsh", "--", path]
        } else {
            throw CocoaError(.fileReadNoPermission)
        }

        var actions: posix_spawn_file_actions_t?
        var attributes: posix_spawnattr_t?
        func check(_ code: Int32) throws {
            if code != 0 { throw NSError(domain: NSPOSIXErrorDomain, code: Int(code)) }
        }
        try check(posix_spawn_file_actions_init(&actions))
        defer { posix_spawn_file_actions_destroy(&actions) }
        try check(posix_spawnattr_init(&attributes))
        defer { posix_spawnattr_destroy(&attributes) }
        try check(posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETPGROUP | POSIX_SPAWN_CLOEXEC_DEFAULT)))
        try check(posix_spawnattr_setpgroup(&attributes, 0))
        try check(posix_spawn_file_actions_addchdir_np(&actions, file.deletingLastPathComponent().path))
        for fd in [STDIN_FILENO, STDOUT_FILENO, STDERR_FILENO] {
            try check(posix_spawn_file_actions_addopen(&actions, fd, "/dev/null", fd == STDIN_FILENO ? O_RDONLY : O_WRONLY, 0))
        }
        var argv = args.map { strdup($0) }
        defer { argv.forEach { free($0) } }
        guard argv.allSatisfy({ $0 != nil }) else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(ENOMEM)) }
        argv.append(nil)
        var pid: pid_t = 0
        try check(posix_spawn(&pid, args[0], &actions, &attributes, &argv, environ))
        return pid
    }

    private func finished(_ pid: pid_t) {
        guard let observer = children.removeValue(forKey: pid) else { return }
        observer.cancel()
        var result: Int32 = 0
        var reaped: pid_t
        repeat { reaped = waitpid(pid, &result, WNOHANG) } while reaped < 0 && errno == EINTR
        guard pid == latest else { return }
        if reaped != pid { status = "无法读取脚本的退出状态" }
        else if result == 0 { status = "上次脚本执行成功" }
        else if result & 0x7f != 0 { status = "脚本被信号 \(result & 0x7f) 终止" }
        else { status = "脚本退出码：\((result >> 8) & 0xff)" }
    }

    func stopOnQuit() {
        for (pid, observer) in children {
            observer.cancel()
            kill(-pid, SIGTERM)
        }
        children.removeAll()
    }
}
