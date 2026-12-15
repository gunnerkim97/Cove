import SwiftUI
import AppKit

extension ShelfColor {
    var tint: Color {
        switch self {
        case .teal: Color(red: 0.03, green: 0.52, blue: 0.53)
        case .blue: Color(red: 0.17, green: 0.43, blue: 0.86)
        case .violet: Color(red: 0.50, green: 0.33, blue: 0.82)
        case .rose: Color(red: 0.80, green: 0.27, blue: 0.42)
        case .amber: Color(red: 0.76, green: 0.44, blue: 0.07)
        case .green: Color(red: 0.20, green: 0.56, blue: 0.31)
        }
    }
}

struct CoveFace: ButtonStyle {
    var filled: Bool = false
    var icon: Bool = false
    @Environment(\.isEnabled) private var enabled
    @Environment(\.colorScheme) private var scheme
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(filled ? Color.white : Color.primary)
            .lineLimit(1)
            .padding(.horizontal, icon ? 0 : 11)
            .frame(minWidth: icon ? 29 : 0, minHeight: icon ? 29 : 36)
            .background {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(filled ? Color(red: 0.04, green: 0.43, blue: 0.45) :
                          icon ? Color.clear : Color.primary.opacity(scheme == .dark ? 0.10 : 0.055))
            }
            .overlay(RoundedRectangle(cornerRadius: 9).fill(Color.primary.opacity(configuration.isPressed ? 0.12 : 0)))
            .contentShape(Rectangle())
            .opacity(enabled ? 1 : 0.38)
    }
}

struct CoveGlyph: View {
    let symbol: String
    let label: String
    let action: () -> Void
    @State private var inside = false
    init(_ symbol: String, _ label: String, action: @escaping () -> Void) {
        self.symbol = symbol
        self.label = label
        self.action = action
    }
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 14, weight: .medium))
        }
        .buttonStyle(CoveFace(icon: true))
        .background(Color.primary.opacity(inside ? 0.075 : 0), in: RoundedRectangle(cornerRadius: 7))
        .onHover { inside = $0 }.help(label).accessibilityLabel(label)
    }
}

struct CoveMark: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color(red: 0.025, green: 0.39, blue: 0.44))
            Circle().fill(Color(red: 1, green: 0.82, blue: 0.45)).frame(width: 6, height: 6).offset(x: 4, y: -5)
            Path { path in
                path.move(to: CGPoint(x: 4, y: 14))
                path.addCurve(to: CGPoint(x: 21, y: 15), control1: CGPoint(x: 11, y: 9), control2: CGPoint(x: 14, y: 19))
                path.move(to: CGPoint(x: 6, y: 18))
                path.addCurve(to: CGPoint(x: 20, y: 19), control1: CGPoint(x: 11, y: 14), control2: CGPoint(x: 14, y: 22))
            }.stroke(.white, style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
        }.frame(width: 26, height: 26).accessibilityHidden(true)
    }
}

struct CoveStillLife: View {
    var body: some View {
        ZStack {
            Ellipse().fill(.black.opacity(0.07)).frame(width: 134, height: 11).offset(y: 46)
            RoundedRectangle(cornerRadius: 12).fill(Color(red: 0.08, green: 0.41, blue: 0.46))
                .frame(width: 126, height: 65).offset(y: 6)
            ZStack {
                RoundedRectangle(cornerRadius: 6).fill(Color(red: 1, green: 0.79, blue: 0.4))
                Image(systemName: "link").font(.system(size: 22, weight: .semibold)).foregroundStyle(.brown).offset(y: -9)
            }.frame(width: 53, height: 70).rotationEffect(.degrees(-16)).offset(x: -34, y: -8)
            ZStack {
                RoundedRectangle(cornerRadius: 6).fill(Color(red: 0.98, green: 0.96, blue: 0.92))
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(0..<4, id: \.self) { n in
                        Capsule().fill(Color(red: 0.39, green: 0.52, blue: 0.61)).frame(width: n == 3 ? 19 : 33, height: 2.4)
                    }
                }.offset(y: -10)
            }.frame(width: 51, height: 78).rotationEffect(.degrees(6)).offset(x: 28, y: -14)
            ZStack {
                RoundedRectangle(cornerRadius: 7).fill(.white)
                ZStack {
                    RoundedRectangle(cornerRadius: 4).fill(Color(red: 0.69, green: 0.82, blue: 0.93))
                    Circle().fill(.white).frame(width: 10).offset(x: 12, y: -9)
                    Path { path in
                        path.move(to: CGPoint(x: 0, y: 28))
                        path.addLine(to: CGPoint(x: 17, y: 10))
                        path.addLine(to: CGPoint(x: 33, y: 25))
                        path.addLine(to: CGPoint(x: 44, y: 16))
                        path.addLine(to: CGPoint(x: 55, y: 28))
                        path.addLine(to: CGPoint(x: 55, y: 41))
                        path.addLine(to: CGPoint(x: 0, y: 41))
                    }.fill(Color(red: 0.22, green: 0.43, blue: 0.61))
                }.frame(width: 55, height: 41).clipShape(RoundedRectangle(cornerRadius: 4))
            }.frame(width: 64, height: 51).rotationEffect(.degrees(-6)).offset(x: -5, y: -1)
            Path { path in
                path.move(to: CGPoint(x: 10, y: 57))
                path.addQuadCurve(to: CGPoint(x: 15, y: 51), control: CGPoint(x: 8, y: 51))
                path.addLine(to: CGPoint(x: 57, y: 51))
                path.addCurve(to: CGPoint(x: 103, y: 51), control1: CGPoint(x: 61, y: 70), control2: CGPoint(x: 99, y: 70))
                path.addLine(to: CGPoint(x: 146, y: 51))
                path.addQuadCurve(to: CGPoint(x: 151, y: 57), control: CGPoint(x: 153, y: 51))
                path.addLine(to: CGPoint(x: 144, y: 91))
                path.addQuadCurve(to: CGPoint(x: 132, y: 100), control: CGPoint(x: 142, y: 100))
                path.addLine(to: CGPoint(x: 28, y: 100))
                path.addQuadCurve(to: CGPoint(x: 17, y: 91), control: CGPoint(x: 18, y: 100))
                path.closeSubpath()
            }.fill(LinearGradient(colors: [Color(red: 0.18, green: 0.72, blue: 0.68), Color(red: 0.03, green: 0.50, blue: 0.54)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing))
            Capsule().fill(.white.opacity(0.85)).frame(width: 29, height: 4).offset(y: 24)
        }.frame(width: 160, height: 110).accessibilityHidden(true)
    }
}

struct CoveDesk: View {
    @ObservedObject var model: CoveModel
    @ObservedObject var store: ShelfStore
    @Environment(\.colorScheme) private var scheme
    private var tint: Color { store.active.color.tint }
    private var dark: Bool { scheme == .dark }
    private func t(_ en: String, _ ko: String) -> String { model.t(en, ko) }

    var body: some View {
        ZStack {
            Color(nsColor: .windowBackgroundColor)
            VStack(spacing: 10) {
                titlebar
                tabs
                if store.active.entries.isEmpty { empty }
                else { contents }
                footer
            }.padding(14).disabled(model.dialog != nil)
            if model.dragging { dropIndicator.allowsHitTesting(false) }
            if let dialog = model.dialog {
                Color.black.opacity(0.22).contentShape(Rectangle()).onTapGesture { if dialog == .help { model.ask(nil) } }
                CoveEditor(model: model, dialog: dialog).id(dialog)
            } else if let message = model.message {
                notice(message)
            }
        }.font(.system(size: 13)).tint(tint)
        .clipShape(RoundedRectangle(cornerRadius: 19, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 19, style: .continuous)
                .strokeBorder(Color.primary.opacity(dark ? 0.20 : 0.13), lineWidth: 1)
                .allowsHitTesting(false)
        }
    }
    private var titlebar: some View {
        HStack(spacing: 6) {
            HStack(spacing: 8) {
                CoveMark()
                Text("Cove").font(.system(size: 18, weight: .bold, design: .rounded))
                if model.shortcut {
                    Text("⌃⇧D").font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
                        .padding(.horizontal, 5).padding(.vertical, 3)
                        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 5))
                }
                Spacer(minLength: 0)
            }.frame(height: 30).overlay { CoveHandle() }.help(t("Drag to move Cove", "드래그하여 Cove 이동"))
            CoveGlyph("arrow.uturn.backward", t("Undo removal  ⌘Z", "제거 실행 취소  ⌘Z"), action: model.undo)
                .disabled(!store.canUndo)
            CoveGlyph(model.dock == .left ? "sidebar.left" : "sidebar.right",
                      t("Dock to an edge", "화면 가장자리에 고정")) { model.pop(model.dockMenu()) }
            CoveGlyph("gearshape", t("Settings and shortcuts", "설정 및 단축키")) { model.pop(model.settingsMenu()) }
            CoveGlyph("xmark", t("Hide Cove  ⌘W", "Cove 숨기기  ⌘W"), action: model.hide)
        }
    }
    private var tabs: some View {
        HStack(spacing: 6) {
            ScrollViewReader { reader in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(store.shelves) { shelf in
                            Button { model.choose(shelf.id) } label: {
                                HStack(spacing: 5) {
                                    Circle().fill(shelf.color.tint).frame(width: 8, height: 8)
                                    Text(shelf.name).lineLimit(1).fontWeight(.semibold).frame(maxWidth: 138)
                                    Text("\(shelf.entries.count)").foregroundStyle(.secondary)
                                        .font(.system(size: 11, weight: .medium)).monospacedDigit()
                                }.padding(.horizontal, 8).frame(height: 31)
                                .background {
                                    if store.activeID == shelf.id {
                                        RoundedRectangle(cornerRadius: 9).fill(shelf.color.tint.opacity(dark ? 0.25 : 0.12))
                                    }
                                }.contentShape(Rectangle())
                            }.buttonStyle(.plain).id(shelf.id)
                                .accessibilityAddTraits(store.activeID == shelf.id ? .isSelected : [])
                                .help(shelf.name)
                        }
                    }
                }.onChange(of: store.activeID, initial: true) { _, id in reader.scrollTo(id) }
            }
            CoveGlyph("plus", t("New shelf  ⌘N", "새 선반  ⌘N")) { model.ask(.create) }
            CoveGlyph("ellipsis.circle", t("Manage shelves", "선반 관리")) { model.pop(model.shelfMenu()) }
        }.frame(height: 32)
    }
    private var empty: some View {
        GeometryReader { geometry in
            VStack(spacing: 10) {
                Spacer(minLength: 0)
                if geometry.size.height > 190 {
                    CoveStillLife().scaleEffect(geometry.size.height < 240 ? 0.82 : 1)
                }
                Text(t("Drop items here", "여기에 놓으세요")).font(.system(size: 21, weight: .semibold, design: .rounded))
                Text(t("Files, folders, images, links and text", "파일, 폴더, 이미지, 링크, 텍스트"))
                    .foregroundStyle(.secondary)
                HStack(spacing: 8) {
                    Button { model.openFiles() } label: { Label(t("Choose files…", "파일 선택…"), systemImage: "folder") }
                        .buttonStyle(CoveFace(filled: true))
                    Button { model.paste() } label: { Label(t("Paste", "붙여넣기"), systemImage: "doc.on.clipboard") }
                        .buttonStyle(CoveFace())
                }.padding(.top, 8)
                Spacer(minLength: 0)
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(tint.opacity(dark ? 0.09 : 0.045), in: RoundedRectangle(cornerRadius: 15))
        .overlay {
            RoundedRectangle(cornerRadius: 15).strokeBorder(tint.opacity(0.47),
                style: StrokeStyle(lineWidth: 1.4, lineCap: .round, dash: [5, 5]))
        }
    }
    private var contents: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                if !model.selected.isEmpty {
                    Button(t("Deselect", "선택 해제"), action: model.deselect).buttonStyle(.link)
                    Text(t("\(model.selected.count) selected", "\(model.selected.count)개 선택됨")).foregroundStyle(.secondary)
                } else {
                    Text(model.quantity(model.rows.count)).foregroundStyle(.secondary)
                    Button(t("Select all", "전체 선택"), action: model.selectAll).buttonStyle(.link)
                }
                Spacer()
                if !model.selected.isEmpty {
                    CoveGlyph("minus.circle", t("Remove selected  ⌫", "선택 항목 제거  ⌫")) { model.remove(model.selected) }
                }
                Button { model.pop(model.sortMenu()) } label: {
                    Label(t("Sort", "정렬"), systemImage: "arrow.up.arrow.down").fontWeight(.medium)
                }.buttonStyle(.plain).frame(height: 30)
            }.font(.system(size: 12)).monospacedDigit().padding(.horizontal, 12).frame(height: 36)
            Divider()
            ScrollViewReader { reader in
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(store.active.entries) { entry in
                            CoveRow(model: model, entry: entry, tint: tint).id(entry.id)
                        }
                    }.padding(5)
                }.onChange(of: model.scrollTo) { _, target in
                    if let target { reader.scrollTo(target); model.scrollTo = nil }
                }
            }
        }.background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 13))
            .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(Color.primary.opacity(0.09)).allowsHitTesting(false))
    }
    @ViewBuilder private var footer: some View {
        if let busy = model.busy {
            HStack {
                ProgressView().controlSize(.small)
                Text(busy).foregroundStyle(.secondary)
                Spacer()
            }.frame(height: 42)
        } else if model.rows.isEmpty {
            HStack(spacing: 8) {
                Image(systemName: model.shaking ? "hand.draw" : "cursorarrow.rays").foregroundStyle(tint)
                Text(model.shaking ? t("Shake a Finder drag to open Cove.", "Finder에서 드래그 중 흔들면 Cove가 열립니다.") :
                     t("Drop on the menu bar icon to add items.", "메뉴 막대 아이콘에 놓아 추가하세요."))
                    .font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(2)
                Spacer(minLength: 0)
                CoveGlyph("questionmark.circle", t("How to use Cove", "Cove 사용법")) { model.ask(.help) }
            }.frame(height: 32).padding(.leading, 4)
        } else {
            HStack(spacing: 7) {
                Button { model.pop(model.addMenu()) } label: { Label(t("Add", "추가"), systemImage: "plus") }.buttonStyle(CoveFace())
                Button { model.pop(model.exportMenu()) } label: { Label(t("Export", "내보내기"), systemImage: "square.and.arrow.up") }
                    .buttonStyle(CoveFace())
                Spacer(minLength: 0)
                HStack(spacing: 9) {
                    Image(systemName: "circle.grid.2x3.fill").font(.system(size: 15, weight: .medium))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(model.selected.isEmpty ? t("Drag all \(model.count)", "\(model.count)개 모두 드래그") :
                                t("Drag \(model.count) selected", "선택한 \(model.count)개 드래그"))
                            .font(.system(size: 13, weight: .semibold)).monospacedDigit()
                        Text(model.preparingDrag ? t("Preparing… Hold on", "복사 중… 누르고 계세요") : t("Click to copy", "클릭하여 복사")).font(.system(size: 10)).opacity(0.87)
                    }
                }.lineLimit(1).minimumScaleFactor(0.8).padding(.horizontal, 13).frame(minWidth: 138, minHeight: 43)
                    .foregroundStyle(.white).background(Color(red: 0.04, green: 0.43, blue: 0.45), in: RoundedRectangle(cornerRadius: 11))
                    .overlay { CoveDragTarget(model: model, entry: nil) }
                    .help(t("Drag files out as copies or click to copy  ⌘C", "복사본을 드래그하거나 클릭하여 복사  ⌘C"))
                    .accessibilityElement(children: .ignore).accessibilityLabel(t("Copy \(model.count) files", "파일 \(model.count)개 복사"))
                    .accessibilityAddTraits(.isButton).accessibilityAction { model.copyFiles() }
            }
        }
    }
    private var dropIndicator: some View {
        RoundedRectangle(cornerRadius: 17).fill(tint.opacity(0.15))
            .overlay(RoundedRectangle(cornerRadius: 17).strokeBorder(tint, lineWidth: 3))
            .padding(3)
            .overlay {
                Label(t("Add to ", "추가할 선반  ") + store.active.name, systemImage: "plus.circle.fill")
                    .lineLimit(1).font(.headline).padding(16).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 13))
                    .padding(22)
            }
    }
    private func notice(_ message: String) -> some View {
        VStack {
            Spacer()
            HStack(spacing: 10) {
                Text(message).font(.callout).lineLimit(3)
                Spacer(minLength: 0)
                if let url = model.lastExport {
                    Button(t("Show", "열기")) { model.reveal(url) }.buttonStyle(.borderless)
                } else if store.canUndo {
                    Button(t("Undo", "실행 취소"), action: model.undo).buttonStyle(.borderless)
                }
                CoveGlyph("xmark", t("Dismiss", "닫기"), action: model.dismissNotice)
            }.padding(.leading, 12).padding(.trailing, 5).padding(.vertical, 6)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
                .shadow(color: .black.opacity(0.14), radius: 6, y: 2)
        }.padding(.horizontal, 21).padding(.bottom, 68)
    }
}
