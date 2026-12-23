import SwiftUI
import UniformTypeIdentifiers

/// У новому SDK @State — макрос, для якого потрібен Xcode. Псевдонім бере звичайну обгортку і збирається без нього.
typealias Local<V> = SwiftUI.State<V>

// Кольори: стіл, на якому лежать чеки, термопапір і синьо-фіолетовий копірки.
extension Color {
    static func pair(_ l: UInt32, _ d: UInt32) -> Color {
        func c(_ v: UInt32) -> NSColor { NSColor(srgbRed: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1) }
        return Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? c(d) : c(l) })
    }
    static let desk = pair(0xCFD8DE, 0x20272E)
    static let sheet = pair(0xF6F8F9, 0x2B333B)
    static let ink = pair(0x1C2733, 0xEDF1F4)
    static let soft = pair(0x566472, 0xA3B0BC)
    static let line = pair(0xD5DCE1, 0x3C4650)
    static let carbon = pair(0x4038B8, 0x9C96FF)
    static let onCarbon = pair(0xFFFFFF, 0x15122F)
    static let alert = pair(0xB3264E, 0xFF8FAC)
}

/// Відірваний край чекової стрічки.
struct Torn: Shape {
    var tooth: CGFloat = 7
    func path(in r: CGRect) -> Path {
        let n = max(1, Int(r.width / (tooth * 2))), w = r.width / CGFloat(n)
        var p = Path()
        p.move(to: r.origin)
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - tooth))
        for i in stride(from: n, to: 0, by: -1) {
            p.addLine(to: CGPoint(x: r.minX + (CGFloat(i) - 0.5) * w, y: r.maxY))
            p.addLine(to: CGPoint(x: r.minX + CGFloat(i - 1) * w, y: r.maxY - tooth))
        }
        p.closeSubpath()
        return p
    }
}

struct Solid: ButtonStyle {
    @Environment(\.isEnabled) var on
    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.onCarbon)
            .frame(maxWidth: .infinity).frame(height: 36)
            .background(Color.carbon.opacity(!on ? 0.35 : c.isPressed ? 0.8 : 1), in: RoundedRectangle(cornerRadius: 7))
            .contentShape(Rectangle())
    }
}
struct Quiet: ButtonStyle {
    var fill = Color.sheet
    @Environment(\.isEnabled) var on
    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(.system(size: 13, weight: .medium)).foregroundStyle(Color.ink)
            .padding(.horizontal, 12).frame(height: 30)
            .background(fill.opacity(c.isPressed ? 0.6 : 1), in: RoundedRectangle(cornerRadius: 7))
            .contentShape(Rectangle()).opacity(on ? 1 : 0.4)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func application(_ application: NSApplication, open urls: [URL]) { Task { @MainActor in Store.shared.add(urls) } }
    func applicationDidFinishLaunching(_ n: Notification) { Updates.shared.check(quiet: true) }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

#if !UITEST
@main
#endif
struct ChekyApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject private var store = Store.shared

    var body: some Scene {
        Window("Чеки", id: "main") {
            Root().environmentObject(store).frame(minWidth: 940, minHeight: 600)
        }
        .defaultSize(width: 1160, height: 760)
        .commands {
            CommandGroup(after: .appInfo) { Button("Перевірити оновлення…") { Updates.shared.check(quiet: false) } }
            CommandGroup(replacing: .newItem) {
                Button("Додати фото…") { store.openPanel() }.keyboardShortcut("o")
            }
            CommandGroup(replacing: .saveItem) {
                Button("Зберегти всі PDF") { store.save(store.unsaved) }.keyboardShortcut("s").disabled(store.unsaved.isEmpty)
                Button("Змінити папку для PDF…") { store.chooseFolder() }
            }
            CommandMenu("Чек") {
                Button("Копіювати постачальника") { if let i = store.selected { store.copy(i.supplier, as: "supplier") } }.keyboardShortcut("c", modifiers: [.command, .shift])
                Button("Копіювати рядок для звіту") { if let i = store.selected { store.copyReport([i], as: "row") } }.keyboardShortcut("d").disabled(store.selected?.date == nil)
                Button("Копіювати всі рядки для звіту") { store.copyReport(store.reportItems, as: "all") }.keyboardShortcut("d", modifiers: [.command, .shift]).disabled(store.reportItems.isEmpty)
                Divider()
                Button("Поправити обрізку") { store.editingCrop = true }.keyboardShortcut("e").disabled(store.selected?.phase != .ready)
                Button("Повернути") { if let i = store.selection { store.rotate(i) } }.keyboardShortcut("r").disabled(store.selected?.part.scan == nil)
                Divider()
                Button("Приєднати до попереднього") { if let i = store.selection { store.join(i) } }.keyboardShortcut("j").disabled(!(store.selection.map(store.canJoin) ?? false))
                Button("Розділити сторінки на окремі чеки") { if let i = store.selection { store.split(i) } }.disabled((store.selected?.parts.count ?? 0) < 2)
                Divider()
                Button("Прибрати зі списку") { if let i = store.selection { store.remove(i) } }.keyboardShortcut(.delete)
                Button("Прибрати збережені") { store.clearSaved() }
                Divider()
                Button("Забути навчене…") { store.forget() }
            }
        }
    }
}

struct Root: View {
    @EnvironmentObject var store: Store
    @Local private var hovering = false

    var body: some View {
        VStack(spacing: 0) {
            UpdateBanner()
            if store.items.isEmpty { Empty(hovering: hovering) }
            else {
                HStack(spacing: 0) {
                    Sidebar().frame(width: 250)
                    Stage().frame(maxWidth: .infinity, maxHeight: .infinity)
                    if let it = store.selected { Details(item: it).id(it.id).frame(width: 290) }
                }
            }
        }
        .background(Color.desk)
        .foregroundStyle(Color.ink)
        .tint(.carbon)
        .overlay {
            if hovering && !store.items.isEmpty {
                RoundedRectangle(cornerRadius: 10).strokeBorder(Color.carbon, lineWidth: 4).padding(4).allowsHitTesting(false)
            }
        }
        .onDrop(of: [.fileURL, .image, .pdf], isTargeted: $hovering) { drop($0) }
    }

    private func drop(_ providers: [NSItemProvider]) -> Bool {
        for p in providers {
            if p.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                _ = p.loadObject(ofClass: URL.self) { u, _ in if let u { DispatchQueue.main.async { store.add([u]) } } }
            } else if let type = [UTType.pdf, .image].first(where: { p.hasItemConformingToTypeIdentifier($0.identifier) }) {
                // Перетягнули з програми «Фото» чи браузера: файл тимчасовий, робимо копію.
                p.loadFileRepresentation(forTypeIdentifier: type.identifier) { u, _ in
                    guard let u else { return }
                    let copy = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension(u.pathExtension)
                    if (try? FileManager.default.copyItem(at: u, to: copy)) != nil { DispatchQueue.main.async { store.add([copy]) } }
                }
            }
        }
        return true
    }
}

struct Empty: View {
    @EnvironmentObject var store: Store
    var hovering: Bool
    var body: some View {
        VStack(spacing: 0) {
            // Щілина принтера, з якої виїжджає чек.
            Capsule().fill(Color.pair(0x1C2733, 0x0C1014)).frame(width: 350, height: 10).zIndex(1)
            VStack(spacing: 14) {
                Text("Киньте сюди\nфото чеків").font(.system(size: 38, weight: .heavy).width(.condensed)).foregroundStyle(Color.pair(0x1C2733, 0x1C2733)).multilineTextAlignment(.center)
                Text("Програма обріже кожен чек, знайде дату\nй постачальника та збереже окремий PDF.")
                    .font(.system(size: 13)).foregroundStyle(Color.pair(0x566472, 0x566472)).multilineTextAlignment(.center).lineSpacing(3)
                Button("Вибрати фото") { store.openPanel() }.buttonStyle(Solid()).environment(\.colorScheme, .light).frame(width: 180).padding(.top, 8)
                Text("JPG, HEIC, PNG або PDF").font(.system(size: 12)).foregroundStyle(Color.pair(0x566472, 0x566472))
            }
            .padding(.top, hovering ? 74 : 46).padding(.bottom, 54).frame(width: 316)
            .background(Color.pair(0xF6F8F9, 0xF6F8F9), in: Torn()).compositingGroup().offset(y: -5)
            .shadow(color: .black.opacity(0.16), radius: 14, y: 10)
            .animation(.snappy(duration: 0.25), value: hovering)
            if store.warmingUp {
                HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Готую розпізнавання. Перший запуск може тривати до двох хвилин.") }
                    .font(.system(size: 12)).foregroundStyle(Color.soft).padding(.top, 26)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct Sidebar: View {
    @EnvironmentObject var store: Store
    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 2) { ForEach(store.items) { Row(item: $0).id($0.id) } }.padding(8)
                }
                .onChange(of: store.selection) { _, id in if let id { proxy.scrollTo(id) } }
            }
            Divider().overlay(Color.line)
            VStack(alignment: .leading, spacing: 10) {
                if store.pending > 0 {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text(store.warmingUp ? "Готую розпізнавання, до двох хвилин" : "Обробляю, лишилося \(store.pending)")
                    }.font(.system(size: 12)).foregroundStyle(Color.soft)
                } else if let n = store.notice {
                    Text(n).font(.system(size: 12)).foregroundStyle(Color.ink).fixedSize(horizontal: false, vertical: true)
                }
                Button(store.unsaved.isEmpty ? "Усе збережено" : "Зберегти всі PDF (\(store.unsaved.count))") { store.save(store.unsaved) }
                    .buttonStyle(Solid()).disabled(store.unsaved.isEmpty)
                Button { store.openPanel() } label: { Label("Додати фото", systemImage: "plus").frame(maxWidth: .infinity) }.buttonStyle(Quiet(fill: .desk))
                Divider().overlay(Color.line)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Папка для PDF").font(.system(size: 12)).foregroundStyle(Color.soft)
                    if let f = store.folder {
                        Button { NSWorkspace.shared.open(f) } label: { Label(f.lastPathComponent, systemImage: "folder").lineLimit(1).truncationMode(.middle) }
                            .buttonStyle(.plain).font(.system(size: 13, weight: .medium)).help("Відкрити: \(f.path)")
                    }
                    Button { store.chooseFolder() } label: { Text(store.folder == nil ? "Вибрати папку" : "Змінити папку").frame(maxWidth: .infinity) }
                        .buttonStyle(Quiet(fill: .desk))
                }
            }.padding(14)
        }
        .background(Color.sheet)
    }
}

struct Row: View {
    @EnvironmentObject var store: Store
    let item: Item
    var body: some View {
        let on = store.selection == item.id
        Button { store.editingCrop = false; store.selection = item.id } label: {
            HStack(spacing: 11) {
                ZStack {
                    Rectangle().fill(Color.desk)
                    if let p = item.parts[0].scan?.preview { Image(nsImage: p).resizable().scaledToFill().frame(width: 34, height: 48, alignment: .top) }
                }.frame(width: 34, height: 48).clipped()
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.system(size: 13, weight: .medium)).lineLimit(1)
                    status.font(.system(size: 12)).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(7).background(on ? Color.carbon.opacity(0.14) : .clear, in: RoundedRectangle(cornerRadius: 7)).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("Копіювати постачальника") { store.copy(item.supplier, as: "supplier") }
            Button("Ще один чек із цього фото") { store.addAnother(from: item.id) }
            if store.canJoin(item.id) { Button("Приєднати до попереднього") { store.join(item.id) } }
            if item.parts.count > 1 { Button("Розділити сторінки на окремі чеки") { store.split(item.id) } }
            Divider()
            Button("Прибрати зі списку") { store.remove(item.id) }
        }
    }
    private var title: String { item.supplier.isEmpty ? (item.phase == .ready ? "Без постачальника" : item.url.lastPathComponent) : item.supplier }
    @ViewBuilder private var status: some View {
        switch item.phase {
        case .waiting: Text("Розпізнаю").foregroundStyle(Color.soft)
        case .failed: Text("Не відкрився").foregroundStyle(Color.alert)
        case .ready:
            if item.needsDate { Text("Впишіть дату").foregroundStyle(Color.alert) }
            else if item.checkDate { Text("\(item.dateText), перевірте").foregroundStyle(Color.alert) }
            else if item.savedURL != nil { HStack(spacing: 4) { Text(item.dateText); Image(systemName: "checkmark") }.foregroundStyle(Color.carbon) }
            else { Text(item.dateText).foregroundStyle(Color.soft) }
        }
    }
}

struct Stage: View {
    @EnvironmentObject var store: Store
    var body: some View {
        if let it = store.selected {
            if store.editingCrop { CropEditor(item: it).id(it.part.id) }
            else {
                VStack(spacing: 14) {
                    switch it.phase {
                    case .waiting: Spacer(); ProgressView(); Spacer()
                    case .failed(let m): Spacer(); Text(m).foregroundStyle(Color.alert); Spacer()
                    case .ready:
                        if let s = it.part.scan {
                            Image(nsImage: s.preview).resizable().interpolation(.high).scaledToFit()
                                .shadow(color: .black.opacity(0.22), radius: 12, y: 8)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        } else { Spacer(); Text("Позначте чек на фото").foregroundStyle(Color.soft); Spacer() }
                        HStack(spacing: 8) {
                            if it.parts.count > 1 {
                                Button { store.update(it.id) { $0.at -= 1 } } label: { Image(systemName: "chevron.left") }.disabled(it.at == 0).help("Попередня сторінка")
                                Text("Сторінка \(it.at + 1) з \(it.parts.count)").font(.system(size: 13, weight: .medium)).monospacedDigit()
                                Button { store.update(it.id) { $0.at += 1 } } label: { Image(systemName: "chevron.right") }.disabled(it.at == it.parts.count - 1).help("Наступна сторінка").padding(.trailing, 12)
                            }
                            Button { store.editingCrop = true } label: { Label("Поправити обрізку", systemImage: "crop") }
                            Button { store.rotate(it.id) } label: { Label("Повернути", systemImage: "rotate.right") }.disabled(it.part.scan == nil)
                        }.buttonStyle(Quiet())
                    }
                }.padding(22)
            }
        }
    }
}

/// Ручна обрізка: кути рухають одну точку, середини сторін — цілий край.
struct CropEditor: View {
    @EnvironmentObject var store: Store
    let item: Item
    @Local private var quad: Quad
    @Local private var start: Quad?
    @Local private var image: CGImage?
    @Local private var focus: CGPoint?

    init(item: Item) { self.item = item; _quad = Local(initialValue: item.part.quad) }

    var body: some View {
        VStack(spacing: 14) {
            GeometryReader { g in
                if let image {
                    let k = min(g.size.width / CGFloat(image.width), g.size.height / CGFloat(image.height))
                    let size = CGSize(width: CGFloat(image.width) * k, height: CGFloat(image.height) * k)
                    ZStack(alignment: .topLeading) {
                        Image(decorative: image, scale: 1).resizable().frame(width: size.width, height: size.height)
                        Path { p in p.addRect(CGRect(origin: .zero, size: size)); p.addPath(outline(size)) }
                            .fill(Color.black.opacity(0.5), style: FillStyle(eoFill: true))
                        outline(size).stroke(Color(red: 0.61, green: 0.59, blue: 1), lineWidth: 2)
                        ForEach(0..<4, id: \.self) { i in
                            knob(CGSize(width: 14, height: 14), at: mid(i, size)).gesture(drag([i, (i + 1) % 4], size))
                        }
                        ForEach(0..<4, id: \.self) { i in
                            knob(CGSize(width: 20, height: 20), at: place(quad.points[i], size)).gesture(drag([i], size))
                        }
                        if let focus { Loupe(image: image, point: focus, size: size).position(loupeSpot(size)) }
                    }
                    .frame(width: size.width, height: size.height)
                    .coordinateSpace(name: "photo")
                    .frame(width: g.size.width, height: g.size.height)
                } else { ProgressView().frame(width: g.size.width, height: g.size.height) }
            }
            HStack(spacing: 8) {
                Button("Скасувати") { store.editingCrop = false }.keyboardShortcut(.cancelAction).buttonStyle(Quiet())
                Button("Усе фото") { quad = .full }.buttonStyle(Quiet())
                Button("Обрізати") { store.applyCrop(item.id, quad) }.keyboardShortcut(.defaultAction).buttonStyle(Solid()).frame(width: 130)
            }
        }
        .padding(22)
        .task {
            let (url, page) = (item.part.url, item.part.page)
            image = await Task.detached { try? Imaging.load(url, page: page, maxPixel: 2600) }.value
        }
    }

    private func place(_ p: CGPoint, _ s: CGSize) -> CGPoint { CGPoint(x: p.x * s.width, y: (1 - p.y) * s.height) }
    private func mid(_ i: Int, _ s: CGSize) -> CGPoint {
        let a = place(quad.points[i], s), b = place(quad.points[(i + 1) % 4], s)
        return CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
    }
    private func outline(_ s: CGSize) -> Path { Path { p in p.addLines(quad.points.map { place($0, s) }); p.closeSubpath() } }
    private func knob(_ s: CGSize, at p: CGPoint) -> some View {
        Circle().fill(.white).overlay(Circle().strokeBorder(Color(red: 0.25, green: 0.22, blue: 0.72), lineWidth: 3))
            .frame(width: s.width, height: s.height).padding(8).contentShape(Rectangle()).position(p)
    }
    private func drag(_ corners: [Int], _ s: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named("photo"))
            .onChanged { v in
                let from = start ?? quad
                start = from
                let dx = v.translation.width / s.width, dy = -v.translation.height / s.height
                var p = from.points
                for c in corners { p[c] = CGPoint(x: min(1, max(0, p[c].x + dx)), y: min(1, max(0, p[c].y + dy))) }
                var next = quad
                next.points = p
                if Self.convex(p) { quad = next }
                focus = corners.count == 1 ? quad.points[corners[0]] : nil
            }
            .onEnded { _ in start = nil; focus = nil }
    }
    /// Не даємо вивернути рамку навиворіт.
    private static func convex(_ p: [CGPoint]) -> Bool {
        (0..<4).allSatisfy { i in
            let a = p[i], b = p[(i + 1) % 4], c = p[(i + 2) % 4]
            return (b.x - a.x) * (c.y - b.y) - (b.y - a.y) * (c.x - b.x) < -0.0002
        }
    }
    private func loupeSpot(_ s: CGSize) -> CGPoint {
        guard let focus else { return .zero }
        let p = place(focus, s)
        return CGPoint(x: p.x < s.width / 2 ? p.x + 95 : p.x - 95, y: min(max(p.y, 65), s.height - 65))
    }
}

struct Loupe: View {
    let image: CGImage, point: CGPoint, size: CGSize
    var body: some View {
        let z: CGFloat = 3, d: CGFloat = 120
        Image(decorative: image, scale: 1).resizable().frame(width: size.width * z, height: size.height * z)
            .offset(x: (0.5 - point.x) * size.width * z, y: (point.y - 0.5) * size.height * z)
            .frame(width: d, height: d).background(.black).clipShape(Circle())
            .overlay { Path { p in p.move(to: .init(x: d / 2, y: d / 2 - 12)); p.addLine(to: .init(x: d / 2, y: d / 2 + 12)); p.move(to: .init(x: d / 2 - 12, y: d / 2)); p.addLine(to: .init(x: d / 2 + 12, y: d / 2)) }.stroke(Color(red: 0.25, green: 0.22, blue: 0.72), lineWidth: 2) }
            .overlay(Circle().strokeBorder(.white, lineWidth: 3)).allowsHitTesting(false)
    }
}

/// Що вже знає локальний ШІ і скільки це займає.
struct Memory: View {
    @EnvironmentObject var store: Store
    var body: some View {
        let l = store.learned
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Локальний ШІ").font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.ink)
                Spacer()
                Text(store.learnedSize).font(.system(size: 12, weight: .semibold)).monospacedDigit().foregroundStyle(Color.ink)
                    .help("Стільки місця на цьому Mac займає навчене. Сама модель розпізнавання вбудована в macOS.")
            }
            Text("Уже знає компаній: \(store.builtIn.shops)." + (l.receipts == 0
                 ? " Далі вчиться на твоїх чеках." : " Від тебе вивчив чеків: \(l.receipts), магазинів: \(l.shops), обрізок: \(l.crops)."))
                .font(.system(size: 12)).foregroundStyle(Color.soft).fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct UpdateBanner: View {
    @ObservedObject var updates = Updates.shared
    var body: some View {
        switch updates.state {
        case .none: EmptyView()
        case .available(let v): bar("Вийшла версія \(v)") { Button("Оновити") { updates.install() } }
        case .installing: bar("Завантажую оновлення") { ProgressView().controlSize(.small) }
        case .failed(let m): bar(m) { Button("Ще раз") { updates.install() } }
        }
    }
    private func bar<V: View>(_ t: String, @ViewBuilder _ action: () -> V) -> some View {
        HStack(spacing: 14) { Text(t).font(.system(size: 13, weight: .medium)); action().buttonStyle(Quiet()) }
            .foregroundStyle(Color.onCarbon).frame(maxWidth: .infinity).padding(.vertical, 8).background(Color.carbon)
    }
}

struct Details: View {
    @EnvironmentObject var store: Store
    let item: Item
    @Local private var calendarOpen = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if item.phase == .ready { fields } else { Spacer() }
            Spacer(minLength: 16)
            Memory()
        }
        .padding(20).frame(maxHeight: .infinity, alignment: .top).background(Color.sheet)
    }

    @ViewBuilder private var fields: some View {
        // Дата — головне: саме так називатиметься файл.
        label("Дата, місяць/день/рік")
        HStack(spacing: 6) {
            TextField("MM/DD/YY", text: Binding(get: { item.dateText }, set: { v in
                guard v != item.dateText else { return }
                store.update(item.id) { $0.dateText = v; $0.dateEdited = true; $0.savedURL = nil }
            }))
            .textFieldStyle(.plain).font(.system(size: 36, weight: .heavy).width(.condensed).monospacedDigit())
            .foregroundStyle(item.date == nil ? Color.alert : Color.ink)
            copyIcon("date", item.date == nil ? "" : item.dateText, "Копіювати дату")
            Button { calendarOpen = true } label: { Image(systemName: "calendar").font(.system(size: 17)).frame(width: 30, height: 30).contentShape(Rectangle()) }
                .buttonStyle(.plain).foregroundStyle(Color.carbon).help("Вибрати в календарі")
                .popover(isPresented: $calendarOpen) {
                    DatePicker("", selection: Binding(get: { item.date ?? Date() }, set: { d in
                        store.update(item.id) { $0.dateText = Naming.screen.string(from: d); $0.dateEdited = true; $0.savedURL = nil }
                        calendarOpen = false
                    }), displayedComponents: .date).datePickerStyle(.graphical).labelsHidden().padding(12)
                }
        }
        if item.needsDate { hint(item.dateText.isEmpty ? "На чеку не видно дати. Впишіть її або виберіть у календарі." : "Формат: 12/23/26") }
        else if item.checkDate { hint("Місяць і день можна прочитати двома способами. Звірте з чеком.") }

        label("Постачальник").padding(.top, 18)
        HStack(alignment: .top, spacing: 6) {
            TextField("Назва", text: Binding(get: { item.supplier }, set: { typed in
                let v = Latin.letters(typed)
                guard v != item.supplier else { return }
                store.update(item.id) { $0.supplier = v; $0.supplierEdited = true; $0.savedURL = nil }
            }), axis: .vertical)
            .textFieldStyle(.plain).font(.system(size: 17, weight: .semibold)).lineLimit(1...4)
            copyIcon("supplier", item.supplier, "Копіювати постачальника")
            let c = item.reading.candidates
            if c.count > 1 {
                Menu {
                    ForEach(c, id: \.self) { n in
                        Button(n) { store.update(item.id) { $0.supplier = n; $0.supplierEdited = true; $0.savedURL = nil } }
                    }
                } label: { Image(systemName: "chevron.up.chevron.down") }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("Інші назви з цього чека")
            }
        }

        label("Сума, грн").padding(.top, 18)
        HStack(spacing: 6) {
            TextField("0.00", text: Binding(get: { item.amount }, set: { typed in
                let v = typed.replacingOccurrences(of: ",", with: ".")
                guard v != item.amount else { return }
                store.update(item.id) { $0.amount = v; $0.amountEdited = true }
            })).textFieldStyle(.plain).font(.system(size: 17, weight: .semibold).monospacedDigit())
            copyIcon("amount", item.amount, "Копіювати суму")
        }
        if item.checkAmount { hint("На чеку є різні суми. Звірте з чеком.") }

        label("Призначення для звіту").padding(.top, 18)
        HStack(alignment: .top, spacing: 6) {
            TextField("Наприклад, club supplies", text: Binding(get: { item.purpose }, set: { v in
                guard v != item.purpose else { return }
                store.update(item.id) { $0.purpose = v; $0.purposeEdited = true }
            }), axis: .vertical).textFieldStyle(.plain).font(.system(size: 14, weight: .medium)).lineLimit(1...3)
            copyIcon("purpose", item.purpose, "Копіювати призначення")
        }

        Button { store.copyReport([item], as: "row") } label: {
            Label(store.copied == "row" ? "Скопійовано" : "Копіювати для звіту", systemImage: store.copied == "row" ? "checkmark" : "tablecells")
        }
        .buttonStyle(Solid()).disabled(item.date == nil).padding(.top, 18).help("Дата, постачальник, призначення, Y: одразу на чотири колонки таблиці")
        if store.reportItems.count > 1 {
            Button(store.copied == "all" ? "Скопійовано" : "Копіювати всі чеки (\(store.reportItems.count))") { store.copyReport(store.reportItems, as: "all") }
                .buttonStyle(.plain).font(.system(size: 13, weight: .medium)).foregroundStyle(Color.carbon).padding(.top, 8)
        }

        label("Файл").padding(.top, 18)
        if let u = item.savedURL {
            Text(Naming.shown(u)).font(.system(size: 14, weight: .medium)).textSelection(.enabled)
            Button("Показати у Finder") { NSWorkspace.shared.activateFileViewerSelecting([u]) }.buttonStyle(.plain).font(.system(size: 13, weight: .medium)).foregroundStyle(Color.carbon).padding(.top, 4)
        } else {
            Text(item.date.map { Naming.title($0, item.supplier) + ".pdf" } ?? "Спершу потрібна дата").font(.system(size: 14, weight: .medium)).fixedSize(horizontal: false, vertical: true)
            Button("Зберегти лише цей") { store.save([item]) }.buttonStyle(.plain).font(.system(size: 13, weight: .medium)).foregroundStyle(Color.carbon).disabled(item.date == nil || item.scans.isEmpty).padding(.top, 4)
        }
    }
    private func copyIcon(_ what: String, _ text: String, _ help: String) -> some View {
        Button { store.copy(text, as: what) } label: {
            Image(systemName: store.copied == what ? "checkmark" : "doc.on.doc").font(.system(size: 14)).frame(width: 26, height: 24).contentShape(Rectangle())
        }.buttonStyle(.plain).foregroundStyle(Color.carbon).disabled(text.isEmpty).help(help).accessibilityLabel(help)
    }
    private func label(_ s: String) -> some View { Text(s).font(.system(size: 12)).foregroundStyle(Color.soft).padding(.bottom, 5) }
    private func hint(_ s: String) -> some View { Text(s).font(.system(size: 12)).foregroundStyle(Color.alert).padding(.top, 4).fixedSize(horizontal: false, vertical: true) }
}
