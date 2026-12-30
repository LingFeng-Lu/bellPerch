import Foundation

final class CommandServer {
    private let listener: DispatchSourceRead

    init(handler: @escaping @MainActor ([String]) -> CommandReply) throws {
        let path = try CommandSocket.path(for: getpid())
        // The PID belongs to this process. Remove a stale socket from a previous PID reuse.
        var info = stat()
        if lstat(path, &info) == 0 {
            guard info.st_uid == geteuid(), info.st_mode & S_IFMT == S_IFSOCK else { throw POSIXError(.EEXIST) }
            try FileManager.default.removeItem(atPath: path)
        }
        let socket = try CommandSocket.open(path: path, listening: true)
        let fd = socket.fileDescriptor
        guard chmod(path, 0o600) == 0, fcntl(fd, F_SETFL, O_NONBLOCK) == 0, listen(fd, 16) == 0 else {
            let error = CommandSocket.systemError()
            unlink(path)
            throw error
        }

        let queue = DispatchQueue(label: "BellPerch.commands", autoreleaseFrequency: .workItem)
        listener = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        listener.setEventHandler {
            let client = accept(fd, nil, nil)
            guard client >= 0 else { return }
            let connection = FileHandle(fileDescriptor: client, closeOnDealloc: true)
            defer { try? connection.close() }
            do {
                try CommandSocket.configure(client)
                let arguments = try CommandSocket.receive([String].self, from: connection)
                let reply = DispatchQueue.main.sync { handler(arguments) }
                try CommandSocket.send(reply, to: connection)
            } catch {
                // A malformed or disconnected client only affects its own request.
                return
            }
        }
        listener.setCancelHandler { try? socket.close() }
        listener.resume()
    }

    func stop() {
        listener.cancel()
        if let path = try? CommandSocket.path(for: getpid()) { unlink(path) }
    }
}
