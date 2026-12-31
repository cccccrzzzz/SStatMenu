import AppKit
import SwiftUI

@main
struct SStatMenuApp {
    @MainActor static func main() {
        let application = NSApplication.shared
        application.setActivationPolicy(.accessory)
        let delegate = AppDelegate()
        application.delegate = delegate
        withExtendedLifetime(delegate) { application.run() }
    }
}

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private let monitor = Monitor()
    private let popover = NSPopover()
    private lazy var item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private var displayedMark: MenuMark?
    private var displayedMode: StatusMode?
    private var dashboard: Dashboard {
        Dashboard(monitor: monitor, openActivity: { [weak self] in self?.openActivity() },
                  quit: { NSApp.terminate(nil) })
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        #if DEBUG
        if CommandLine.arguments.contains("--check-panel") {
            Task { await checkPanels() }
            return
        }
        #else
        item.autosaveName = "SStatMenu"
        #endif
        let button = item.button
        button?.target = self
        button?.action = #selector(toggle)
        button?.sendAction(on: [.leftMouseDown, .rightMouseDown])
        button?.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        button?.imageScaling = .scaleNone
        button?.imageHugsTitle = true
        button?.setAccessibilityLabel("S Stat Menu")
        popover.behavior = .transient
        popover.delegate = self
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(self, selector: #selector(sleep), name: NSWorkspace.willSleepNotification, object: nil)
        workspace.addObserver(self, selector: #selector(wake), name: NSWorkspace.didWakeNotification, object: nil)
        monitor.onChange = { [weak self] in self?.updateButton() }
        updateButton()
        monitor.start()
        #if DEBUG
        let checkSwitches = CommandLine.arguments.contains("--check-switches")
        if checkSwitches || CommandLine.arguments.contains("--check-popover") {
            Task {
                try? await Task.sleep(for: .milliseconds(400))
                popover.animates = false
                show()
                try? await Task.sleep(for: .milliseconds(400))
                let size = popover.contentSize
                print("Popover visible", popover.isShown, "size", size)
                guard popover.isShown, size == Dashboard.size,
                      let button = item.button, button.image?.isTemplate == true else { exit(1) }
                print("Status item", button.bounds, "image", button.image!.size, "title", button.title)
                if let cell = button.cell {
                    print("Glyph", cell.imageRect(forBounds: button.bounds),
                          "readout", cell.titleRect(forBounds: button.bounds))
                }
                if checkSwitches {
                    guard await checkMetricSwitches(popover, monitor: monitor) else { exit(1) }
                }
                let selected = monitor.selected
                popover.performClose(nil)
                try? await Task.sleep(for: .milliseconds(100))
                guard !popover.isShown, popover.contentViewController == nil else { exit(1) }
                show()
                try? await Task.sleep(for: .milliseconds(150))
                guard popover.isShown, popover.contentSize == Dashboard.size,
                      monitor.selected == selected else { exit(1) }
                print("Released and reopened the dashboard")
                popover.performClose(nil)
                NSApp.terminate(nil)
            }
        }
        #endif
    }

    private func updateButton() {
        guard let button = item.button else { return }
        let mode = monitor.mode
        let mark = MenuMark(glyph: monitor.glyph, mode: mode, sample: monitor.latest)
        if mark != displayedMark {
            button.image = mark.image
            displayedMark = mark
        }
        let position: NSControl.ImagePosition = mode == .icon ? .imageOnly : .imageLeading
        if button.imagePosition != position { button.imagePosition = position }
        let title = mode.readout(monitor.latest)
        if button.title != title || displayedMode != mode {
            displayedMode = mode
            button.title = title
            button.setAccessibilityValue(title.isEmpty ? "" : "\(mode.label) \(title)")
        }
        if let latest = monitor.latest {
            button.toolTip = "CPU \(Readout.percent(latest.cpu))    内存压力 \(latest.memoryPressure?.label ?? "—")"
                + "    占用 \(Readout.percent(latest.memoryRatio))\n↓ \(Readout.rate(latest.download))    ↑ \(Readout.rate(latest.upload))"
        }
    }

    @objc private func wake() { monitor.start() }
    @objc private func sleep() { monitor.stop() }

    @objc private func toggle() {
        if NSApp.currentEvent?.type == .rightMouseDown || NSApp.currentEvent?.modifierFlags.contains(.control) == true {
            popover.performClose(nil)
            let menu = NSMenu()
            for (title, action) in [("显示面板", #selector(show)), ("打开活动监视器", #selector(openActivity)), ("退出 S Stat Menu", #selector(quit))] {
                let entry = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
                entry.target = self
            }
            if let button = item.button {
                menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.minY), in: button)
            }
        } else if popover.isShown {
            popover.performClose(nil)
        } else {
            show()
        }
    }

    @objc private func show() {
        guard let button = item.button else { return }
        if popover.contentViewController == nil {
            let controller = NSHostingController(rootView: dashboard)
            let size = controller.view.fittingSize
            controller.preferredContentSize = size
            controller.view.setFrameSize(size)
            popover.contentViewController = controller
            popover.contentSize = size
        }
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    func popoverDidClose(_ notification: Notification) {
        // Keep sampling and the selected metric, but stop layout and drawing
        // entirely when the user only needs the menu bar readout.
        if !popover.isShown { popover.contentViewController = nil }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        show()
        return true
    }

    @objc private func openActivity() {
        popover.performClose(nil)
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.ActivityMonitor")
        else { NSSound.beep(); return }
        NSWorkspace.shared.openApplication(at: url, configuration: .init())
    }
    @objc private func quit() { NSApp.terminate(nil) }
    func applicationWillTerminate(_ notification: Notification) {
        monitor.stop()
        #if DEBUG
        if CommandLine.arguments.contains("--check-panel") { return }
        #endif
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        NSStatusBar.system.removeStatusItem(item)
    }
}
