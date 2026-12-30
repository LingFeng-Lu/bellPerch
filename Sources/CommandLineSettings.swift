import SwiftUI

struct CommandLineInstallation {
    enum State { case available, installed, moved, conflict }

    private let link: URL
    private let helper: URL

    init(home: URL = FileManager.default.homeDirectoryForCurrentUser, app: URL = Bundle.main.bundleURL) {
        link = home.appendingPathComponent(".local/bin/bellPerch")
        helper = app.appendingPathComponent("Contents/Helpers/bellPerch")
    }

    var state: State {
        let files = FileManager.default
        guard let target = try? files.destinationOfSymbolicLink(atPath: link.path) else {
            return files.fileExists(atPath: link.path) ? .conflict : .available
        }
        if target == helper.path { return .installed }
        if target.hasSuffix("/BellPerch.app/Contents/Helpers/bellPerch"), !files.fileExists(atPath: target) {
            return .moved
        }
        return .conflict
    }

    func install() throws {
        let files = FileManager.default
        guard files.isExecutableFile(atPath: helper.path) else { throw CocoaError(.fileNoSuchFile) }
        let directory = link.deletingLastPathComponent()
        try files.createDirectory(at: directory, withIntermediateDirectories: true)
        if state == .moved {
            let replacement = directory.appendingPathComponent(UUID().uuidString)
            try files.createSymbolicLink(at: replacement, withDestinationURL: helper)
            defer { try? files.removeItem(at: replacement) }
            guard state == .moved, rename(replacement.path, link.path) == 0 else { throw CocoaError(.fileWriteUnknown) }
        } else {
            try files.createSymbolicLink(at: link, withDestinationURL: helper)
        }
    }

    func uninstall() throws {
        guard state == .installed else { throw CocoaError(.fileWriteFileExists) }
        guard unlink(link.path) == 0 else { throw CommandSocket.systemError() }
    }
}

struct CommandLineSettings: View {
    private let installation = CommandLineInstallation()
    @ViewState private var state = CommandLineInstallation.State.available
    @ViewState private var message: String?

    var body: some View {
        Section("命令行工具") {
            HStack {
                Text("~/.local/bin/bellPerch").font(.system(.body, design: .monospaced)).textSelection(.enabled)
                Spacer()
                switch state {
                case .available: Button("安装") { update(installation.install) }
                case .installed: Button("卸载") { update(installation.uninstall) }
                case .moved: Button("修复链接") { update(installation.install) }
                case .conflict: Text("路径已被占用").foregroundStyle(.secondary)
                }
            }
            if let message {
                Text(message).font(.caption).foregroundStyle(.red)
            } else if state == .installed {
                Text("将 ~/.local/bin 加入 PATH 后，可使用 bellPerch --start 25m 和 bellPerch --stop。")
                    .font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
            }
        }
        .onAppear { state = installation.state }
    }

    private func update(_ action: () throws -> Void) {
        do {
            try action()
            message = nil
        } catch {
            message = error.localizedDescription
        }
        state = installation.state
    }
}
