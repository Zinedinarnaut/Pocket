import AppKit
import SwiftUI
import OSLog

@main
enum PocketMain {
    @MainActor static func main() {
        let app = NSApplication.shared
        let delegate = PocketApp()
        app.setActivationPolicy(.accessory)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}

private final class ControlPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    // The search field leaves the view tree when a member joins. Handle
    // Escape at the panel so it also works with no focused SwiftUI control.
    var onEscape: () -> Void = {}
    override func cancelOperation(_ sender: Any?) { onEscape() }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.keyCode == 53, event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty {
            onEscape()
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}

@MainActor
final class PocketApp: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var panel: ControlPanel!
    private var desktop: Desktop!
    private var state: PocketState!
    private var outside: Any?
    private let log = Logger(subsystem: "com.zinedinarnaut.Pocket", category: "App")
    private var isTesting = false
    private let testDomain = "Pocket.Test.\(UUID())"

    func applicationDidFinishLaunching(_ notification: Notification) {
        let arguments = CommandLine.arguments
        let testFolder = arguments.firstIndex(of: "--self-test").flatMap {
            arguments.indices.contains($0 + 1) ? URL(fileURLWithPath: arguments[$0 + 1]) : nil
        }
        isTesting = testFolder != nil
        do {
            let renderer = try MetalRenderer()
            log.info("Rendering on \(renderer.device.name, privacy: .public)")
            state = PocketState(defaults: isTesting ? UserDefaults(suiteName: testDomain)! : .standard)
            desktop = try Desktop(renderer: renderer, state: state, testing: isTesting)
            desktop.showControls = { [weak self] in self?.show() }
            if !isTesting { desktop.didLock = { [weak self] in self?.dismiss() } }

            let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            statusItem = status
            status.button?.image = Theme.mark
            status.button?.toolTip = "Pocket · Pokémon companion"
            status.button?.setAccessibilityLabel("Pocket")
            status.expandedInterfaceDelegate = self
            let frame = NSRect(x: 0, y: 0, width: Theme.width, height: Theme.height)
            panel = ControlPanel(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
            panel.title = "Pocket"
            panel.onEscape = { [weak self] in
                guard let self else { return }
                if state.browsing { state.browsing = false }
                else { dismiss() }
            }
            if isTesting { panel.alphaValue = 0 }
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = true
            panel.isReleasedWhenClosed = false
            panel.isMovable = false
            panel.hidesOnDeactivate = false
            panel.level = .popUpMenu
            panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .ignoresCycle]
            let hosting = NSHostingView(rootView: Controls(state: state, preview: desktop.preview))
            hosting.sizingOptions = []
            hosting.frame = frame
            panel.contentView = hosting
            installShortcuts()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { [self] in
                show()
                if let testFolder {
                    runChecks(renderer: renderer, directory: testFolder)
                }
            }
        } catch {
            log.error("Launch failed: \(error.localizedDescription, privacy: .public)")
            if let testFolder {
                try? error.localizedDescription.write(to: testFolder.appendingPathComponent("failed.txt"),
                                                     atomically: true, encoding: .utf8)
            } else {
                NSAlert(error: error).runModal()
            }
            NSApp.terminate(nil)
        }
    }

    private func installShortcuts() {
        let bar = NSMenu()
        let app = bar.addItem(withTitle: "Pocket", action: nil, keyEquivalent: "")
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Close", action: #selector(dismiss), keyEquivalent: "w").target = self
        appMenu.addItem(withTitle: "Quit Pocket", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        app.submenu = appMenu
        let edit = bar.addItem(withTitle: "Edit", action: nil, keyEquivalent: "")
        let menu = NSMenu(title: "Edit")
        menu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        menu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        menu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        menu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        edit.submenu = menu
        NSApp.mainMenu = bar
    }

    private func show() {
        guard !desktop.isLocked else { return }
        guard let screen = statusItem.button?.window?.screen ?? NSScreen.main else { return }
        let anchor = statusItem.button.flatMap { button in
            button.window?.convertToScreen(button.convert(button.bounds, to: nil))
        }
        panel.setFrameOrigin(PanelLayout.origin(size: panel.frame.size, screen: screen.frame,
                                               visible: screen.visibleFrame, button: anchor))
        if isTesting {
            panel.orderFrontRegardless()
        } else {
            NSApp.activate()
            panel.makeKeyAndOrderFront(nil)
        }
        desktop.setPreview(active: true)
        if outside == nil && !isTesting {
            outside = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
                self?.dismiss()
            }
        }
    }

    @objc private func dismiss() {
        // Launch and pet double-click can open the panel without a menu session.
        if let session = statusItem.expandedInterfaceSession {
            session.cancel()
        } else {
            closePanel()
        }
    }

    private func closePanel() {
        guard panel.isVisible else { return }
        panel.orderOut(nil)
        desktop.setPreview(active: false)
        state.browsing = false
        if let outside { NSEvent.removeMonitor(outside) }
        outside = nil
        if NSApp.isActive { NSApp.deactivate() }
    }

    func applicationDidResignActive(_ notification: Notification) {
        if !isTesting { dismiss() }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        show()
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        desktop?.lockScreen.stop()
        if isTesting {
            UserDefaults.standard.removePersistentDomain(forName: testDomain)
        } else {
            desktop?.savePosition()
        }
    }

    private func runChecks(renderer: MetalRenderer, directory: URL) {
        Task {
            do {
                try await Task.sleep(for: .milliseconds(550))
                try await SelfCheck.run(renderer: renderer, directory: directory, panel: panel, desktop: desktop, state: state)
                try "PASS\n".write(to: directory.appendingPathComponent("passed.txt"), atomically: true, encoding: .utf8)
            } catch {
                try? error.localizedDescription.write(to: directory.appendingPathComponent("failed.txt"),
                                                     atomically: true, encoding: .utf8)
            }
            NSApp.terminate(nil)
        }
    }
}

extension PocketApp: @MainActor NSStatusItemExpandedInterfaceDelegate {
    func statusItem(_ statusItem: NSStatusItem, didBegin session: NSStatusItemExpandedInterfaceSession) {
        // Clicking the menu icon when the launch panel is open should close it.
        if panel.isVisible { session.cancel() } else { show() }
    }

    func statusItemDidEndExpandedInterfaceSession(_ statusItem: NSStatusItem, animated: Bool) {
        closePanel()
    }
}
