import AppKit
import SwiftUI
import Carbon.HIToolbox

@main @MainActor
enum CoveApplication {
    private static var retained: CoveDelegate?
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let delegate = CoveDelegate()
        retained = delegate
        app.delegate = delegate
        app.run()
    }
}

@MainActor
final class CovePanel: NSPanel {
    let fixture: Bool
    init(_ model: CoveModel, size: NSSize = .init(width: 448, height: 500)) {
        fixture = model.testing
        super.init(contentRect: NSRect(origin: .zero, size: size),
                   styleMask: [.borderless, .nonactivatingPanel, .resizable],
                   backing: .buffered, defer: false)
        title = "Cove"
        isFloatingPanel = true
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .floating
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        minSize = .init(width: 368, height: 386)
        maxSize = .init(width: 850, height: 1140)
        let surface = CoveDropSurface(frame: .init(origin: .zero, size: size), model: model)
        surface.hovering = { [weak model] active in if model?.dragging != active { model?.dragging = active } }
        let host = NSHostingView(rootView: CoveDesk(model: model, store: model.store))
        host.sizingOptions = []
        host.frame = surface.bounds
        host.autoresizingMask = [.width, .height]
        surface.addSubview(host)
        contentView = surface
        model.panel = self
        if fixture {
            alphaValue = 0
            setFrameOrigin(NSPoint(x: -16600, y: -16600))
        }
    }
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override var occlusionState: NSWindow.OcclusionState { fixture ? .visible : super.occlusionState }
    override func constrainFrameRect(_ rect: NSRect, to screen: NSScreen?) -> NSRect {
        if fixture { return rect }
        return super.constrainFrameRect(rect, to: screen)
    }
}

@MainActor
private final class CoveStatusTarget: CoveDropSurface {
    var clicked: (() -> Void)?
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) { rightMouseDown(with: event) }
        else { clicked?() }
    }
    override func rightMouseDown(with event: NSEvent) {
        guard let model else { return }
        NSMenu.popUpContextMenu(model.settingsMenu(status: true), with: event, for: self)
    }
    override func accessibilityPerformPress() -> Bool { clicked?(); return true }
}

@MainActor
final class CoveDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var model: CoveModel!
    private var panel: CovePanel!
    private let hotKey = SystemHotKey()
    private let shake = SystemShake()
    private var status: NSStatusItem?
    private var keyboard: Any?
    private var placing = false
    private var pendingFiles = [URL]()

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let index = CommandLine.arguments.firstIndex(of: "--self-test") {
            guard CommandLine.arguments.indices.contains(index + 1) else { exit(2) }
            let directory = URL(fileURLWithPath: CommandLine.arguments[index + 1], isDirectory: true)
            Task { @MainActor in
                do { try await CoveChecks.run(directory); exit(0) }
                catch { FileHandle.standardError.write(Data("Cove UI check failed. \(error)\n".utf8)); exit(1) }
            }
            return
        }
        do { model = CoveModel(try ShelfStore()) }
        catch {
            let alert = NSAlert(error: error)
            alert.messageText = "Cove couldn’t open your shelves"
            alert.informativeText = error.localizedDescription + "\nNo saved shelves were replaced."
            NSApp.activate()
            alert.runModal()
            NSApp.terminate(nil)
            return
        }
        installEditing()
        let prefs = UserDefaults.standard
        model.dock = CoveDock(rawValue: prefs.string(forKey: "Cove.dock") ?? "") ?? .free
        model.shaking = prefs.object(forKey: "Cove.shaking") as? Bool ?? true
        let width = min(850, max(368, (prefs.object(forKey: "Cove.width") as? Double) ?? 448))
        let height = min(1140, max(386, (prefs.object(forKey: "Cove.height") as? Double) ?? 500))
        panel = CovePanel(model, size: .init(width: width, height: height))
        panel.delegate = self
        model.changed = { [weak self] in self?.updateStatus() }
        model.movePanel = { [weak self] dock in
            guard let self else { return }
            self.model.dock = dock
            UserDefaults.standard.set(dock.rawValue, forKey: "Cove.dock")
            self.present(near: NSEvent.mouseLocation)
        }
        model.toggleShake = { [weak self] on in
            guard let self else { return }
            UserDefaults.standard.set(on, forKey: "Cove.shaking")
            self.model.shaking = on
            self.installShake()
        }
        model.quit = { NSApp.terminate(nil) }
        installStatus()
        model.shortcut = hotKey.register(keyCode: UInt32(kVK_ANSI_D), modifiers: UInt32(controlKey | shiftKey)) { [weak self] in
            self?.toggle()
        }
        keyboard = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            if let preview = self.model.previewPanel, preview.isKeyWindow,
               preview.key(event.keyCode) { return nil }
            guard self.panel.isKeyWindow, self.panel.attachedSheet == nil else { return event }
            if event.isARepeat, event.keyCode != 125 && event.keyCode != 126 { return event }
            return self.model.key(event.keyCode, event.modifierFlags) ? nil : event
        }
        installShake()
        SystemFileService.install(limit: 500) { [weak self] urls in self?.application(NSApp, open: urls) }
        present(near: NSEvent.mouseLocation)
        if !pendingFiles.isEmpty {
            let urls = pendingFiles
            pendingFiles.removeAll()
            application(NSApp, open: urls)
        }
        if !model.shortcut { model.show(model.t("⌃⇧D is in use. Use the menu bar icon.", "⌃⇧D를 사용할 수 없어 메뉴 막대 아이콘으로 열 수 있습니다.")) }
    }
    private func installStatus() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        status = item
        guard let button = item.button else { return }
        button.target = self
        button.action = #selector(statusAction(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        button.image = NSImage(systemSymbolName: "tray.full.fill", accessibilityDescription: "Cove")
        button.image?.isTemplate = true
        button.imagePosition = .imageLeading
        button.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        let target = CoveStatusTarget(frame: button.bounds, model: model)
        target.autoresizingMask = [.width, .height]
        target.clicked = { [weak self] in self?.toggle() }
        target.reveal = { [weak self] in self?.present(near: NSEvent.mouseLocation) }
        target.hovering = { [weak button] on in button?.highlight(on) }
        target.setAccessibilityElement(true)
        target.setAccessibilityRole(.button)
        target.setAccessibilityLabel("Cove")
        button.addSubview(target)
        updateStatus()
    }
    @objc private func statusAction(_ sender: NSStatusBarButton) {
        if let event = NSApp.currentEvent, event.type == .rightMouseUp || event.modifierFlags.contains(.control) {
            NSMenu.popUpContextMenu(model.settingsMenu(status: true), with: event, for: sender)
        } else { toggle() }
    }
    private func updateStatus() {
        guard let button = status?.button else { return }
        let count = model.rows.count
        button.title = count == 0 ? "" : " \(count)"
        button.toolTip = "Cove — \(model.store.active.name)\n" + model.t("Drop here or click to open. Right-click for options.",
                                                                     "여기에 놓거나 클릭해 여세요. 우클릭하면 메뉴가 열립니다.")
    }
    private func installShake() {
        shake.stop()
        if model.shaking {
            shake.start { [weak self] point in
                guard let self, self.model.canAcceptDrop, !self.panel.isVisible || !self.panel.frame.contains(point) else { return }
                self.present(near: point, activate: false)
            }
        }
    }
    func application(_ application: NSApplication, open urls: [URL]) {
        guard !CommandLine.arguments.contains("--self-test") else { return }
        guard model != nil, panel != nil else { pendingFiles += urls; return }
        present(near: NSEvent.mouseLocation)
        guard model.canAcceptDrop else {
            let text = model.t("Finish the open dialog, then send your files again.", "대화상자를 닫은 뒤 파일을 다시 보내세요.")
            if model.dialog != nil { model.failure = text } else { model.show(text) }
            return
        }
        guard urls.count <= 500, urls.allSatisfy({ $0.isFileURL }) else {
            model.show(model.t("Choose up to 500 local items.", "로컬 항목을 최대 500개까지 선택하세요."))
            return
        }
        let before = model.rows.count
        if model.importItems(urls.map(ShelfInput.file)), model.rows.count > before {
            let n = model.rows.count - before
            model.show(model.t("Added \(model.quantity(n)) to \(model.store.active.name)",
                               "\(model.store.active.name)에 \(n)개 추가함"))
        }
    }
    private func installEditing() {
        let main = NSMenu()
        let application = NSMenu()
        application.addItem(withTitle: "Quit Cove", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let appItem = NSMenuItem()
        appItem.submenu = application
        main.addItem(appItem)
        let edit = NSMenu(title: "Edit")
        for (name, key, selector) in [("Undo", "z", "undo:"), ("Cut", "x", "cut:"), ("Copy", "c", "copy:"),
                                      ("Paste", "v", "paste:"), ("Select All", "a", "selectAll:")] {
            edit.addItem(withTitle: name, action: NSSelectorFromString(selector), keyEquivalent: key)
        }
        let editItem = NSMenuItem()
        editItem.submenu = edit
        main.addItem(editItem)
        NSApp.mainMenu = main
    }
    private func toggle() {
        if panel.isVisible { model.hide() }
        else { present(near: NSEvent.mouseLocation) }
    }
    private func present(near point: NSPoint, activate: Bool = true) {
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(point) }) ?? NSScreen.main else { return }
        placing = true
        panel.setFrame(model.dock.frame(size: panel.frame.size, in: screen.visibleFrame, near: point), display: true)
        placing = false
        if activate { panel.makeKeyAndOrderFront(nil) }
        else { panel.orderFrontRegardless() }
        model.objectWillChange.send()
    }
    func windowDidEndLiveResize(_ notification: Notification) {
        UserDefaults.standard.set(panel.frame.width, forKey: "Cove.width")
        UserDefaults.standard.set(panel.frame.height, forKey: "Cove.height")
        snap()
    }
    func windowDidMove(_ notification: Notification) {
        guard !placing, !panel.inLiveResize, model.dock != .free, let area = panel.screen?.visibleFrame else { return }
        let side = model.dock == .left ? panel.frame.minX - area.minX : area.maxX - panel.frame.maxX
        if side > 26 {
            model.dock = .free
            UserDefaults.standard.set(CoveDock.free.rawValue, forKey: "Cove.dock")
        }
    }
    private func snap() {
        guard model.dock != .free, let area = panel.screen?.visibleFrame else { return }
        placing = true
        panel.setFrame(model.dock.frame(size: panel.frame.size, in: area,
            near: NSPoint(x: panel.frame.midX, y: panel.frame.minY + panel.frame.height * 0.62)), display: true)
        placing = false
    }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        Self.terminationReply(for: model)
    }
    static func terminationReply(for model: CoveModel?) -> NSApplication.TerminateReply {
        guard let model, model.busy != nil || model.preparingDrag else { return .terminateNow }
        // Keep the staging folder and its source payloads alive through the
        // final rename. Return control to the person instead of queuing a quit.
        if model.panel?.isVisible == false { model.movePanel?(model.dock) }
        else if !model.testing { model.panel?.makeKeyAndOrderFront(nil) }
        let notice = model.t("Cove is still working. Quit again when the current operation finishes.",
                             "아직 작업 중입니다. 완료되면 다시 종료해 주세요.")
        if model.dialog == nil { model.show(notice) } else { model.failure = notice }
        return .terminateCancel
    }
    func applicationWillTerminate(_ notification: Notification) {
        model?.previewPanel?.close()
        hotKey.unregister()
        shake.stop()
        if let keyboard { NSEvent.removeMonitor(keyboard) }
    }
}
