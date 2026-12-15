import AppKit

@MainActor
private final class CoveMenuItem: NSMenuItem {
    let actionBlock: () -> Void
    init(_ label: String, _ symbol: String? = nil, on: Bool = false, enabled: Bool = true, action: @escaping () -> Void) {
        actionBlock = action
        super.init(title: label, action: #selector(fire), keyEquivalent: "")
        target = self
        state = on ? .on : .off
        isEnabled = enabled
        if let symbol { image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
    }
    required init(coder: NSCoder) { fatalError("init(coder:) unavailable") }
    @objc private func fire() { actionBlock() }
}

@MainActor
extension CoveModel {
    func pop(_ menu: NSMenu) {
        guard let panel else { return }
        menu.popUp(positioning: nil, at: panel.mouseLocationOutsideOfEventStream, in: panel.contentView)
    }
    private func menu() -> NSMenu {
        let result = NSMenu()
        result.autoenablesItems = false
        return result
    }
    func addMenu() -> NSMenu {
        let result = menu()
        result.addItem(CoveMenuItem(t("Choose files or folders…", "파일 및 폴더 선택…"), "folder.badge.plus", action: openFiles))
        result.addItem(CoveMenuItem(t("Paste", "붙여넣기"), "doc.on.clipboard", action: paste))
        result.addItem(CoveMenuItem(t("New text clip…", "새 텍스트…"), "text.append") { self.ask(.note) })
        return result
    }
    func exportMenu() -> NSMenu {
        let result = menu()
        result.addItem(CoveMenuItem(t("Export copies…", "복사본 내보내기…"), "square.and.arrow.up") { self.export(zip: false) })
        result.addItem(CoveMenuItem(t("Save ZIP archive…", "ZIP으로 저장…"), "archivebox") { self.export(zip: true) })
        result.addItem(CoveMenuItem(t("Open copies with…", "다른 앱으로 복사본 열기…"), "app.badge", action: openWith))
        result.addItem(.separator())
        result.addItem(CoveMenuItem(t("Name outgoing copies…", "복사본 이름 지정…"), "pencil") { self.ask(.rename) })
        let named = rows.contains { (self.selected.isEmpty || self.selected.contains($0.id)) && $0.name != $0.originalName }
        result.addItem(CoveMenuItem(t("Restore original names", "원래 이름으로 복원"), "arrow.uturn.backward", enabled: named) {
            self.perform(reset: false) { try self.store.resetNames(self.selected) }
        })
        return result
    }
    func sortMenu() -> NSMenu {
        let result = menu()
        let options: [(ShelfSort, String, String)] = [
            (.name, t("Name", "이름"), "textformat.abc"), (.kind, t("Kind", "종류"), "square.grid.2x2"),
            (.newest, t("Newest first", "최근 추가한 순"), "clock"), (.oldest, t("Oldest first", "먼저 추가한 순"), "clock.arrow.circlepath")
        ]
        for (option, label, symbol) in options {
            result.addItem(CoveMenuItem(label, symbol) { self.sort(option) })
        }
        return result
    }
    private func moveItem() -> NSMenuItem {
        let parent = NSMenuItem(title: t("Move \(quantity(count)) to shelf", "\(count)개를 다른 선반으로 이동"), action: nil, keyEquivalent: "")
        let choices = menu()
        let ids = scopeIDs
        let origin = store.activeID
        for shelf in store.shelves where shelf.id != origin {
            choices.addItem(CoveMenuItem(shelf.name) {
                guard self.store.activeID == origin else { return }
                if self.perform({ try self.store.move(ids, to: shelf.id) }) {
                    self.show(self.t("Moved \(self.quantity(ids.count)) to \(shelf.name)", "\(shelf.name)에 \(ids.count)개 이동함"))
                }
            })
        }
        parent.submenu = choices
        return parent
    }
    func contextMenu(_ entry: ShelfEntry?) -> NSMenu {
        let result = menu()
        if let entry {
            if !selected.contains(entry.id) { pick(entry.id) }
            result.addItem(CoveMenuItem(t("Quick Look", "훑어보기"), "eye", enabled: !entry.missing) { self.preview(entry) })
            if entry.kind == .text || entry.kind == .link {
                result.addItem(CoveMenuItem(t("Copy as text", "텍스트로 복사"), "text.quote") { self.copyText(entry) })
            }
            if entry.kind == .file && entry.missing {
                result.addItem(CoveMenuItem(t("Locate missing file…", "누락된 파일 찾기…"), "folder.badge.questionmark") {
                    self.locate(entry)
                })
            } else if entry.kind == .file {
                result.addItem(CoveMenuItem(t("Show original in Finder", "Finder에서 원본 표시"), "folder", enabled: !entry.missing) {
                    self.reveal(entry.url)
                })
            }
        }
        result.addItem(CoveMenuItem(t("Copy files", "파일 복사"), "doc.on.doc", action: copyFiles))
        let outputs = NSMenuItem(title: t("Export", "내보내기"), action: nil, keyEquivalent: "")
        outputs.submenu = exportMenu()
        result.addItem(outputs)
        if store.shelves.count > 1 { result.addItem(moveItem()) }
        if !selected.isEmpty {
            result.addItem(.separator())
            result.addItem(CoveMenuItem(t("Remove from shelf", "선반에서 제거"), "minus.circle") { self.remove(self.selected) })
        }
        return result
    }
    func shelfMenu() -> NSMenu {
        let result = menu()
        for shelf in store.shelves {
            result.addItem(CoveMenuItem(shelf.name, on: store.activeID == shelf.id) { self.choose(shelf.id) })
        }
        result.addItem(.separator())
        result.addItem(CoveMenuItem(t("New shelf…", "새 선반…"), "plus") { self.ask(.create) })
        result.addItem(CoveMenuItem(t("Edit shelf…", "선반 편집…"), "pencil") { self.ask(.edit) })
        if store.shelves.count > 1 && !rows.isEmpty { result.addItem(moveItem()) }
        result.addItem(CoveMenuItem(t("Clear this shelf…", "선반 비우기…"), "rectangle.stack.badge.minus", enabled: !rows.isEmpty) { self.ask(.clear) })
        result.addItem(CoveMenuItem(t("Delete shelf…", "선반 삭제…"), "trash", enabled: store.shelves.count > 1) { self.ask(.delete) })
        return result
    }
    func dockMenu() -> NSMenu {
        let result = menu()
        for option in CoveDock.allCases {
            let title = option == .left ? t("Dock left", "왼쪽 고정") : option == .right ? t("Dock right", "오른쪽 고정") : t("Float near pointer", "포인터 근처에 표시")
            result.addItem(CoveMenuItem(title, on: dock == option) { self.movePanel?(option) })
        }
        return result
    }
    func settingsMenu(status: Bool = false) -> NSMenu {
        let result = menu()
        if status {
            result.addItem(CoveMenuItem(t("Show Cove", "Cove 열기"), "tray.full") { self.movePanel?(self.dock) })
            let shelves = NSMenuItem(title: t("Shelves", "선반"), action: nil, keyEquivalent: "")
            shelves.submenu = shelfMenu()
            shelves.isEnabled = canAcceptDrop
            result.addItem(shelves)
            let position = NSMenuItem(title: t("Position", "위치"), action: nil, keyEquivalent: "")
            position.submenu = dockMenu()
            result.addItem(position)
            result.addItem(.separator())
        }
        result.addItem(CoveMenuItem(t("Open on drag shake", "드래그 중 흔들어 열기"), on: shaking) { self.toggleShake?(!self.shaking) })
        result.addItem(CoveMenuItem(t("Clear temporary copies…", "임시 복사본 정리…"), "trash", enabled: canAcceptDrop && busy == nil && !preparingDrag) {
            if self.panel?.isVisible != true { self.movePanel?(self.dock) }
            self.ask(.purge)
        })
        result.addItem(CoveMenuItem(korean ? "English" : "한국어", "globe", action: changeLanguage))
        result.addItem(CoveMenuItem(t("How to use Cove", "Cove 사용법"), "questionmark.circle", enabled: canAcceptDrop) {
            if self.panel?.isVisible != true { self.movePanel?(self.dock) }
            self.ask(.help)
        })
        result.addItem(.separator())
        result.addItem(CoveMenuItem(t("Quit Cove", "Cove 종료"), "power") { self.quit?() })
        return result
    }
}
