import SwiftUI
import AppKit
import ImageIO

struct CoveRow: View {
    @ObservedObject var model: CoveModel
    let entry: ShelfEntry
    let tint: Color
    @State private var hover = false
    @State private var detail = ""
    @State private var thumbnail: NSImage?
    private func t(_ en: String, _ ko: String) -> String { model.t(en, ko) }
    private var selected: Bool { model.selected.contains(entry.id) }

    var body: some View {
        let missing = entry.missing
        HStack(spacing: 4) {
            HStack(spacing: 11) {
                ZStack(alignment: .bottomTrailing) {
                    if let thumbnail {
                        Image(nsImage: thumbnail).resizable().scaledToFit().frame(width: 33, height: 33)
                            .clipShape(RoundedRectangle(cornerRadius: 5))
                    } else {
                        Image(systemName: symbol).font(.system(size: 16, weight: .medium)).foregroundStyle(color)
                            .frame(width: 33, height: 33).background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 9))
                    }
                    if selected {
                        Image(systemName: "checkmark.circle.fill").symbolRenderingMode(.palette)
                            .foregroundStyle(.white, tint).background(.white, in: Circle())
                            .font(.system(size: 14, weight: .semibold)).offset(x: 3, y: 2)
                    }
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(entry.name).font(.system(size: 13, weight: .medium)).lineLimit(1).truncationMode(.middle)
                    Text(missing ? t("Original unavailable", "원본을 찾을 수 없음") :
                            (entry.name != entry.originalName ? entry.originalName : detail))
                        .font(.system(size: 11.5)).foregroundStyle(missing ? Color.orange : .secondary)
                        .lineLimit(1).truncationMode(entry.kind == .file ? .middle : .tail)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.padding(.leading, 9).frame(height: 51)
                .overlay { CoveDragTarget(model: model, entry: entry) }
                .accessibilityElement(children: .ignore).accessibilityLabel(entry.name)
                .accessibilityValue(missing ? t("Missing", "없음") : detail)
                .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
                .accessibilityAction { model.pick(entry.id, modifiers: [.command]) }
                .help(entry.kind == .file ? entry.url.path : String(detail.prefix(256)))
            if missing && entry.kind == .file {
                CoveGlyph("folder.badge.questionmark", t("Locate missing file", "파일 찾기")) { model.locate(entry) }
            } else {
                CoveGlyph("eye", t("Quick Look  Space", "훑어보기  스페이스")) { model.preview(entry) }.disabled(missing)
            }
            CoveGlyph("xmark", t("Remove from shelf", "선반에서 제거")) { model.remove([entry.id]) }
        }.padding(.trailing, 5)
            .background(RoundedRectangle(cornerRadius: 9).fill(selected ? tint.opacity(0.15) : Color.primary.opacity(hover ? 0.045 : 0)))
            .onHover { hover = $0 }
            .task(id: entry.url) {
                switch entry.kind {
                case .file:
                    detail = entry.url.deletingLastPathComponent().lastPathComponent
                    if !missing { thumbnail = NSWorkspace.shared.icon(forFile: entry.url.path) }
                case .image:
                    detail = "PNG"
                    guard !missing else { return }
                    let url = entry.url
                    let result = await Task.detached(priority: .utility) { () -> (CGImage, Int, Int)? in
                        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                              let w = props[kCGImagePropertyPixelWidth] as? Int,
                              let h = props[kCGImagePropertyPixelHeight] as? Int,
                              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                                kCGImageSourceCreateThumbnailFromImageAlways: true,
                                kCGImageSourceThumbnailMaxPixelSize: 96,
                                kCGImageSourceCreateThumbnailWithTransform: true
                              ] as CFDictionary) else { return nil }
                        return (image, w, h)
                    }.value
                    if !Task.isCancelled, let (image, w, h) = result {
                        thumbnail = NSImage(cgImage: image, size: .zero)
                        detail = "PNG    \(w) × \(h)"
                    }
                case .link, .text:
                    detail = String((entry.text ?? "").prefix(260)).replacingOccurrences(of: "\n", with: " ")
                }
            }
    }
    private var symbol: String {
        switch entry.kind {
        case .file: "doc"
        case .image: "photo"
        case .link: "link"
        case .text: "text.alignleft"
        }
    }
    private var color: Color {
        switch entry.kind {
        case .file: .secondary
        case .image: .pink
        case .link: .blue
        case .text: .purple
        }
    }
}

struct CoveEditor: View {
    @ObservedObject var model: CoveModel
    let dialog: CoveDialog
    @State private var input = ""
    @State private var start = "1"
    @State private var color: ShelfColor = .teal
    @FocusState private var focus: Bool
    private func t(_ en: String, _ ko: String) -> String { model.t(en, ko) }
    private var title: String {
        switch dialog {
        case .create: t("New shelf", "새 선반")
        case .edit: t("Edit shelf", "선반 편집")
        case .rename: t("Name outgoing copies", "복사본 이름 지정")
        case .note: t("New text clip", "텍스트 추가")
        case .clear: t("Clear this shelf?", "이 선반을 비울까요?")
        case .delete: t("Delete this shelf?", "선반을 삭제할까요?")
        case .purge: t("Clear temporary copies?", "임시 복사본을 삭제할까요?")
        case .help: t("Using Cove", "Cove 사용법")
        }
    }
    private var submit: String {
        switch dialog {
        case .create: t("Create shelf", "선반 만들기")
        case .edit: t("Save", "저장")
        case .rename: t("Apply", "적용")
        case .note: t("Add text", "텍스트 추가")
        case .clear, .purge: t("Clear", "비우기")
        case .delete: t("Delete", "삭제")
        case .help: t("Done", "완료")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(title).font(.system(size: 18, weight: .semibold, design: .rounded)).accessibilityAddTraits(.isHeader)
            fields
            if let failure = model.failure { Text(failure).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Spacer()
                if dialog != .help {
                    Button(t("Cancel", "취소")) { model.ask(nil) }.keyboardShortcut(.cancelAction)
                }
                Button(submit, action: apply)
                    .buttonStyle(.borderedProminent)
                    .tint([CoveDialog.delete, .purge, .clear].contains(dialog) ? Color.red : ShelfColor.teal.tint)
                    .keyboardShortcut(dialog == .note ? KeyboardShortcut(.return, modifiers: .command) : .defaultAction)
                    .disabled([CoveDialog.create, .edit, .note].contains(dialog) && input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }.controlSize(.large)
        }.padding(20).frame(maxWidth: 360)
            .background(Color(nsColor: .windowBackgroundColor), in: RoundedRectangle(cornerRadius: 16))
            .shadow(color: .black.opacity(0.22), radius: 16, y: 6)
            .padding(12)
            .onAppear {
                if dialog == .edit { input = model.store.active.name; color = model.store.active.color }
                if dialog == .rename { input = model.store.active.name }
                focus = true
            }
    }

    @ViewBuilder private var fields: some View {
        switch dialog {
        case .create, .edit:
            TextField(t("Shelf name", "선반 이름"), text: $input).focused($focus).controlSize(.large).onSubmit(apply)
            HStack(spacing: 13) {
                ForEach(ShelfColor.allCases, id: \.self) { hue in
                    Button { color = hue } label: {
                        Circle().fill(hue.tint).frame(width: 26, height: 26)
                            .overlay { if hue == color { Image(systemName: "checkmark").bold().foregroundStyle(.white) } }
                    }.buttonStyle(.plain).accessibilityLabel(hue.rawValue)
                        .accessibilityAddTraits(hue == color ? .isSelected : [])
                }
            }
        case .rename:
            HStack(alignment: .bottom, spacing: 10) {
                VStack(alignment: .leading) {
                    Text(t("Prefix", "접두어")).foregroundStyle(.secondary)
                    TextField(t("Optional", "선택"), text: $input).focused($focus)
                }
                VStack(alignment: .leading) {
                    Text(t("Start at", "시작 번호")).foregroundStyle(.secondary)
                    TextField("1", text: $start).frame(width: 80)
                }
            }.controlSize(.large)
            if let n = Int(start), (0...999999999).contains(n) {
                let prefix = input.trimmingCharacters(in: .whitespacesAndNewlines)
                let first = model.rows.first { model.selected.isEmpty || model.selected.contains($0.id) }
                let ext = first?.folder == true ? "" : ((first?.originalName ?? "") as NSString).pathExtension
                Text((prefix.isEmpty ? "" : prefix + "-") + String(format: "%02d", n) + (ext.isEmpty ? "" : "." + ext))
                    .font(.system(.body, design: .monospaced)).lineLimit(1)
            }
            Text(t("Applies to \(model.quantity(model.count)) in shelf order. File extensions and originals stay unchanged.",
                   "선반 순서대로 \(model.count)개에 적용됩니다. 확장자와 원본은 유지됩니다.")).foregroundStyle(.secondary)
        case .note:
            TextEditor(text: $input).focused($focus).frame(height: 110).font(.body).padding(6)
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                .accessibilityLabel(title)
        case .clear, .delete:
            Text(model.store.active.name).fontWeight(.medium).lineLimit(1)
            Text(t("Removes \(model.quantity(model.rows.count)) from Cove. Original files stay in place. Undo is available until the next shelf edit.",
                   "Cove에서 \(model.rows.count)개 항목을 제거합니다. 원본은 유지되며 다음 편집 전까지 되돌릴 수 있습니다."))
        case .purge:
            Text(t("Removes temporary drag and clipboard files. Finish pending transfers first. Shelf items and originals are kept.",
                   "드래그와 클립보드용 임시 파일을 삭제합니다. 진행 중인 전송을 먼저 마치세요. 선반과 원본은 유지됩니다."))
        case .help:
            Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 7) {
                help("⌃⇧D", model.shortcut ? t("Show or hide Cove", "Cove 열기 및 숨기기") : t("Shortcut in use", "단축키 사용 중"))
                help("⌘O   ⌘V", t("Choose files or paste", "파일 선택 또는 붙여넣기"))
                help("⌘N   ⌘1–9", t("Create or switch shelves", "선반 생성 또는 전환"))
                help("⌘A   ⇧↑↓", t("Select all or extend", "모두 선택 또는 범위 선택"))
                help(t("Space", "스페이스"), t("Quick Look", "훑어보기"))
                help("⌘C   ⌥⌘O", t("Copy or open copies", "복사 또는 복사본 열기"))
                help("⌘E   ⌥⌘E", t("Export folder or ZIP", "폴더 또는 ZIP으로 저장"))
                help("⌫   ⌘Z", t("Remove or undo", "제거 또는 실행 취소"))
            }.font(.callout)
            Text(t("Drag a row or the whole set into another app. Cove transfers copies. Right-click a row for more options.",
                   "항목 또는 전체를 다른 앱으로 드래그하면 복사본이 전송됩니다. 우클릭으로 추가 메뉴를 여세요."))
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
    private func help(_ key: String, _ label: String) -> some View {
        GridRow {
            Text(key).fontWeight(.semibold)
            Text(label)
        }
    }
    private func apply() {
        guard model.dialog == dialog else { return }
        let success: Bool
        switch dialog {
        case .create: success = model.perform { try model.store.create(name: input, color: color) }
        case .edit: success = model.perform(reset: false) { try model.store.rename(name: input, color: color) }
        case .rename:
            guard let n = Int(start) else { model.failure = t("Enter a start number.", "시작 번호를 입력하세요."); return }
            success = model.perform(reset: false) { try model.store.batchRename(model.selected, prefix: input, start: n) }
        case .note: success = model.importItems([.text(input)])
        case .clear: success = model.perform { try model.store.clear() }
        case .delete: success = model.perform { try model.store.deleteActive() }
        case .purge: model.purge(); success = true
        case .help: success = true
        }
        if success { model.ask(nil) }
    }
}
