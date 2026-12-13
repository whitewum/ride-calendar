import AppKit
import SwiftUI

private let paper = Color(red: 1.00, green: 0.97, blue: 0.94)
private let ink = Color(red: 0.23, green: 0.11, blue: 0.08)
private let muted = Color(red: 0.45, green: 0.25, blue: 0.21)
private let accent = Color(red: 0.78, green: 0.19, blue: 0.06)
private let indoorColor = Color(red: 0.62, green: 0.15, blue: 0.08)
private let roadColor = Color(red: 1.00, green: 0.72, blue: 0.55)

struct Dashboard: View {
    @ObservedObject var store: RideStore
    let showTrainingLog: () -> Void
    var training: TrainingCalendar { TrainingCalendar(today: store.now) }

    var body: some View {
        let all = store.connected ? store.activities : training.demo
        let grouped = Dictionary(grouping: all, by: \.dayKey)
        let week = training.thisWeek(all)
        let rides = week.filter(\.isRide)
        let weeks = training.weeks(limit: store.historyWeeks, oldestDay: all.map(\.dayKey).min())
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "bicycle")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 30, height: 30)
                    .background(accent, in: RoundedRectangle(cornerRadius: 9))
                    .accessibilityHidden(true)
                Text("骑行日历").font(.system(size: 18, weight: .semibold))
                Spacer()
                Text(store.connected ? "STRAVA" : "示例数据")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(muted)
            }
            HStack(spacing: 10) {
                metric(value: "\(rides.count) / \(store.rideGoal)", label: "本周骑行", unit: "次 · \(Set(rides.map(\.dayKey)).count) 天")
                metric(value: "\(week.reduce(0) { $0 + $1.movingTime } / 60)", label: "本周运动", unit: "分钟")
            }
            VStack(spacing: 4) {
                weekdayHeader
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(weeks, id: \.self) { week in
                            weekRow(week, activities: grouped)
                        }
                    }
                }
                .defaultScrollAnchor(.top)
                .scrollIndicators(weeks.count > 4 ? .visible : .hidden)
                .frame(height: 192)
            }
            HStack {
                Text(store.historyLabel)
                Spacer()
                if store.loadingHistory {
                    Text("正在同步历史…")
                } else if weeks.count > 4 {
                    Label("滚动查看更多", systemImage: "chevron.down")
                }
            }
            .font(.system(size: 10))
            .foregroundStyle(muted)
            Divider()
            HStack {
                Label(lastRide(all), systemImage: "clock")
                Spacer(minLength: 5)
                Circle().fill(indoorColor).frame(width: 6, height: 6).accessibilityHidden(true)
                Text("室内")
                Circle().fill(roadColor).frame(width: 6, height: 6).accessibilityHidden(true)
                Text("骑行")
            }
            .font(.system(size: 10))
            .foregroundStyle(muted)
            .lineLimit(1)
            Text(syncStatus)
                .font(.system(size: 10))
                .foregroundStyle(muted)
                .lineLimit(1)
        }
        .padding(17)
        .foregroundStyle(ink)
        .frame(width: 354)
        .background(paper, in: RoundedRectangle(cornerRadius: 19))
        .overlay { RoundedRectangle(cornerRadius: 19).strokeBorder(ink.opacity(0.15)) }
        .fixedSize()
    }

    private var weekdayHeader: some View {
        HStack(spacing: 4) {
            Text("周起始").frame(width: 44, alignment: .leading)
                .font(.system(size: 9)).foregroundStyle(muted)
            ForEach(["一", "二", "三", "四", "五", "六", "日"], id: \.self) { weekday in
                Text(weekday).font(.system(size: 10, weight: .medium))
                    .foregroundStyle(muted).frame(maxWidth: .infinity)
            }
        }
    }

    private func weekRow(_ week: Date, activities: [String: [Activity]]) -> some View {
        let dates = training.days(in: week)
        let seconds = dates.flatMap { activities[training.key($0)] ?? [] }.reduce(0) { $0 + $1.movingTime }
        return HStack(spacing: 4) {
            Button(action: showTrainingLog) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(week.formatted(.dateTime.month(.defaultDigits).day()))
                        .font(.system(size: 10, weight: .semibold))
                    Text("\(seconds / 60) 分")
                        .font(.system(size: 9))
                        .foregroundStyle(muted)
                }
                .lineLimit(1)
                .frame(width: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            ForEach(dates, id: \.self) { date in
                Button(action: showTrainingLog) {
                    day(date, activities: activities[training.key(date)] ?? [])
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(date > training.today)
            }
        }
    }

    private var syncStatus: String {
        if store.connected && store.error != nil { return "同步失败 · 可在设置里查看错误" }
        if let lastSync = store.lastSync {
            return "上次同步 \(lastSync.formatted(.dateTime.month(.defaultDigits).day().hour().minute()))"
        }
        if !store.connected { return "在菜单栏连接 Strava" }
        return store.busy ? "正在同步" : "等待首次同步"
    }

    private func metric(value: String, label: String, unit: String) -> some View {
        Button(action: showTrainingLog) {
            VStack(alignment: .leading, spacing: 3) {
                Text(label).font(.system(size: 10, weight: .medium)).foregroundStyle(muted)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(value).font(.system(size: 24, weight: .semibold, design: .rounded)).monospacedDigit()
                    Text(unit).font(.system(size: 10)).foregroundStyle(muted)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 11)
            .padding(.vertical, 7)
            .background(roadColor.opacity(0.36), in: RoundedRectangle(cornerRadius: 9))
        }
        .buttonStyle(.plain)
    }

    private func day(_ date: Date, activities: [Activity]) -> some View {
        let today = training.calendar.isDate(date, inSameDayAs: training.today)
        let future = date > training.today
        let indoor = activities.contains(where: \.isIndoorRide)
        let ride = activities.contains(where: \.isRide)
        let worked = !activities.isEmpty
        let minutes = activities.reduce(0) { $0 + $1.movingTime } / 60
        let number = training.calendar.component(.day, from: date)
        let first = number == 1
        let month = training.calendar.component(.month, from: date)
        let diameter = CGFloat(21 + min(max(minutes, 0), 120) / 12)
        return VStack(spacing: 2) {
            Text(first ? "\(month)/\(number)" : "\(number)")
                .font(.system(size: 9, weight: today ? .bold : .regular))
                .foregroundStyle(future ? muted.opacity(0.65) : ink)
            ZStack {
                if worked {
                    Circle().fill(indoor ? indoorColor : ride ? roadColor : ink.opacity(0.12))
                        .frame(width: diameter, height: diameter)
                    Text(minutes > 999 ? "999+" : "\(minutes)")
                        .font(.system(size: 8, weight: .semibold, design: .rounded))
                        .foregroundStyle(indoor ? .white : ink)
                } else if !future {
                    Circle().fill(ink.opacity(0.24)).frame(width: 3, height: 3)
                }
            }
            .frame(height: 30)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 45)
        .overlay { if today { RoundedRectangle(cornerRadius: 6).strokeBorder(accent, lineWidth: 1) } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(date.formatted(date: .abbreviated, time: .omitted))
        .accessibilityValue(worked ? "\(indoor ? "室内骑行，" : "")运动 \(minutes) 分钟" : "无运动记录")
    }

    private func lastRide(_ activities: [Activity]) -> String {
        switch training.daysSinceLastRide(activities) {
        case 0: "今天骑过车"
        case 1: "上次骑行在昨天"
        case let days?: "上次骑行已过 \(days) 天"
        case nil: "近期无骑行记录"
        }
    }
}

struct DesktopCalendar: View {
    @ObservedObject var store: RideStore
    let baseSize: CGSize
    let showTrainingLog: () -> Void
    let resize: (CGFloat, Bool) -> Void

    var body: some View {
        GeometryReader { area in
            let scale = area.size.width / baseSize.width
            Dashboard(store: store, showTrainingLog: showTrainingLog)
                .frame(width: baseSize.width, height: baseSize.height, alignment: .topLeading)
                .scaleEffect(scale, anchor: .topLeading)
                .frame(width: area.size.width, height: area.size.height, alignment: .topLeading)
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(muted)
                        .frame(width: 27, height: 25)
                        .overlay { ResizeHandle(baseSize: baseSize, resize: resize) }
                        .padding(5)
                        .help("拖动调整日历大小")
                        .accessibilityLabel("日历大小")
                        .accessibilityValue(Text("\(Int((scale * 100).rounded()))%"))
                        .accessibilityAdjustableAction { direction in
                            switch direction {
                            case .increment: resize(scale + 0.10, true)
                            case .decrement: resize(scale - 0.10, true)
                            @unknown default: break
                            }
                        }
                }
        }
    }
}

private struct ResizeHandle: NSViewRepresentable {
    let baseSize: CGSize
    let resize: (CGFloat, Bool) -> Void

    func makeNSView(context: Context) -> Handle {
        Handle(baseSize: baseSize, resize: resize)
    }

    func updateNSView(_ view: Handle, context: Context) {}

    final class Handle: NSView {
        private let baseSize: CGSize
        private let resize: (CGFloat, Bool) -> Void
        private var origin = CGPoint.zero
        private var initialScale: CGFloat = 1

        init(baseSize: CGSize, resize: @escaping (CGFloat, Bool) -> Void) {
            self.baseSize = baseSize
            self.resize = resize
            super.init(frame: .zero)
            toolTip = "拖动调整日历大小"
        }

        required init?(coder: NSCoder) { nil }

        override var mouseDownCanMoveWindow: Bool { false }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func resetCursorRects() {
            addCursorRect(bounds, cursor: .crosshair)
        }

        override func mouseDown(with event: NSEvent) {
            origin = NSEvent.mouseLocation
            initialScale = (window?.frame.width ?? baseSize.width) / baseSize.width
        }

        override func mouseDragged(with event: NSEvent) { updateScale(save: false) }
        override func mouseUp(with event: NSEvent) { updateScale(save: true) }

        private func updateScale(save: Bool) {
            let pointer = NSEvent.mouseLocation
            let width = baseSize.width
            let height = baseSize.height
            let change = ((pointer.x - origin.x) * width - (pointer.y - origin.y) * height) /
                (width * width + height * height)
            resize(initialScale + change, save)
        }
    }
}

struct TrainingLogPrompt: View {
    let open: () -> Void
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("打开 Strava 训练日志？").font(.headline).foregroundStyle(ink)
            HStack {
                Spacer()
                Button("取消", action: close)
                Button("打开训练日志", action: open)
                    .buttonStyle(.borderedProminent)
                    .tint(accent)
            }
        }
        .padding(15)
        .frame(width: 250)
        .background(paper, in: RoundedRectangle(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(ink.opacity(0.18)) }
        .fixedSize()
    }
}

struct RideSettings: View {
    @ObservedObject var store: RideStore
    @AppStorage("stravaClientID") private var clientID = ""
    @State private var secret = ""
    @FocusState private var editingSecret: Bool
    @State private var hoveringMode = UserDefaults.standard.bool(forKey: "floatingPanel")
    let setFloating: (Bool) -> Void

    var body: some View {
        ScrollView {
            fields
        }
        .frame(width: 450, height: 400)
    }

    private var fields: some View {
        VStack(alignment: .leading, spacing: 13) {
            Stepper("每周骑行目标  \(store.rideGoal) 次", value: $store.rideGoal, in: 1...14)
            Toggle("让日历浮在其他窗口上方", isOn: $hoveringMode)
                .onChange(of: hoveringMode) { _, enabled in setFloating(enabled) }
            Divider()
            if store.connected {
                Label("已连接 Strava", systemImage: "checkmark.circle.fill")
                HStack {
                    Button("立即同步") { Task { await store.sync(forceHistory: true) } }
                    Button("移除本机连接") { store.disconnect() }
                }
                .disabled(store.busy)
            } else {
                Text("连接 Strava").font(.headline)
                Text("授权回调域填写 127.0.0.1。请使用「客户端密钥」这一行的值。")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Link("打开 Strava API 设置", destination: URL(string: "https://www.strava.com/settings/api")!)
                TextField("客户 ID", text: $clientID, prompt: Text("数字 ID"))
                    .disabled(store.busy)
                HStack {
                    SecureField("客户端密钥", text: $secret, prompt: Text("Client Secret"))
                        .focused($editingSecret)
                        .disabled(store.busy)
                        .onSubmit(authorize)
                    Button("粘贴密钥") {
                        if let text = NSPasteboard.general.string(forType: .string) {
                            secret = text.trimmingCharacters(in: .whitespacesAndNewlines)
                        }
                        editingSecret = true
                    }
                    .disabled(store.busy)
                }
                Button("打开浏览器授权", action: authorize)
                    .buttonStyle(.borderedProminent)
                    .disabled(store.busy || clientID.isEmpty || secret.isEmpty)
            }
            if store.busy {
                ProgressView(store.connected ? "正在同步…" : "等待 Strava 授权…")
                    .controlSize(.small)
            }
            if let error = store.error {
                Text(error).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            }
        }
        .padding(22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .onChange(of: store.connected) { _, connected in
            if connected { secret = "" }
        }
    }

    private func authorize() {
        Task { await store.connect(clientID: clientID, clientSecret: secret) }
    }
}
