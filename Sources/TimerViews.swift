import SwiftUI

// Use the property wrapper even on Command Line Tools without the SwiftUI macro plug-in.
typealias ViewState<Value> = SwiftUI.State<Value>

enum Brand {
    static let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
        ?? ProcessInfo.processInfo.processName
    static let red = Color(red: 0.69, green: 0.25, blue: 0.18)
    static let icon = NSApp.applicationIconImage ?? NSImage()
}

struct TimerPanel: View {
    @ObservedObject var timer: TimerController
    let showSettings: () -> Void
    let close: () -> Void

    private enum Mode { case duration, clock }
    @ViewState private var mode = Mode.duration
    @ViewState private var hours = "0"
    @ViewState private var minutes = "25"
    @ViewState private var seconds = "0"
    @ViewState private var selectedTime = Date().addingTimeInterval(300)
    @ViewState private var inputMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 9) {
                Image(nsImage: Brand.icon).resizable().frame(width: 34, height: 34)
                Text(Brand.name).font(.system(size: 20, weight: .semibold))
                Spacer()
                Button(action: showSettings) {
                    Image(systemName: "gearshape")
                        .frame(width: 26, height: 26)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("提醒设置")
                .help("提醒设置")
            }
            Divider()
            Group {
                if let session = timer.session {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(session.stage == .counting ? "距离到点" : "计时已结束").foregroundStyle(.secondary)
                        if session.stage == .counting {
                            TimelineView(.periodic(from: TimeLabel.tickStart(until: session.deadline), by: 1)) { tick in
                                Text(TimeLabel.remaining(until: session.deadline, now: tick.date))
                                    .font(.system(size: 34, weight: .medium, design: .rounded)).monospacedDigit()
                            }
                        }
                        Text("到点时间  \(session.deadline.formatted(date: .abbreviated, time: .shortened))")
                            .font(.callout)
                    }
                } else {
                    inputs
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            VStack(spacing: 12) {
                if let session = timer.session {
                    Button(session.stage == .counting ? "取消计时" : "关闭提醒") { timer.dismiss() }
                        .controlSize(.large)
                } else {
                    Button(action: start) {
                        Text(mode == .duration ? "开始倒计时" : "设置提醒")
                            .frame(maxWidth: .infinity)
                    }.buttonStyle(.borderedProminent).controlSize(.large).keyboardShortcut(.defaultAction)
                }
                Picker("计时方式", selection: $mode) {
                    Text("倒计时").tag(Mode.duration)
                    Text("指定时刻").tag(Mode.clock)
                }.pickerStyle(.segmented).labelsHidden().disabled(timer.session != nil)
            }
        }
        .padding(20).frame(width: 380, height: 340)
        .tint(Brand.red)
        .onChange(of: mode) { _ in inputMessage = nil }
        .onChange(of: selectedTime) { _ in inputMessage = nil }
    }

    private var inputs: some View {
        VStack(spacing: 12) {
            if mode == .duration {
                HStack(spacing: 12) {
                    timeField("时", value: $hours)
                    timeField("分", value: $minutes)
                    timeField("秒", value: $seconds)
                }
                if !timer.preferences.shortcutMinutes.isEmpty {
                    HStack(spacing: 6) {
                        ForEach(Array(timer.preferences.shortcutMinutes.enumerated()), id: \.offset) { _, value in
                            Button {
                                hours = String(value / 60)
                                minutes = String(value % 60)
                                seconds = "0"
                                inputMessage = nil
                            } label: {
                                Text("\(value) 分").lineLimit(1).minimumScaleFactor(0.7)
                            }
                            .accessibilityLabel("\(value) 分钟")
                        }
                    }.buttonStyle(.bordered).controlSize(.small)
                }
            } else {
                VStack(spacing: 6) {
                    Text("今天").font(.callout).foregroundStyle(.secondary).accessibilityHidden(true)
                    DatePicker("今天的提醒时刻", selection: $selectedTime, displayedComponents: .hourAndMinute)
                        .labelsHidden().datePickerStyle(.stepperField).controlSize(.large)
                        .fixedSize().scaleEffect(1.6).frame(width: 220, height: 48)
                }
            }
            if let inputMessage {
                Text(inputMessage).font(.callout).foregroundStyle(.red)
            }
        }
    }

    private func timeField(_ unit: String, value: Binding<String>) -> some View {
        HStack(spacing: 4) {
            TextField("0", text: value).multilineTextAlignment(.center)
                .font(.system(size: 19, design: .rounded)).monospacedDigit()
                .accessibilityLabel(unit)
            Text(unit).font(.caption).foregroundStyle(.secondary)
        }.onChange(of: value.wrappedValue) { _ in inputMessage = nil }
    }

    private func start() {
        let now = Date()
        let deadline: Date
        switch mode {
        case .duration:
            guard let duration = TimerInput.duration(hours: hours, minutes: minutes, seconds: seconds) else {
                inputMessage = "请输入正时长。分、秒为 0–59，小时最多 9999。"
                return
            }
            deadline = now.addingTimeInterval(duration)
        case .clock:
            guard let today = TimerInput.today(selectedTime, now: now) else {
                inputMessage = "请选择今天尚未到达的时刻。"
                return
            }
            deadline = today
        }
        inputMessage = nil
        if timer.start(deadline: deadline, now: now) { close() }
    }
}

struct ReminderView: View {
    static let centerReferenceSize = CGSize(width: 344, height: 114)

    static func centerSize(fitting available: CGSize) -> CGSize {
        let base = centerReferenceSize
        let scale = min(2, available.width / base.width, available.height / base.height)
        return CGSize(width: base.width * scale, height: base.height * scale)
    }

    let session: Session
    let close: () -> Void
    private var compact: Bool { session.stage == .corner }

    var body: some View {
        if session.stage == .counting {
            HStack(spacing: 10) {
                Image(systemName: "timer").foregroundStyle(Brand.red)
                TimelineView(.periodic(from: TimeLabel.tickStart(until: session.deadline), by: 1)) { tick in
                    Text(TimeLabel.remaining(until: session.deadline, now: tick.date))
                        .font(.system(size: 21, weight: .semibold, design: .rounded)).monospacedDigit()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
            .accessibilityLabel("距离到点")
        } else {
            GeometryReader { geometry in
                let scale = compact ? 1 : geometry.size.width / Self.centerReferenceSize.width
                Button(action: close) { card(scale: scale).contentShape(Rectangle()) }
                    .buttonStyle(.plain)
                    .help("点击提醒即可关闭")
                    .accessibilityLabel("关闭提醒")
                    .accessibilityValue("\(TimeLabel.clock(session.deadline)) 到点")
            }
        }
    }

    private func card(scale: CGFloat) -> some View {
        HStack(spacing: compact ? 10 : 16 * scale) {
            Image(nsImage: Brand.icon).resizable()
                .frame(width: compact ? 42 : 68 * scale, height: compact ? 42 : 68 * scale)
            VStack(alignment: .leading, spacing: compact ? 4 : 7 * scale) {
                Text(compact ? "\(TimeLabel.clock(session.deadline)) 到点" : "时间到了")
                    .font(.system(size: compact ? 17 : 27 * scale, weight: .semibold, design: .rounded))
                TimelineView(.periodic(from: session.deadline, by: 60)) { tick in
                    Text(detail(at: tick.date))
                        .font(.system(size: compact ? 13 : 15 * scale)).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 2)
            Image(systemName: "xmark.circle.fill").font(.system(size: 20 * scale))
                .foregroundStyle(.secondary).frame(width: 28 * scale, height: 32 * scale)
        }
        .padding(.horizontal, compact ? 12 : 20 * scale)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: compact ? 16 : 22 * scale))
        .overlay(RoundedRectangle(cornerRadius: compact ? 16 : 22 * scale).strokeBorder(.primary.opacity(0.12)))
    }

    private func detail(at date: Date) -> String {
        let elapsed = TimeLabel.elapsed(since: session.deadline, now: date)
        return compact ? elapsed : "\(TimeLabel.clock(session.deadline))  ·  \(elapsed)"
    }
}
