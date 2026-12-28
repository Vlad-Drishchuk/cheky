import SwiftUI
import UniformTypeIdentifiers

/// У новому SDK @State — макрос, для якого потрібен Xcode. Псевдонім бере звичайну обгортку і збирається без нього.
typealias Local<V> = SwiftUI.State<V>

// Кольори: світле тло, чорна панель зліва, соковиті картки з фігурами й чорні «пігулки». Тема завжди світла.
extension Color {
    static func one(_ v: UInt32) -> Color { Color(.sRGB, red: Double(v >> 16 & 255) / 255, green: Double(v >> 8 & 255) / 255, blue: Double(v & 255) / 255) }
    static let desk = one(0xF1F0F3)
    static let sheet = Color.white
    static let ink = one(0x0B0A0D)
    static let soft = one(0x66646E)
    static let line = one(0xD2D0D8)
    static let night = ink
    static let carbon = one(0x8A2C86)
    static let alert = one(0xB3264E)
    static let sun = one(0xF9D044)
    static let pink = one(0xEDB4E6)
    static let olive = one(0xA9BF45)
    static let sky = one(0xA9CBF7)
    static let lilac = one(0xCBBEF5)
    static let mango = one(0xFFBE5C)
    static let rose = one(0xFF9FB2)
}
extension Font {
    /// Exo 2 — заголовки й великі цифри, Ubuntu — решта тексту. Файли лежать у Fonts і вбудовані в програму.
    static func wide(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> Font { .custom(weight == .bold ? "Exo2-Bold" : "Exo2-SemiBold", fixedSize: size) }
    static func ui(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .custom(weight == .regular ? "Ubuntu-Regular" : weight == .medium ? "Ubuntu-Medium" : "Ubuntu-Bold", fixedSize: size)
    }
}
extension View {
    func card(_ c: Color, _ pad: CGFloat = 16) -> some View { padding(pad).background(c, in: RoundedRectangle(cornerRadius: 18, style: .continuous)) }
    /// Картка з великою фігурою, що виглядає з кута.
    func card<S: Shape>(_ c: Color, _ pad: CGFloat = 16, _ shape: S, _ size: CGFloat, x: CGFloat = 0, y: CGFloat = 0) -> some View {
        padding(pad).background {
            c.overlay(alignment: .bottomTrailing) { shape.fill(Color.black.opacity(0.09)).frame(width: size, height: size).offset(x: x, y: y) }
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
    }
}

/// Зірка з гострими чи м'якими променями.
struct Burst: Shape {
    var rays = 8, depth: CGFloat = 0.62
    func path(in r: CGRect) -> Path {
        let c = CGPoint(x: r.midX, y: r.midY), big = min(r.width, r.height) / 2
        return Path { p in
            for i in 0..<(rays * 2) {
                let a = CGFloat(i) * .pi / CGFloat(rays) - .pi / 2, d = i % 2 == 0 ? big : big * depth
                let q = CGPoint(x: c.x + cos(a) * d, y: c.y + sin(a) * d)
                if i == 0 { p.move(to: q) } else { p.addLine(to: q) }
            }
            p.closeSubpath()
        }
    }
}
/// Чотири пелюстки навхрест.
struct Clover: Shape {
    func path(in r: CGRect) -> Path {
        let w = r.width * 0.36, bar = CGRect(x: r.midX - w / 2, y: r.minY, width: w, height: r.height)
        var p = Path()
        for a in [CGFloat.pi / 4, -.pi / 4] {
            p.addPath(Path(roundedRect: bar, cornerRadius: w * 0.3), transform: CGAffineTransform(translationX: r.midX, y: r.midY).rotated(by: a).translatedBy(x: -r.midX, y: -r.midY))
        }
        return p
    }
}
struct Wedge: Shape {
    func path(in r: CGRect) -> Path { Path { p in p.addLines([CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.midX, y: r.maxY)]); p.closeSubpath() } }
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

/// Головна дія: чорна «пігулка».
struct Solid: ButtonStyle {
    var fill = Color.ink, text = Color.desk
    @Environment(\.isEnabled) var on
    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(.ui(13, .semibold)).foregroundStyle(text)
            .frame(maxWidth: .infinity).frame(height: 42)
            .background(fill.opacity(!on ? 0.35 : c.isPressed ? 0.8 : 1), in: Capsule())
            .contentShape(Capsule())
    }
}
struct Quiet: ButtonStyle {
    @Environment(\.isEnabled) var on
    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(.ui(13, .medium)).foregroundStyle(Color.ink)
            .padding(.horizontal, 14).frame(height: 34)
            .background(Color.sheet.opacity(c.isPressed ? 0.6 : 1), in: Capsule())
            .overlay(Capsule().strokeBorder(Color.line))
            .contentShape(Capsule()).opacity(on ? 1 : 0.4)
    }
}
/// Кнопка в чорній смузі під чеком.
struct Dock: ButtonStyle {
    var main = false
    @Environment(\.isEnabled) var on
    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(.ui(13, .medium)).foregroundStyle(main ? Color.night : .white)
            .padding(.horizontal, 16).frame(height: 40)
            .background(main ? Color.white : Color.white.opacity(c.isPressed ? 0.15 : 0), in: Capsule())
            .contentShape(Capsule()).opacity(on ? 1 : 0.4)
    }
}
/// Кругла кнопка на кольоровій картці.
struct Round: ButtonStyle {
    @Environment(\.isEnabled) var on
    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.night).frame(width: 28, height: 28)
            .background(Color.white.opacity(c.isPressed ? 0.75 : 0.42), in: Circle()).contentShape(Circle()).opacity(on ? 1 : 0.45)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func application(_ application: NSApplication, open urls: [URL]) { Task { @MainActor in Store.shared.add(urls) } }
    func applicationDidFinishLaunching(_ n: Notification) { NSApp.appearance = NSAppearance(named: .aqua); Updates.shared.check(quiet: true) }
    func applicationWillTerminate(_ n: Notification) { Store.shared.quitting() }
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
            Root().environmentObject(store).frame(minWidth: 1080, minHeight: 680)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1300, height: 820)
        .commands {
            CommandGroup(after: .appInfo) { Button("Перевірити оновлення…") { Updates.shared.check(quiet: false) }; ShareToggle(); TeachToggle(); CountToggle() }
            CommandGroup(replacing: .newItem) {
                Button("Додати фото…") { store.openPanel() }.keyboardShortcut("o")
            }
            CommandGroup(replacing: .saveItem) {
                Button("Зберегти всі PDF…") { store.askWhere() }.keyboardShortcut("s").disabled(store.unsaved.isEmpty)
                Button("Папка для PDF…") { store.chooseFolder() }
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
                Button("Очистити весь список…") { store.askClear() }.keyboardShortcut(.delete, modifiers: [.command, .shift]).disabled(store.items.isEmpty)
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
            HStack(spacing: 0) {
                Rail().frame(width: 208)
                if store.items.isEmpty { Empty(hovering: hovering) }
                else {
                    Sidebar().frame(width: 262)
                    Stage().frame(maxWidth: .infinity, maxHeight: .infinity)
                    if let it = store.selected { Details(item: it).id(it.id).frame(width: 322) }
                }
            }
        }
        .font(.ui(13))
        .background(Color.desk)
        .foregroundStyle(Color.ink)
        .tint(.carbon)
        .preferredColorScheme(.light)
        .overlay {
            if hovering && !store.items.isEmpty {
                RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Color.sun, lineWidth: 5).padding(6).allowsHitTesting(false)
            }
        }
        .onDrop(of: [.fileURL, .image, .pdf], isTargeted: $hovering) { drop($0) }
        .sheet(isPresented: $store.asking, onDismiss: { store.answered() }) { AskShare { store.asking = false } }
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
        VStack(spacing: 14) {
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Киньте сюди\nфото чеків").font(.wide(36, .bold)).lineSpacing(2).fixedSize()
                    Text("JPG, HEIC, PNG або PDF").font(.ui(14)).padding(.top, 10)
                    Button("Вибрати фото") { store.openPanel() }.buttonStyle(Solid(fill: .night, text: .white)).frame(width: 170).padding(.top, 26)
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(Color.night).padding(30).frame(height: 270)
            .background(Color.pink, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            .overlay(alignment: .trailing) { Shapes(lifted: hovering).frame(width: 270, height: 320).offset(x: -14, y: -16) }
            HStack(spacing: 14) {
                step("crop", "Обріже", "кожен чек окремо", .sun)
                step("text.viewfinder", "Прочитає", "дату, магазин, суму", .sky)
                step("doc.fill", "Збереже", "PDF із датою в назві", .olive)
            }
            if store.warmingUp {
                HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Готую розпізнавання. Перший запуск може тривати до двох хвилин.") }
                    .font(.ui(12)).foregroundStyle(Color.soft).padding(.top, 8)
            }
        }
        .frame(maxWidth: 700).padding(.horizontal, 28).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    private func step(_ icon: String, _ title: String, _ text: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Image(systemName: icon).font(.system(size: 15, weight: .semibold)).frame(width: 34, height: 34).background(Color.white.opacity(0.42), in: Circle()).padding(.bottom, 12)
            Text(title).font(.wide(17))
            Text(text).font(.ui(13))
        }
        .foregroundStyle(Color.night).frame(maxWidth: .infinity, alignment: .leading).card(color, 18)
    }
}

/// Об'ємна композиція: рулон чекової стрічки, кільце й кулі.
struct Shapes: View {
    var lifted: Bool
    private func shade(_ l: UInt32, _ d: UInt32) -> LinearGradient { LinearGradient(colors: [.one(l), .one(d)], startPoint: .topLeading, endPoint: .bottomTrailing) }
    private func ball(_ l: UInt32, _ m: UInt32, _ d: UInt32, _ s: CGFloat) -> some View {
        Circle().fill(RadialGradient(colors: [.one(l), .one(m), .one(d)], center: .init(x: 0.34, y: 0.28), startRadius: 0, endRadius: s * 0.8)).frame(width: s, height: s)
    }
    var body: some View {
        ZStack {
            Ellipse().fill(Color.one(0x4A34A8).opacity(0.45)).frame(width: 220, height: 34).blur(radius: 14).offset(x: 6, y: 126)
            // Чек, що звисає з рулону
            VStack(alignment: .leading, spacing: 9) {
                Capsule().fill(Color.night).frame(width: 62, height: 8)
                ForEach([44, 56, 36], id: \.self) { w in
                    HStack { Capsule().fill(Color.one(0xB9BDCB)).frame(width: CGFloat(w), height: 5); Spacer(); Capsule().fill(Color.one(0xB9BDCB)).frame(width: 16, height: 5) }
                }
                HStack { Spacer(); Capsule().fill(Color.one(0x7B5CF5)).frame(width: 40, height: 9) }
            }
            .padding(.horizontal, 14).padding(.top, 62).padding(.bottom, 26).frame(width: 118)
            .background(LinearGradient(colors: [.one(0xC9C6DA), .white, .white], startPoint: .top, endPoint: .bottom), in: Torn(tooth: 5))
            .shadow(color: .one(0x3A2790).opacity(0.3), radius: 10, x: 4, y: 8)
            .rotationEffect(.degrees(-7)).offset(x: 4, y: 44)
            // Рулон
            ZStack {
                Capsule().fill(shade(0xFFB02E, 0xD96F00)).frame(width: 176, height: 92)
                Ellipse().fill(shade(0xFFC45E, 0xFF9A0F)).frame(width: 66, height: 92).offset(x: -55)
                Ellipse().fill(shade(0xA84F00, 0xE98410)).frame(width: 26, height: 38).offset(x: -55)
            }
            .rotationEffect(.degrees(-16)).shadow(color: .one(0x3A2790).opacity(0.28), radius: 10, y: 8).offset(x: 4, y: lifted ? -92 : -72)
            Circle().strokeBorder(shade(0xFFF36B, 0xE9C400), lineWidth: 19).frame(width: 72, height: 72).shadow(color: .one(0x3A2790).opacity(0.25), radius: 7, y: 6).offset(x: -78, y: lifted ? 62 : 78)
            ball(0xD3E286, 0x9DB43A, 0x66781F, 74).offset(x: 88, y: lifted ? 50 : 72)
            ball(0xE2EEFF, 0xA9CBF7, 0x6A93CC, 40).offset(x: 52, y: 106)
        }
        .animation(.snappy(duration: 0.3), value: lifted).accessibilityHidden(true)
    }
}

/// Чорна панель: усе, що стосується списку, папки й навчання.
struct Rail: View {
    @EnvironmentObject var store: Store
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("чеки").font(.wide(28, .bold)).padding(.leading, 12).padding(.bottom, 18)
            group("Список")
            Button { store.openPanel() } label: { line("Додати фото", "plus", .pink) }
            Button { store.askClear() } label: { line("Очистити список", "trash") }.disabled(store.items.isEmpty).help("Прибрати всі чеки зі списку. Збережені PDF залишаться.")
            Spacer(minLength: 16)
            Memory().padding(.horizontal, 12)
        }
        .buttonStyle(RailButton())
        .foregroundStyle(.white).padding(.horizontal, 8).padding(.top, 46).padding(.bottom, 18)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Color.ink, in: UnevenRoundedRectangle(bottomTrailingRadius: 22, topTrailingRadius: 22, style: .continuous))
        .padding(.trailing, 8).ignoresSafeArea(edges: .top)
    }
    private func group(_ t: String) -> some View { Text(t).font(.ui(12)).foregroundStyle(Color.one(0xA3A0AD)).padding(.leading, 12).padding(.bottom, 4) }
    private func line(_ t: String, _ icon: String, _ c: Color = .white) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon).font(.system(size: 13, weight: .medium)).frame(width: 18)
            Text(t).font(.ui(13, .medium)).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 0)
        }.foregroundStyle(c)
    }
}
/// Віконце кнопки «Зберегти всі»: за місяцями, просто в папку або в одну з підпапок. Клік одразу зберігає.
struct Targets: View {
    @EnvironmentObject var store: Store
    var save: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text("Куди зберегти?").font(.wide(17))
                Spacer()
                Button { if store.newSub() { save() } } label: { Image(systemName: "plus").font(.system(size: 12, weight: .semibold)).frame(width: 24, height: 24).contentShape(Rectangle()) }
                    .buttonStyle(.plain).help("Нова підпапка").accessibilityLabel("Нова підпапка")
            }.padding(.leading, 12).padding(.trailing, 6).padding(.bottom, 6)
            ScrollView {
                VStack(spacing: 2) {
                    row("За місяцями", "calendar", store.byMonth, "Програма сама вибере папку: «Грудень 26», «Січень 27»") { store.saveByMonth() }
                    row("Без підпапки", "tray.and.arrow.down", !store.byMonth && store.sub == nil, "Просто в «\(store.place?.lastPathComponent ?? "")»") { store.save(into: nil) }
                    ForEach(store.subs, id: \.self) { s in
                        let shown = s.replacingOccurrences(of: ":", with: "/")
                        row(shown, "folder", !store.byMonth && store.sub == s, "Усі PDF підуть у «\(shown)»") { store.save(into: s) }
                    }
                }
            }.frame(height: min(CGFloat(store.subs.count + 2) * 36, 330))
            Divider().padding(.vertical, 4)
            Button { if store.chooseFolder() { save() } } label: { label("Інша папка…", "folder.badge.gearshape") }.help("Зараз: \(store.place?.path ?? "")")
        }
        .buttonStyle(RailButton(dark: false))
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in store.findSubs() }
    }
    private func label(_ t: String, _ icon: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon).font(.system(size: 13, weight: .medium)).frame(width: 18)
            Text(t).font(.ui(13, .medium)).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 0)
        }
    }
    private func row(_ t: String, _ icon: String, _ on: Bool, _ help: String, _ go: @escaping () -> Void) -> some View {
        Button { go(); save() } label: { label(t, icon) }
            .background(on ? Color.pink : .clear, in: Capsule())
            .help(help).accessibilityAddTraits(on ? .isSelected : [])
    }
}
struct RailButton: ButtonStyle {
    var dark = true
    @Environment(\.isEnabled) var on
    @Local private var over = false
    func makeBody(configuration c: Configuration) -> some View {
        c.label.padding(.horizontal, 12).frame(height: 34)
            .background((dark ? Color.white : .black).opacity((c.isPressed ? 0.22 : over && on ? 0.12 : 0) * (dark ? 1 : 0.6)), in: Capsule())
            .contentShape(Capsule()).opacity(on ? 1 : 0.4).onHover { over = $0 }
    }
}

struct Sidebar: View {
    @EnvironmentObject var store: Store
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("Чеки").font(.wide(22, .bold))
                Text("\(store.items.count)").font(.ui(13, .medium)).monospacedDigit().foregroundStyle(Color.soft)
            }.padding(.horizontal, 14).padding(.top, 14).padding(.bottom, 4)
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 6) { ForEach(store.items) { Row(item: $0).id($0.id) } }.padding(.horizontal, 6).padding(.vertical, 8)
                }
                .onChange(of: store.selection) { _, id in if let id { proxy.scrollTo(id) } }
            }
            VStack(alignment: .leading, spacing: 10) {
                if store.pending > 0 {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text(store.warmingUp ? "Готую розпізнавання, до двох хвилин" : "Обробляю, лишилося \(store.pending)")
                    }.font(.ui(12)).foregroundStyle(Color.soft)
                } else if let n = store.notice {
                    Text(n).font(.ui(12)).foregroundStyle(Color.ink).fixedSize(horizontal: false, vertical: true)
                }
                Button(store.unsaved.isEmpty ? "Усе збережено" : "Зберегти всі PDF (\(store.unsaved.count))") { store.askWhere() }
                    .buttonStyle(Solid()).disabled(store.unsaved.isEmpty)
                    .popover(isPresented: $store.choosing, arrowEdge: .trailing) {
                        Targets { store.choosing = false; store.save(store.unsaved) }.environmentObject(store)
                            .padding(12).frame(width: 270).foregroundStyle(Color.ink).preferredColorScheme(.light)
                    }
            }.padding(.horizontal, 8).padding(.top, 6).padding(.bottom, 14)
        }
    }
}

struct Row: View {
    @EnvironmentObject var store: Store
    let item: Item
    var body: some View {
        Button { store.editingCrop = false; store.selection = item.id } label: {
            HStack(spacing: 11) {
                ZStack {
                    Rectangle().fill(Color.desk)
                    if let p = item.parts[0].scan?.preview { Image(nsImage: p).resizable().scaledToFill().frame(width: 36, height: 46, alignment: .top) }
                }.frame(width: 36, height: 46).clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                VStack(alignment: .leading, spacing: 5) {
                    Text(title).font(.ui(13, .medium)).lineLimit(1)
                    HStack(spacing: 6) {
                        status.font(.ui(12, .medium)).monospacedDigit().lineLimit(1)
                        if item.savedURL != nil { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).help("Збережено").accessibilityLabel("Збережено") }
                        if store.twin(item) != nil { Text("повтор").font(.ui(12, .medium)).foregroundStyle(Color.alert) }
                    }
                }
                Spacer(minLength: 0)
                if item.phase == .ready, let v = item.reading.verdict, v.level != .good {
                    Image(systemName: v.symbol).font(.system(size: 13, weight: .semibold)).foregroundStyle(v.level == .bad ? Color.alert : Color.ink).help(v.title).accessibilityLabel(v.title)
                }
            }
            .padding(8).padding(.trailing, 6).foregroundStyle(Color.ink)
            .background(on ? Color.pink : Color.sheet.opacity(0.7), in: RoundedRectangle(cornerRadius: 16, style: .continuous)).contentShape(Rectangle())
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
    private var on: Bool { store.selection == item.id }
    @ViewBuilder private var status: some View {
        switch item.phase {
        case .waiting: Text("Розпізнаю").foregroundStyle(Color.soft)
        case .failed: pill("Не відкрився", .rose)
        case .ready:
            if item.needsDate { pill("Впишіть дату", .rose) }
            else if item.checkDate { pill(item.dateText + "?", .mango) }
            else { pill(item.dateText, on ? .white : .sky) }
        }
    }
    private func pill(_ t: String, _ c: Color) -> some View { Text(t).padding(.horizontal, 8).padding(.vertical, 2).background(c, in: Capsule()) }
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
                        HStack(spacing: 2) {
                            Button { store.editingCrop = true } label: { Label("Поправити обрізку", systemImage: "crop") }.buttonStyle(Dock(main: true))
                            Button { store.rotate(it.id) } label: { Label("Повернути", systemImage: "rotate.right") }.disabled(it.part.scan == nil)
                            if it.parts.count > 1 {
                                Button { store.update(it.id) { $0.at -= 1 } } label: { Image(systemName: "chevron.left") }.disabled(it.at == 0).help("Попередня сторінка").accessibilityLabel("Попередня сторінка")
                                Text("\(it.at + 1) з \(it.parts.count)").font(.ui(13, .medium)).monospacedDigit().foregroundStyle(.white).fixedSize()
                                Button { store.update(it.id) { $0.at += 1 } } label: { Image(systemName: "chevron.right") }.disabled(it.at == it.parts.count - 1).help("Наступна сторінка").accessibilityLabel("Наступна сторінка")
                            }
                        }.buttonStyle(Dock()).padding(5).background(Color.ink, in: Capsule())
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
    @Local private var explain = false
    var body: some View {
        let l = store.learned
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Локальний ШІ").font(.ui(12, .semibold))
                Spacer()
                Text(store.learnedSize).font(.ui(12, .semibold)).monospacedDigit()
                    .help("Стільки місця на цьому Mac займає навчене. Сама модель розпізнавання вбудована в macOS.")
            }
            Text("Уже знає компаній: \(store.builtIn.shops)." + (l.receipts == 0
                 ? " Далі вчиться на твоїх чеках." : " Від тебе вивчив чеків: \(l.receipts), магазинів: \(l.shops), обрізок: \(l.crops)."))
                .font(.ui(12)).foregroundStyle(Color.one(0xA3A0AD)).fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 6) { ShareToggle(wide: true); TeachToggle(wide: true) }
                .toggleStyle(.switch).controlSize(.mini).environment(\.colorScheme, .dark).font(.ui(12, .medium)).tint(.pink).padding(.top, 8)
            ShareWaiting()
            Button("Що саме надсилається") { explain = true }.buttonStyle(.plain).font(.ui(12, .medium)).foregroundStyle(Color.pink)
                .popover(isPresented: $explain) { ShareInfo().foregroundStyle(Color.ink) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct ShareToggle: View {
    var wide = false // підпис на всю ширину, щоб перемикачі стояли рівно
    @ObservedObject var share = Share.shared
    var body: some View { Toggle(isOn: $share.isOn) { Text("Допомагати вчити загальну базу").frame(maxWidth: wide ? .infinity : nil, alignment: .leading) } }
}

struct TeachToggle: View {
    var wide = false // підпис на всю ширину, щоб перемикачі стояли рівно
    @ObservedObject var share = Share.shared
    var body: some View { Toggle(isOn: $share.isTeaching) { Text("Допомагати вчити модель").frame(maxWidth: wide ? .infinity : nil, alignment: .leading) } }
}

/// Скільки назв і прикладів ще лежить на цьому Mac.
struct ShareWaiting: View {
    @ObservedObject var share = Share.shared
    var body: some View {
        let n = share.waiting.count + share.lessons.count
        if n > 0 {
            Text("Чекає на відправку: \(n). Надішлеться, коли буде інтернет.")
                .font(.ui(12)).foregroundStyle(Color.soft).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Запитання перед першими фото. Нові галочки порожні, доки людина сама їх не поставить.
struct AskShare: View {
    var done: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Допоможете вчити\nпрограму?").font(.wide(22, .bold)).fixedSize().padding([.horizontal, .top], 18)
            ShareInfo()
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 8) { ShareToggle(); TeachToggle() }.font(.ui(14, .semibold))
                Text("Без інтернету все чекає на цьому Mac. Щоб знати, скільки людей користується програмою, вона раз на день надсилає випадковий номер і свою версію. Змінити це можна в меню «Чеки».")
                    .font(.ui(12)).foregroundStyle(Color.soft).fixedSize(horizontal: false, vertical: true)
                Button("Продовжити", action: done).buttonStyle(Solid()).keyboardShortcut(.defaultAction)
            }.padding([.horizontal, .bottom], 18)
        }
        .frame(width: 356).background(Color.desk).foregroundStyle(Color.ink).tint(.carbon).interactiveDismissDisabled()
    }
}

struct CountToggle: View {
    @ObservedObject var share = Share.shared
    var body: some View { Toggle("Рахувати мене серед користувачів", isOn: $share.isCounted) }
}

extension Verdict {
    var symbol: String { level == .good ? "checkmark.seal.fill" : level == .check ? "exclamationmark.triangle.fill" : "xmark.octagon.fill" }
    var color: Color { level == .good ? .olive : level == .check ? .mango : .rose }
    var answer: String { level == .good ? "Годиться для звіту" : level == .check ? "Перевірте для звіту" : "Не годиться для звіту" }
}

/// Чи прийме бухгалтерія цей документ і чому.
struct VerdictCard: View {
    let verdict: Verdict
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: verdict.symbol).font(.system(size: 18, weight: .semibold)).padding(.top, 1)
            VStack(alignment: .leading, spacing: 3) {
                Text(verdict.answer).font(.wide(15))
                Text(verdict.title + ". " + verdict.why).font(.ui(12)).fixedSize(horizontal: false, vertical: true)
                if let u = verdict.link {
                    Button { NSWorkspace.shared.open(u) } label: { Text("Відкрити чек на сайті податкової").underline() }.buttonStyle(.plain).font(.ui(12, .bold)).padding(.top, 3)
                }
            }
            Spacer(minLength: 0)
        }.foregroundStyle(Color.night).card(verdict.color, 14, Wedge(), 74, x: 10, y: 22).accessibilityElement(children: .contain)
    }
}

/// Такий чек уже додавали.
struct TwinCard: View {
    @EnvironmentObject var store: Store
    let twin: Store.Twin
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "doc.on.doc.fill").font(.system(size: 16, weight: .semibold)).padding(.top, 1)
            VStack(alignment: .leading, spacing: 3) {
                Text("Схоже на повтор").font(.wide(15))
                switch twin {
                case .item(let o):
                    Text("Такий чек уже є у списку.").font(.ui(12))
                    link("Показати той чек") { store.selection = o.id }
                case .file(let u):
                    Text("Уже збережено: \(Naming.shown(u))").font(.ui(12)).fixedSize(horizontal: false, vertical: true)
                    link("Показати у Finder") { NSWorkspace.shared.activateFileViewerSelecting([u]) }
                }
            }
            Spacer(minLength: 0)
        }.foregroundStyle(Color.night).card(.rose, 14).accessibilityElement(children: .contain)
    }
    private func link(_ t: String, _ go: @escaping () -> Void) -> some View { Button(action: go) { Text(t).underline() }.buttonStyle(.plain).font(.ui(12, .bold)).padding(.top, 3) }
}

struct ShareInfo: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Лише знання, без чеків").font(.wide(15))
            Text("**Загальна база.** Коли ви зберігаєте чек від компанії, програма надсилає (і один раз про вже збережені):")
            Text("42435174\nTOV \"Avantazh-7\"\ngas").font(.ui(13, .semibold).monospacedDigit()).foregroundStyle(Color.night).frame(maxWidth: .infinity, alignment: .leading).card(.sky, 12)
            Text("і випадковий номер, щоб один комп'ютер мав один голос. Як і будь-який сайт, сервер Google бачить IP-адресу.")
            Text("**Модель.** Коли ви зберігаєте чек, програма надсилає лише числа про знайдені дати й рамки: яка з них правильна і, наприклад, чи поруч стоїть час. Самої дати й тексту там немає. Випадковий номер щомісяця інший.")
            Text("Ніколи не надсилаються фото, PDF, текст чека, суми, самі дати, призначення своїми словами, картки, банківські квитанції, імена та ФОП.")
            Text("Перевірені знання програма кожного завантажує у фоні під час запуску.").foregroundStyle(Color.soft)
        }
        .font(.ui(13)).fixedSize(horizontal: false, vertical: true).padding(18).frame(minWidth: 320, idealWidth: 320, maxWidth: 356)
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
        HStack(spacing: 14) { Text(t).font(.ui(13, .medium)); action().buttonStyle(Quiet()) }
            .foregroundStyle(Color.night).frame(maxWidth: .infinity).padding(.vertical, 8).background(Color.sun)
    }
}

struct Details: View {
    @EnvironmentObject var store: Store
    let item: Item
    @Local private var calendarOpen = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                if item.phase == .ready { fields }
            }.padding(.vertical, 14).padding(.trailing, 14)
        }.scrollIndicators(.never)
    }

    @ViewBuilder private var fields: some View {
        // Дата — головне: саме так називатиметься файл.
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                label("Дата, місяць/день/рік")
                Button { calendarOpen = true } label: { Image(systemName: "calendar") }.buttonStyle(Round()).help("Вибрати в календарі").accessibilityLabel("Вибрати в календарі")
                    .popover(isPresented: $calendarOpen) {
                        DatePicker("", selection: Binding(get: { item.date ?? Date() }, set: { d in
                            store.update(item.id) { $0.dateText = Naming.screen.string(from: d); $0.dateEdited = true; $0.savedURL = nil }
                            calendarOpen = false
                        }), displayedComponents: .date).datePickerStyle(.graphical).labelsHidden().padding(12)
                    }
                copyIcon("date", item.date == nil ? "" : item.dateText, "Копіювати дату")
            }
            TextField("", text: Binding(get: { item.dateText }, set: { v in
                guard v != item.dateText else { return }
                store.update(item.id) { $0.dateText = v; $0.dateEdited = true; $0.savedURL = nil }
            }), prompt: prompt("MM/DD/YY"))
            .textFieldStyle(.plain).font(.wide(36, .bold).monospacedDigit())
            if item.needsDate { hint(item.dateText.isEmpty ? "На чеку не видно дати. Впишіть її або виберіть у календарі." : "Формат: 12/23/26") }
            else if item.checkDate { hint("Місяць і день можна прочитати двома способами. Звірте з чеком.") }
        }.foregroundStyle(Color.night).card(.sun, 16, Clover(), 112, x: 22, y: 40)

        if let t = store.twin(item) { TwinCard(twin: t) }
        if let v = item.reading.verdict { VerdictCard(verdict: v) }

        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                label("Постачальник")
                let c = item.reading.candidates
                if c.count > 1 {
                    Menu {
                        ForEach(c, id: \.self) { n in
                            Button(n) { store.update(item.id) { $0.supplier = n; $0.supplierEdited = true; $0.savedURL = nil } }
                        }
                    } label: { Image(systemName: "chevron.up.chevron.down") }
                        .menuStyle(.button).buttonStyle(Round()).menuIndicator(.hidden).fixedSize().help("Інші назви з цього чека")
                }
                copyIcon("supplier", item.supplier, "Копіювати постачальника")
            }
            TextField("", text: Binding(get: { item.supplier }, set: { typed in
                let v = Latin.letters(typed)
                guard v != item.supplier else { return }
                store.update(item.id) { $0.supplier = v; $0.supplierEdited = true; $0.savedURL = nil }
            }), prompt: prompt("Назва"), axis: .vertical)
            .textFieldStyle(.plain).font(.wide(17)).lineLimit(1...4)
        }.foregroundStyle(Color.night).card(.pink, 16, Circle(), 110, x: 34, y: 46)

        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) { label("Сума, грн"); copyIcon("amount", item.amount, "Копіювати суму") }
                TextField("", text: Binding(get: { item.amount }, set: { typed in
                    let v = typed.replacingOccurrences(of: ",", with: ".")
                    guard v != item.amount else { return }
                    store.update(item.id) { $0.amount = v; $0.amountEdited = true; $0.savedURL = nil }
                }), prompt: prompt("0.00")).textFieldStyle(.plain).font(.wide(17).monospacedDigit())
                if item.checkAmount { hint("Суми різні. Звірте з чеком.") }
                Spacer(minLength: 0)
            }.foregroundStyle(Color.night).frame(maxWidth: .infinity, maxHeight: .infinity).card(.sky, 14, Burst(), 84, x: 16, y: 26)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) { label("Призначення"); copyIcon("purpose", item.purpose, "Копіювати призначення") }
                HStack(alignment: .top, spacing: 6) {
                TextField("", text: Binding(get: { item.purpose }, set: { v in
                    guard v != item.purpose else { return }
                    store.update(item.id) { $0.purpose = v; $0.purposeEdited = true; $0.savedURL = nil }
                }), prompt: prompt("club supplies"), axis: .vertical).textFieldStyle(.plain).font(.ui(15, .semibold)).lineLimit(1...3).frame(maxWidth: .infinity, alignment: .leading)
                purposes
                }
                Spacer(minLength: 0)
            }.foregroundStyle(Color.night).frame(maxWidth: .infinity, maxHeight: .infinity).card(.lilac, 14)
        }.fixedSize(horizontal: false, vertical: true)

        Button { store.copyReport([item], as: "row") } label: {
            Label(store.copied == "row" ? "Скопійовано" : "Копіювати для звіту", systemImage: store.copied == "row" ? "checkmark" : "tablecells")
        }
        .buttonStyle(Solid()).disabled(item.date == nil).padding(.top, 4).help("Дата, постачальник, призначення, Y: одразу на чотири колонки таблиці")
        if store.reportItems.count > 1 {
            Button { store.copyReport(store.reportItems, as: "all") } label: {
                Text(store.copied == "all" ? "Скопійовано" : "Копіювати всі чеки (\(store.reportItems.count))").frame(maxWidth: .infinity)
            }.buttonStyle(Quiet())
        }

        VStack(alignment: .leading, spacing: 4) {
            if let u = item.savedURL {
                Text(Naming.shown(u)).font(.ui(13, .medium)).textSelection(.enabled)
                Button("Показати у Finder") { NSWorkspace.shared.activateFileViewerSelecting([u]) }.buttonStyle(.plain).font(.ui(13, .medium)).foregroundStyle(Color.carbon)
            } else {
                Text(item.date.map { Naming.title($0, item.supplier) + ".pdf" } ?? "Спершу потрібна дата").font(.ui(13, .medium)).fixedSize(horizontal: false, vertical: true)
                if let d = item.date { Text("У папку «\(store.target(d)?.lastPathComponent ?? (store.byMonth ? Months.Month(d).title : "ще не вибрано"))»").font(.ui(12)).foregroundStyle(Color.soft) }
                Button("Зберегти лише цей") { store.save([item]) }.buttonStyle(.plain).font(.ui(13, .medium)).foregroundStyle(Color.carbon).disabled(item.date == nil || item.scans.isEmpty)
            }
        }.padding(.horizontal, 6).padding(.top, 8)
    }
    /// Чого з чека не видно (зустріч, клуб, табір), можна вибрати: спершу твої призначення, далі звичні для звіту.
    private var purposes: some View {
        let mine = store.learner.purposes, all = mine + Purpose.common.filter { !mine.contains($0) }
        return Menu {
            ForEach(all, id: \.self) { t in
                Button(t) { store.update(item.id) { $0.purpose = t; $0.purposeEdited = true; $0.savedURL = nil } }
            }
        } label: { Image(systemName: "chevron.up.chevron.down") }
            .menuStyle(.button).buttonStyle(Round()).menuIndicator(.hidden).fixedSize().help("Вибрати призначення").accessibilityLabel("Вибрати призначення")
    }
    private func copyIcon(_ what: String, _ text: String, _ help: String) -> some View {
        Button { store.copy(text, as: what) } label: { Image(systemName: store.copied == what ? "checkmark" : "doc.on.doc") }
            .buttonStyle(Round()).disabled(text.isEmpty).help(help).accessibilityLabel(help)
    }
    private func prompt(_ s: String) -> Text { Text(s).foregroundStyle(Color.night.opacity(0.3)) }
    private func label(_ s: String) -> some View { Text(s).font(.ui(12, .medium)).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading) }
    private func hint(_ s: String) -> some View {
        Label(s, systemImage: "exclamationmark.circle.fill").font(.ui(12, .medium)).padding(.top, 2).fixedSize(horizontal: false, vertical: true)
    }
}
