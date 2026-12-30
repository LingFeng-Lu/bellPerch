import AppKit

@main struct BellPerchCLI {
    static func main() async {
        let arguments = Array(CommandLine.arguments.dropFirst())
        do {
            // Reject invalid input without launching the app. The desktop rechecks at execution time.
            _ = try TimerCommand.parse(arguments)
            let app = try await desktop()
            let connection = try await connect(to: app)
            defer { try? connection.close() }
            try CommandSocket.send(arguments, to: connection)
            let reply = try CommandSocket.receive(CommandReply.self, from: connection)
            if reply.code != 0 { fail(reply.message, code: reply.code) }
            print(reply.message)
        } catch let error as TimerCommand.InputError {
            fail(error.localizedDescription, code: 2)
        } catch {
            fail("无法与 BellPerch 通信，请确认桌面端已更新并重新打开。\(error.localizedDescription)", code: 1)
        }
    }

    private static func desktop() async throws -> NSRunningApplication {
        guard let executable = Bundle.main.executableURL?.resolvingSymlinksInPath() else {
            throw CocoaError(.fileNoSuchFile)
        }
        let url = executable.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        guard url.pathExtension == "app", let identifier = Bundle(url: url)?.bundleIdentifier else {
            throw CocoaError(.fileNoSuchFile)
        }
        if let app = NSRunningApplication.runningApplications(withBundleIdentifier: identifier).first(where: { !$0.isTerminated }) {
            return app
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        configuration.addsToRecentItems = false
        configuration.arguments = [CommandSocket.launchArgument]
        // A concurrent launch can reach an already running app. Avoid a Dock-style reopen.
        configuration.appleEvent = NSAppleEventDescriptor(
            eventClass: AEEventClass(kCoreEventClass), eventID: AEEventID(kAEOpenApplication),
            targetDescriptor: nil, returnID: AEReturnID(kAutoGenerateReturnID),
            transactionID: AETransactionID(kAnyTransactionID)
        )
        return try await NSWorkspace.shared.openApplication(at: url, configuration: configuration)
    }

    private static func connect(to app: NSRunningApplication) async throws -> FileHandle {
        let path = try CommandSocket.path(for: app.processIdentifier)
        let timeout = DispatchTime.now() + .seconds(5)
        // Retry only the connection, never a command that may already have taken effect.
        while !app.isTerminated && DispatchTime.now() < timeout {
            do {
                let connection = try CommandSocket.open(path: path, listening: false)
                try CommandSocket.configure(connection.fileDescriptor)
                return connection
            } catch let error as POSIXError where error.code == .ENOENT || error.code == .ECONNREFUSED {
                try await Task.sleep(nanoseconds: 50_000_000)
            }
        }
        throw POSIXError(.ETIMEDOUT)
    }

    private static func fail(_ message: String, code: Int32) -> Never {
        FileHandle.standardError.write(Data((message + "\n").utf8))
        exit(code)
    }
}
