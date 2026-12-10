import AppKit

@MainActor final class ReminderAudio: ObservableObject {
    static let fileExtensions = ["wav", "aiff", "aif", "mp3", "m4a", "caf", "aac"]

    @Published private(set) var message: String?
    private var playing: NSSound?

    static func customSound(at url: URL) -> NSSound? {
        guard url.isFileURL,
              (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true,
              let sound = NSSound(contentsOf: url, byReference: true),
              sound.duration > 0 else { return nil }
        return sound
    }

    func play(_ preferences: ReminderPreferences, preview: Bool = false) {
        stop()
        message = nil
        let sound: NSSound?
        var usedFallback = false
        if preferences.tone != .custom {
            sound = builtInSound(preferences.tone)
        } else if let custom = Self.customSound(at: URL(fileURLWithPath: preferences.customSoundPath)) {
            sound = custom
        } else if preview {
            message = "无法读取自定义音频，请重新选择文件。"
            return
        } else {
            sound = builtInSound(.softBell)
            usedFallback = true
        }
        guard let sound, sound.play() else {
            message = "无法播放提示音。"
            return
        }
        playing = sound
        if usedFallback { message = "无法读取自定义音频，已改用轻铃。" }
    }

    func stop() {
        playing?.stop()
        playing = nil
    }

    func clearMessage() { message = nil }

    private func builtInSound(_ tone: ReminderTone) -> NSSound? {
        guard let url = Bundle.main.url(forResource: tone.rawValue, withExtension: "wav", subdirectory: "Sounds") else {
            return nil
        }
        return NSSound(contentsOf: url, byReference: true)
    }
}
