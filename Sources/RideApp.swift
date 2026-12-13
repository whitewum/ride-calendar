import AppKit
import SwiftUI

@MainActor
final class RideApp: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let store = RideStore()
    private var desktop: NSPanel!
    private var settings: NSWindow?
    private var logPrompt: NSPanel?
    private var calendarSize = CGSize.zero
    private var desktopScale = UserDefaults.standard.object(forKey: "desktopScale") as? CGFloat ?? 1
    private var statusItem: NSStatusItem!
    private var timer: Timer?
    private var floating = UserDefaults.standard.bool(forKey: "floatingPanel")

    func applicationDidFinishLaunching(_ notification: Notification) {
        installEditMenu()
        desktop = makeDesktop()
        showDesktop()
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "bicycle", accessibilityDescription: "骑行日历")
        item.button?.toolTip = "骑行日历"
        item.menu = NSMenu()
        item.menu?.delegate = self
        if let menu = item.menu { menuWillOpen(menu) }
        statusItem = item

        store.restore()
        if ProcessInfo.processInfo.arguments.contains("--settings") {
            openSettings()
        }
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.store.tick() }
        }
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(didWake),
                                                          name: NSWorkspace.didWakeNotification, object: nil)
    }

    private func installEditMenu() {
        let root = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "退出骑行日历", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        root.addItem(appItem)

        let editItem = NSMenuItem()
        let edit = NSMenu(title: "编辑")
        edit.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "复制", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        root.addItem(editItem)
        NSApp.mainMenu = root
    }

    private func makeDesktop() -> NSPanel {
        let showLog: () -> Void = { [weak self] in self?.showLogPrompt() }
        calendarSize = NSHostingView(rootView: Dashboard(store: store, showTrainingLog: showLog)).fittingSize
        let view = InteractiveHostingView(rootView: DesktopCalendar(store: store, baseSize: calendarSize,
                                                                  showTrainingLog: showLog) { [weak self] scale, save in
            self?.resizeDesktop(to: scale, save: save)
        })
        view.sizingOptions = []
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: calendarSize),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.title = "骑行日历"
        panel.contentView = view
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        return panel
    }

    private func showDesktop() {
        desktop.level = floating ? .floating : NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        if !desktop.isVisible, let visible = NSScreen.main?.visibleFrame {
            desktop.setFrameTopLeftPoint(NSPoint(x: visible.minX + 24, y: visible.maxY - 24))
            resizeDesktop(to: desktopScale, save: false)
        }
        desktop.orderFrontRegardless()
    }

    private func resizeDesktop(to requested: CGFloat, save: Bool) {
        guard let visible = (desktop.screen ?? NSScreen.main)?.visibleFrame else { return }
        let margin: CGFloat = 8
        let screenLimit = min((visible.width - margin * 2) / calendarSize.width,
                              (visible.height - margin * 2) / calendarSize.height)
        let maximum = max(0.3, min(1.8, screenLimit))
        let scale = min(maximum, max(min(0.8, maximum), requested))
        let width = calendarSize.width * scale
        let height = calendarSize.height * scale
        let top = min(max(desktop.frame.maxY, visible.minY + height + margin), visible.maxY - margin)
        let left = min(max(desktop.frame.minX, visible.minX + margin), visible.maxX - width - margin)
        desktop.setFrame(NSRect(x: left, y: top - height, width: width, height: height), display: true)
        logPrompt?.orderOut(nil)
        if save {
            desktopScale = scale
            UserDefaults.standard.set(Double(scale), forKey: "desktopScale")
        }
    }

    @objc private func didWake() { store.tick() }

    func menuWillOpen(_ menu: NSMenu) {
        menu.removeAllItems()
        add(desktop.isVisible ? "隐藏日历" : "显示日历", #selector(toggleDesktop), to: menu)
        add(store.connected ? "设置…" : "连接 Strava 与设置…", #selector(openSettings), to: menu)
        let sizeMenu = NSMenu(title: "日历大小")
        let currentScale = desktop.frame.width / calendarSize.width
        for percent in [85, 100, 125, 150, 175] {
            let item = add("\(percent)%", #selector(selectCalendarSize(_:)), to: sizeMenu)
            item.tag = percent
            item.state = abs(currentScale - Double(percent) / 100) < 0.005 ? .on : .off
        }
        let sizeItem = NSMenuItem(title: "日历大小", action: nil, keyEquivalent: "")
        sizeItem.submenu = sizeMenu
        menu.addItem(sizeItem)

        let historyMenu = NSMenu(title: "训练历史")
        for (weeks, label) in RideStore.historyOptions {
            let item = add(label, #selector(selectHistory(_:)), to: historyMenu)
            item.tag = weeks
            item.state = store.historyWeeks == weeks ? .on : .off
        }
        let historyItem = NSMenuItem(title: "训练历史", action: nil, keyEquivalent: "")
        historyItem.submenu = historyMenu
        menu.addItem(historyItem)

        if store.connected {
            let sync = add(store.busy ? "同步中…" : "立即同步", #selector(syncNow), to: menu)
            sync.isEnabled = !store.busy
        }
        add("打开 Strava 训练日志 ↗", #selector(openTrainingLog), to: menu)
        menu.addItem(.separator())
        add("退出骑行日历", #selector(NSApplication.terminate(_:)), to: menu, target: NSApp)
    }

    @discardableResult
    private func add(_ title: String, _ action: Selector, to menu: NSMenu, target: AnyObject? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = target ?? self
        menu.addItem(item)
        return item
    }

    @objc private func toggleDesktop() {
        if desktop.isVisible {
            logPrompt?.orderOut(nil)
            desktop.orderOut(nil)
        } else {
            showDesktop()
        }
    }

    @objc private func selectCalendarSize(_ sender: NSMenuItem) {
        showDesktop()
        resizeDesktop(to: CGFloat(sender.tag) / 100, save: true)
    }

    @objc private func selectHistory(_ sender: NSMenuItem) {
        store.setHistoryWeeks(sender.tag)
        showDesktop()
    }

    private func showLogPrompt() {
        if logPrompt == nil {
            let view = InteractiveHostingView(rootView: TrainingLogPrompt(open: { [weak self] in
                self?.openTrainingLog()
            }, close: { [weak self] in
                self?.logPrompt?.orderOut(nil)
            }))
            let panel = NSPanel(contentRect: NSRect(origin: .zero, size: view.fittingSize),
                                styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            panel.title = "打开 Strava 训练日志？"
            panel.contentView = view
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = true
            panel.hidesOnDeactivate = false
            panel.level = .floating
            panel.collectionBehavior = [.moveToActiveSpace, .transient, .ignoresCycle]
            logPrompt = panel
        }
        guard let logPrompt, let visible = (desktop.screen ?? NSScreen.main)?.visibleFrame else { return }
        let width = logPrompt.frame.width
        let height = logPrompt.frame.height
        let right = desktop.frame.maxX + 10
        let left = desktop.frame.minX - width - 10
        let x = right + width <= visible.maxX ? right : max(visible.minX + 8, left)
        let y = min(max(desktop.frame.maxY - 16, visible.minY + height), visible.maxY)
        logPrompt.setFrameTopLeftPoint(NSPoint(x: x, y: y))
        logPrompt.orderFrontRegardless()
    }

    @objc private func openTrainingLog() {
        logPrompt?.orderOut(nil)
        NSWorkspace.shared.open(store.trainingLogURL)
    }

    @objc private func syncNow() { Task { await store.sync(forceHistory: true) } }

    @objc private func openSettings() {
        if settings == nil {
            let window = NSWindow(contentRect: .zero, styleMask: [.titled, .closable],
                                  backing: .buffered, defer: false)
            window.title = "骑行日历 · 设置"
            let view = NSHostingView(rootView: RideSettings(store: store) { [weak self] enabled in
                self?.floating = enabled
                UserDefaults.standard.set(enabled, forKey: "floatingPanel")
                self?.showDesktop()
            })
            window.contentView = view
            window.setContentSize(view.fittingSize)
            window.isReleasedWhenClosed = false
            window.center()
            settings = window
        }
        DispatchQueue.main.async {
            NSApp.activate(ignoringOtherApps: true)
            self.settings?.makeKeyAndOrderFront(nil)
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showDesktop()
        return true
    }
}

private final class InteractiveHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@main
struct RideCalendarEntry {
    @MainActor
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let delegate = RideApp()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}
