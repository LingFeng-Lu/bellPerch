import Darwin
import Foundation

/// One bounded JSON request and reply per connection. Each writer closes its half to mark EOF.
enum CommandSocket {
    static let launchArgument = "--from-cli"

    static func path(for pid: pid_t) throws -> String {
        // This per-user directory is shared by GUI and shell processes even with different TMPDIRs.
        var directory = [CChar](repeating: 0, count: Int(PATH_MAX))
        let length = confstr(_CS_DARWIN_USER_TEMP_DIR, &directory, directory.count)
        guard length > 1, length <= directory.count else { throw POSIXError(.ENOENT) }
        return String(cString: directory) + "bellPerch-\(pid).sock"
    }

    static func open(path: String, listening: Bool) throws -> FileHandle {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        let name = Array(path.utf8) + [0]
        guard name.count <= MemoryLayout.size(ofValue: address.sun_path) else { throw POSIXError(.ENAMETOOLONG) }
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: name) }

        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw systemError() }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        let length = socklen_t(address.sun_len)
        let result = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                listening ? bind(fd, $0, length) : connect(fd, $0, length)
            }
        }
        guard result == 0 else { throw systemError() }
        return handle
    }

    static func configure(_ fd: Int32) throws {
        var user: uid_t = 0
        var group: gid_t = 0
        guard getpeereid(fd, &user, &group) == 0, user == geteuid() else { throw POSIXError(.EACCES) }
        var enabled: Int32 = 1
        var timeout = timeval(tv_sec: 3, tv_usec: 0)
        let length = socklen_t(MemoryLayout<timeval>.size)
        guard fcntl(fd, F_SETFL, 0) == 0,
              setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &enabled, socklen_t(MemoryLayout<Int32>.size)) == 0,
              setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, length) == 0,
              setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &timeout, length) == 0 else { throw systemError() }
    }

    static func send(_ value: some Encodable, to handle: FileHandle) throws {
        try handle.write(contentsOf: JSONEncoder().encode(value))
        guard shutdown(handle.fileDescriptor, SHUT_WR) == 0 else { throw systemError() }
    }

    static func receive<T: Decodable>(_ type: T.Type, from handle: FileHandle) throws -> T {
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 1024)
        let timeout = DispatchTime.now() + .seconds(3)
        while DispatchTime.now() < timeout {
            let count = read(handle.fileDescriptor, &buffer, buffer.count)
            if count == 0 { return try JSONDecoder().decode(type, from: data) }
            if count < 0 && errno == EINTR { continue }
            guard count > 0 else { throw systemError() }
            guard data.count + count <= buffer.count else { throw POSIXError(.EMSGSIZE) }
            data.append(contentsOf: buffer.prefix(count))
        }
        throw POSIXError(.ETIMEDOUT)
    }

    static func systemError() -> POSIXError {
        POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }
}
