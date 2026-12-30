import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @ObservedObject var timer: TimerController
    @ObservedObject var notifications: NotificationService
    @ObservedObject var script: ExpiryScript
    let audio: ReminderAudio
    @ViewState private var shortcutEdit: ShortcutEdit?

    private struct ShortcutEdit: Identifiable {
        let id: Int
        let minutes: Int?
    }

    var body: some View {
        Form {
            Section("倒计时快捷选择") {
                ForEach(Array(timer.preferences.shortcutMinutes.enumerated()), id: \.offset) { index, minutes in
                    HStack {
                        Text("\(minutes) 分钟")
                        Spacer()
                        Button("编辑") { shortcutEdit = ShortcutEdit(id: index, minutes: minutes) }
                            .accessibilityLabel("编辑第 \(index + 1) 个快捷项")
                        Button("删除", role: .destructive) {
                            timer.preferences.shortcutMinutes.remove(at: index)
                        }.accessibilityLabel("删除第 \(index + 1) 个快捷项")
                    }
                    .buttonStyle(.borderless)
                }
                HStack {
                    Button("添加快捷项…") {
                        shortcutEdit = ShortcutEdit(id: timer.preferences.shortcutMinutes.count, minutes: nil)
                    }.disabled(timer.preferences.shortcutMinutes.count >= ReminderPreferences.shortcutLimit)
                    Spacer()
                    Text("\(timer.preferences.shortcutMinutes.count) / \(ReminderPreferences.shortcutLimit)")
                        .foregroundStyle(.secondary).monospacedDigit()
                }
            }
            Section("菜单栏") {
                Toggle("常驻图标并显示倒计时", isOn: $timer.preferences.showInMenuBar)
            }
            Section("倒计时浮窗") {
                Picker("显示时机", selection: $timer.preferences.countdownDisplay) {
                    Text("临近到点时显示").tag(CountdownDisplayMode.nearDeadline)
                    Text("从开始持续显示").tag(CountdownDisplayMode.fromStart)
                    Text("关闭").tag(CountdownDisplayMode.off)
                }
                if timer.preferences.countdownDisplay == .nearDeadline {
                    Picker("提前多久显示", selection: $timer.preferences.leadMinutes) {
                        ForEach(ReminderPreferences.leadOptions, id: \.self) { value in
                            Text("\(value) 分钟").tag(value)
                        }
                    }
                }
                Picker("倒计时位置", selection: $timer.preferences.countdownCorner) {
                    ForEach(CountdownCorner.allCases, id: \.self) { corner in
                        Text(corner.title).tag(corner)
                    }
                }.disabled(timer.preferences.countdownDisplay == .off)
            }
            Section("到点提醒") {
                Picker("中央停留时间", selection: $timer.preferences.centerSeconds) {
                    ForEach(ReminderPreferences.centerDurations, id: \.self) { seconds in
                        Text("\(seconds) 秒").tag(seconds)
                    }
                }
                Toggle("在右下角保留提醒", isOn: $timer.preferences.keepInCorner)
                ReminderSoundSettings(preferences: $timer.preferences, audio: audio)
                Toggle("发送系统通知", isOn: $timer.preferences.notifications)
                if timer.preferences.notifications, let message = notifications.message {
                    Text(message).font(.caption).foregroundStyle(.secondary)
                }
            }
            Section("到期脚本") {
                Toggle("到点执行本地脚本", isOn: Binding(get: { timer.preferences.scriptEnabled }, set: { enabled in
                    if enabled && timer.preferences.scriptPath.isEmpty { timer.preferences.scriptEnabled = chooseScript() }
                    else { timer.preferences.scriptEnabled = enabled }
                }))
                HStack {
                    Text(timer.preferences.scriptPath.isEmpty ? "尚未选择脚本" : URL(fileURLWithPath: timer.preferences.scriptPath).lastPathComponent)
                        .lineLimit(1).truncationMode(.middle).help(timer.preferences.scriptPath)
                    Spacer()
                    Button("选择脚本…") { _ = chooseScript() }
                }
                if let status = script.status { Text(status).font(.caption).foregroundStyle(.secondary) }
            }
            CommandLineSettings()
        }
        .formStyle(.grouped)
        .frame(width: 420, height: 470)
        .tint(Brand.red)
        .sheet(item: $shortcutEdit) { edit in
            ShortcutEditor(minutes: edit.minutes) { minutes in
                if edit.minutes != nil {
                    timer.preferences.shortcutMinutes[edit.id] = minutes
                } else if timer.preferences.shortcutMinutes.count < ReminderPreferences.shortcutLimit {
                    timer.preferences.shortcutMinutes.append(minutes)
                }
                shortcutEdit = nil
            }
        }
    }

    private func chooseScript() -> Bool {
        let picker = NSOpenPanel()
        picker.title = "选择到点时执行的脚本"
        picker.prompt = "选择"
        picker.canChooseDirectories = false
        guard picker.runModal() == .OK, let url = picker.url else { return false }
        timer.preferences.scriptPath = url.path
        return true
    }
}

private struct ReminderSoundSettings: View {
    @Binding var preferences: ReminderPreferences
    @ObservedObject var audio: ReminderAudio
    @ViewState private var fileError: String?

    var body: some View {
        Toggle("播放到期提示音", isOn: $preferences.sound)
            .onChange(of: preferences.sound) { enabled in
                if !enabled { audio.stop() }
            }
        if preferences.sound {
            Picker("提示音", selection: $preferences.tone) {
                ForEach(ReminderTone.allCases, id: \.self) { tone in Text(tone.title).tag(tone) }
            }
            .onChange(of: preferences.tone) { _ in
                audio.stop()
                audio.clearMessage()
                fileError = nil
            }
            if preferences.tone == .custom {
                LabeledContent("音频文件") {
                    HStack {
                        Text(preferences.customSoundPath.isEmpty ? "尚未选择" : URL(fileURLWithPath: preferences.customSoundPath).lastPathComponent)
                            .lineLimit(1).truncationMode(.middle).help(preferences.customSoundPath)
                        Button("选择文件…", action: chooseFile)
                    }
                }
            }
            Button("试听") {
                fileError = nil
                audio.play(preferences, preview: true)
            }
            .disabled(preferences.tone == .custom && preferences.customSoundPath.isEmpty)
            if let message = fileError ?? audio.message {
                Text(message).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func chooseFile() {
        let panel = NSOpenPanel()
        panel.title = "选择提示音"
        panel.prompt = "选择"
        panel.canChooseDirectories = false
        panel.allowedContentTypes = ReminderAudio.fileExtensions.compactMap { UTType(filenameExtension: $0) }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard ReminderAudio.customSound(at: url) != nil else {
            fileError = "无法读取此音频，请选择有效的 WAV、AIFF、MP3、M4A、CAF 或 AAC 文件。"
            return
        }
        preferences.customSoundPath = url.path
        audio.clearMessage()
        fileError = nil
    }
}

private struct ShortcutEditor: View {
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: Bool
    @ViewState private var input: String
    let title: String
    let save: (Int) -> Void

    init(minutes: Int?, save: @escaping (Int) -> Void) {
        _input = State(initialValue: minutes.map { String($0) } ?? "")
        title = minutes == nil ? "添加快捷项" : "编辑快捷项"
        self.save = save
    }

    private var duration: Int? {
        guard let minutes = Int(input.trimmingCharacters(in: .whitespacesAndNewlines)),
              ReminderPreferences.shortcutMinutesRange.contains(minutes) else { return nil }
        return minutes
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(title).font(.headline)
            HStack {
                TextField("倒计时时长", text: $input, prompt: Text("1–599999"))
                    .textFieldStyle(.roundedBorder).labelsHidden().focused($focused)
                Text("分钟").foregroundStyle(.secondary)
            }
            HStack {
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("保存") {
                    if let duration { save(duration) }
                }.keyboardShortcut(.defaultAction).disabled(duration == nil)
            }
        }
        .padding(20).frame(width: 290)
        .onAppear { focused = true }
    }
}
