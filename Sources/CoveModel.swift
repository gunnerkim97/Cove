import AppKit
import UniformTypeIdentifiers
import SwiftUI

enum CoveDialog: String, Identifiable {
    case create, edit, rename, note, clear, delete, purge, help
    var id: String { rawValue }
}
enum CoveDock: String, CaseIterable {
    case free, left, right
    func frame(size: NSSize, in area: NSRect, near point: NSPoint) -> NSRect {
        let w = min(size.width, area.width), h = min(size.height, area.height)
        let gap = min(12, max(0, (area.width - w) / 2))
        let left = area.minX + gap, right = area.maxX - w - gap
        let x = self == .left ? left : self == .right ? right : min(max(point.x - w / 2, left), right)
        let y = min(max(point.y - h * 0.62, area.minY), area.maxY - h)
        return NSRect(x: x.rounded(), y: y.rounded(), width: w, height: h)
    }
}

@MainActor
final class CoveModel: ObservableObject {
    let store: ShelfStore
    let testing: Bool
    weak var panel: NSPanel?
    var previewPanel: CovePreview?
    var changed: (() -> Void)?
    var movePanel: ((CoveDock) -> Void)?
    var toggleShake: ((Bool) -> Void)?
    var quit: (() -> Void)?
    @Published var dock = CoveDock.free
    @Published var shaking = true
    @Published var shortcut = true
    @Published var selected: Set<UUID> = []
    @Published var anchor: UUID?
    @Published var scrollTo: UUID?
    @Published var dragging = false
    @Published var preparingDrag = false
    @Published var dialog: CoveDialog?
    @Published var failure: String?
    @Published var message: String?
    @Published var lastExport: URL?
    @Published var busy: String?
    @Published var korean: Bool
    private var noticeTask: Task<Void, Never>?
    private var cursor: UUID?

    init(_ store: ShelfStore, testing: Bool = false) {
        self.store = store
        self.testing = testing
        korean = !testing && (UserDefaults.standard.object(forKey: "Cove.korean") as? Bool ??
            (Locale.preferredLanguages.first?.hasPrefix("ko") == true))
    }
    func t(_ en: String, _ ko: String) -> String { korean ? ko : en }
    var canAcceptDrop: Bool { dialog == nil && panel?.attachedSheet == nil }
    var rows: [ShelfEntry] { store.active.entries }
    var count: Int { selected.isEmpty ? rows.count : selected.count }
    func quantity(_ n: Int) -> String { t(n == 1 ? "1 item" : "\(n) items", "\(n)개") }
    func changeLanguage() {
        korean.toggle()
        if !testing { UserDefaults.standard.set(korean, forKey: "Cove.korean") }
        changed?()
    }
    func hide() {
        guard panel?.attachedSheet == nil else { return }
        previewPanel?.close()
        panel?.orderOut(nil)
        dragging = false
    }
    func dismissNotice() {
        noticeTask?.cancel()
        message = nil
        lastExport = nil
    }
    func show(_ value: String, export: URL? = nil) {
        dismissNotice()
        message = value
        lastExport = export
        noticeTask = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(export == nil ? 4 : 10)) } catch { return }
            self?.dismissNotice()
        }
    }
    func ask(_ value: CoveDialog?) {
        guard value == nil || canAcceptDrop else { return }
        if value != nil, panel?.isVisible == false { movePanel?(dock) }
        failure = nil
        dismissNotice()
        dialog = value
    }
    @discardableResult
    func perform(reset: Bool = true, _ action: () throws -> Void) -> Bool {
        do {
            try action()
            if reset { deselect() }
            failure = nil
            changed?()
            return true
        } catch {
            if dialog != nil { failure = error.localizedDescription }
            else { show(error.localizedDescription) }
            return false
        }
    }
    func choose(_ id: UUID) {
        guard canAcceptDrop else { return }
        if perform({ try store.select(id) }) {
            dismissNotice()
            scrollTo = rows.first?.id
        }
    }
    func deselect() {
        selected = []
        anchor = nil
        cursor = nil
    }
    func pick(_ id: UUID, modifiers: NSEvent.ModifierFlags = []) {
        guard let last = rows.firstIndex(where: { $0.id == id }) else { return }
        if modifiers.contains(.shift), let anchor, let first = rows.firstIndex(where: { $0.id == anchor }) {
            let range = Set(rows[min(first, last)...max(first, last)].map(\.id))
            selected = modifiers.contains(.command) ? selected.union(range) : range
        } else {
            if modifiers.contains(.command) {
                if !selected.insert(id).inserted { selected.remove(id) }
            } else { selected = [id] }
            anchor = id
        }
        cursor = id
    }
    func selectAll() {
        selected = Set(rows.map(\.id))
        anchor = rows.first?.id
        cursor = rows.last?.id
    }
    func step(_ offset: Int, extend: Bool) {
        guard !rows.isEmpty else { return }
        let from = rows.firstIndex { $0.id == cursor } ?? (offset > 0 ? -1 : rows.count)
        let id = rows[max(0, min(rows.count - 1, from + offset))].id
        pick(id, modifiers: extend ? [.shift] : [])
        scrollTo = id
    }
    func undo() {
        if store.canUndo && perform({ try store.undo() }) { dismissNotice() }
    }
    func remove(_ ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        if perform(reset: false, { try store.remove(ids) }) {
            selected.subtract(ids)
            if let anchor, ids.contains(anchor) { self.anchor = nil }
            show(t("Removed from shelf", "선반에서 제거함"))
        }
    }
    func sort(_ order: ShelfSort) {
        _ = perform(reset: false) { try store.sort(order) }
    }
    @discardableResult
    func importItems(_ inputs: [ShelfInput]) -> Bool {
        guard !inputs.isEmpty else {
            show(t("Choose a file, image, link or plain text.", "파일, 이미지, 링크 또는 텍스트를 선택하세요."))
            return false
        }
        var n = 0
        guard perform(reset: false, { n = try store.add(inputs) }) else { return false }
        if n == 0 {
            show(t("Already on this shelf", "이미 선반에 있습니다"))
        } else {
            deselect()
            scrollTo = rows.last?.id
            if n < inputs.count { show(t("Added \(n). Skipped duplicates.", "\(n)개 추가함. 중복 항목은 건너뛰었습니다.")) }
            else { dismissNotice() }
        }
        return true
    }
    func paste() {
        guard !testing else { return }
        let clipboard = NSPasteboard.general
        let items = clipboard.pasteboardItems ?? []
        guard !CoveImport.isProtected(clipboard.types ?? []),
              !items.contains(where: { CoveImport.isProtected($0.types) }) else {
            show(t("Cove skips private and temporary clipboard items.", "비공개 또는 임시 클립보드 항목은 저장하지 않습니다."))
            return
        }
        importItems(CoveImport.decode(items))
    }
    func openFiles() {
        guard !testing, let panel, panel.attachedSheet == nil else { return }
        NSApp.activate()
        let origin = store.activeID
        let picker = NSOpenPanel()
        picker.canChooseFiles = true
        picker.canChooseDirectories = true
        picker.allowsMultipleSelection = true
        picker.prompt = t("Add to shelf", "선반에 추가")
        picker.beginSheetModal(for: panel) { [weak self] status in
            guard let self, status == .OK, self.store.activeID == origin else { return }
            self.importItems(picker.urls.map(ShelfInput.file))
        }
    }
    func locate(_ entry: ShelfEntry) {
        guard !testing, let panel, panel.attachedSheet == nil, entry.kind == .file, entry.missing else { return }
        let origin = store.activeID
        NSApp.activate()
        let picker = NSOpenPanel()
        picker.canChooseFiles = !entry.folder
        picker.canChooseDirectories = entry.folder
        picker.allowsMultipleSelection = false
        picker.resolvesAliases = false
        picker.prompt = t("Use this original", "원본으로 사용")
        picker.message = t("Locate “\(entry.originalName)”. Only the reference on this shelf will change.",
                           "‘\(entry.originalName)’의 위치를 지정하세요. 이 선반의 참조만 바뀝니다.")
        picker.beginSheetModal(for: panel) { [weak self] status in
            guard let self, status == .OK, self.store.activeID == origin, let url = picker.url else { return }
            if self.perform(reset: false, { try self.store.relink(entry.id, to: url) }) {
                self.show(self.t("Updated the file reference", "파일 위치를 업데이트했습니다"))
            }
        }
    }
    func openWith() {
        guard !testing, count > 0, busy == nil, !preparingDrag, let panel, panel.attachedSheet == nil else { return }
        let scope = scopeIDs, origin = store.activeID
        NSApp.activate()
        let picker = NSOpenPanel()
        picker.canChooseFiles = true
        picker.canChooseDirectories = false
        picker.allowsMultipleSelection = false
        picker.allowedContentTypes = [.applicationBundle]
        picker.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        picker.prompt = t("Open copies", "복사본 열기")
        picker.message = t("Choose an app to open temporary copies of \(quantity(scope.count)). Save elsewhere to keep edits.",
                           "임시 복사본 \(scope.count)개를 열 앱을 고르세요. 편집 내용은 다른 곳에 저장하세요.")
        picker.beginSheetModal(for: panel) { [weak self] status in
            guard let self, status == .OK, self.store.activeID == origin, let application = picker.url else { return }
            self.busy = self.t("Preparing copies…", "복사 준비 중…")
            Task { @MainActor in
                defer { self.busy = nil }
                do {
                    guard self.store.activeID == origin else { return }
                    let urls = try await self.store.prepareURLs(for: scope)
                    guard self.store.activeID == origin else { return }
                    _ = try await NSWorkspace.shared.open(urls, withApplicationAt: application,
                                                         configuration: NSWorkspace.OpenConfiguration())
                } catch { self.show(error.localizedDescription) }
            }
        }
    }
    func preview(_ entry: ShelfEntry? = nil) {
        guard let item = entry ?? rows.first(where: { $0.id == cursor && selected.contains($0.id) })
            ?? rows.first(where: { selected.contains($0.id) }) ?? rows.first else { return }
        guard !item.missing else { show(t("This item is unavailable.", "이 항목을 찾을 수 없습니다.")); return }
        guard !testing else { return }
        if previewPanel == nil { previewPanel = CovePreview() }
        previewPanel?.show(item, in: selected.count > 1 && selected.contains(item.id)
            ? rows.filter { selected.contains($0.id) } : rows)
    }
    func reveal(_ url: URL) {
        guard !testing else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }
    func purge() {
        guard busy == nil, !preparingDrag else { return }
        busy = t("Cleaning up…", "정리 중…")
        Task {
            defer { busy = nil }
            do {
                try await store.purgeTemporaryCopies()
                show(t("Cleared temporary copies", "임시 복사본을 삭제했습니다"))
            } catch { show(error.localizedDescription) }
        }
    }
    var scopeIDs: Set<UUID> { selected.isEmpty ? Set(rows.map(\.id)) : selected }
    func dragURLs(for id: UUID?) async -> [URL] {
        guard busy == nil, !preparingDrag else { return [] }
        preparingDrag = true
        defer { preparingDrag = false }
        let origin = store.activeID
        let scope: Set<UUID>
        if let id, !selected.contains(id) { scope = [id] }
        else { scope = scopeIDs }
        do {
            let urls = try await store.prepareURLs(for: scope)
            guard !Task.isCancelled, store.activeID == origin else { return [] }
            return urls
        }
        catch { if !Task.isCancelled { show(error.localizedDescription) }; return [] }
    }
    func copyFiles() {
        guard !testing, count > 0, busy == nil, !preparingDrag else { return }
        let scope = scopeIDs, origin = store.activeID
        let before = NSPasteboard.general.changeCount
        busy = t("Preparing copies…", "복사 준비 중…")
        Task {
            defer { busy = nil }
            do {
                guard store.activeID == origin else { return }
                let urls = try await store.prepareURLs(for: scope)
                guard store.activeID == origin else { return }
                let p = NSPasteboard.general
                guard p.changeCount == before else {
                    show(t("Clipboard changed during preparation. Copy again to replace it.",
                           "준비 중 클립보드가 바뀌었습니다. 바꾸려면 다시 복사하세요."))
                    return
                }
                p.clearContents()
                if p.writeObjects(urls.map { $0 as NSURL }) { show(t("Copied \(quantity(urls.count))", "\(urls.count)개 복사함")) }
                else { show(t("Cannot write to the clipboard.", "클립보드에 복사할 수 없습니다.")) }
            } catch { show(error.localizedDescription) }
        }
    }
    func copyText(_ entry: ShelfEntry) {
        guard !testing, let text = entry.text else { return }
        let p = NSPasteboard.general
        p.clearContents()
        if p.setString(text, forType: .string) { show(t("Copied as text", "텍스트로 복사함")) }
    }
    func export(zip: Bool) {
        guard !testing, count > 0, busy == nil, !preparingDrag, let panel, panel.attachedSheet == nil else { return }
        let scope = scopeIDs, origin = store.activeID
        NSApp.activate()
        let picker = NSOpenPanel()
        picker.canChooseFiles = false
        picker.canChooseDirectories = true
        picker.canCreateDirectories = true
        picker.prompt = zip ? t("Save ZIP", "ZIP 저장") : t("Export copies", "복사본 내보내기")
        picker.message = t("Choose a destination for \(quantity(count)). Originals stay in place.",
                           "\(count)개 항목의 저장 위치를 선택하세요. 원본은 그대로 유지됩니다.")
        picker.beginSheetModal(for: panel) { [weak self] status in
            guard let self, status == .OK, self.store.activeID == origin, let folder = picker.url else { return }
            self.busy = self.t("Exporting…", "내보내는 중…")
            Task { @MainActor in
                defer { self.busy = nil }
                do {
                    guard self.store.activeID == origin else { return }
                    let result = try await self.store.export(scope, to: folder, zip: zip)
                    self.show(self.t("Saved \(result.lastPathComponent)", "\(result.lastPathComponent) 저장함"), export: result)
                } catch { self.show(error.localizedDescription) }
            }
        }
    }
    func key(_ code: UInt16, _ flags: NSEvent.ModifierFlags = []) -> Bool {
        if code == 53 {
            if dialog != nil { ask(nil) }
            else if !selected.isEmpty { deselect() }
            else { hide() }
            return true
        }
        guard dialog == nil, !flags.contains(.control) else { return false }
        if flags.contains(.command) {
            switch code {
            case 0: selectAll()
            case 6: undo()
            case 8: copyFiles()
            case 9: paste()
            case 14: export(zip: flags.contains(.option))
            case 31: if flags.contains(.option) { openWith() } else { openFiles() }
            case 45: ask(.create)
            case 13: hide()
            case 12: quit?()
            default:
                guard let index = [18,19,20,21,23,22,26,28,25].firstIndex(of: Int(code)),
                      store.shelves.indices.contains(index) else { return false }
                choose(store.shelves[index].id)
            }
            return true
        }
        guard !flags.contains(.option) else { return false }
        switch code {
        case 49, 36: preview()
        case 51, 117: remove(selected)
        case 125, 126: step(code == 125 ? 1 : -1, extend: flags.contains(.shift))
        default: return false
        }
        return true
    }
}
