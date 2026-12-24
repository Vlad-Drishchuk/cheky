import AppKit
import SwiftUI
// Проганяє справжнє вікно програми у фоні: додати → обрізати вручну → зберегти → перевірити навчання.
@main struct UITest {
    @MainActor static func main() async {
        let out = URL(fileURLWithPath: CommandLine.arguments[1]), files = CommandLine.arguments.dropFirst(2).map { URL(fileURLWithPath: $0) }
        let pdfs = out.appendingPathComponent("pdfs-\(UUID().uuidString)")
        try! FileManager.default.createDirectory(at: pdfs, withIntermediateDirectories: true)
        Learner.defaultURL = pdfs.appendingPathComponent("learning.json")
        NSApplication.shared.setActivationPolicy(.prohibited)
        let fonts = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fonts")
        for f in try! FileManager.default.contentsOfDirectory(at: fonts, includingPropertiesForKeys: nil) where f.pathExtension == "ttf" { CTFontManagerRegisterFontsForURL(f as CFURL, .process, nil) }
        for n in ["Exo2-Bold", "Exo2-SemiBold", "Ubuntu-Regular", "Ubuntu-Medium", "Ubuntu-Bold"] where NSFont(name: n, size: 12) == nil { print("НЕМА ШРИФТУ", n) }
        let store = Store.shared
        store.pasteboard = NSPasteboard(name: .init("cheky-test")) // не чіпати буфер користувача
        let host = NSHostingView(rootView: Root().environmentObject(store))
        let win = NSWindow(contentRect: .init(x: 0, y: 0, width: 1160, height: 740), styleMask: [.titled], backing: .buffered, defer: false)
        win.contentView = host
        func shot(_ name: String, dark: Bool = false) async {
            win.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            try? await Task.sleep(for: .milliseconds(900))
            host.layoutSubtreeIfNeeded()
            let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
            host.cacheDisplay(in: host.bounds, to: rep)
            try! rep.representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent(name + ".png"))
        }
        func settle() async { repeat { try? await Task.sleep(for: .milliseconds(200)) } while store.pending > 0 || store.warmingUp }
        await shot("a-empty", dark: true)
        store.folder = pdfs
        // Перші фото чекають, доки людина відповість про спільну базу.
        for k in ["share", "shareAsked", "shareWaiting"] { UserDefaults.standard.removeObject(forKey: k) }
        store.add(Array(files.prefix(2))); store.add(Array(files.dropFirst(2)))
        print("до відповіді: питає", store.asking, "чеків", store.items.count)
        for (n, dark) in [("g-ask", false), ("g-ask-dark", true)] {
            let v = NSHostingView(rootView: AskShare {}); v.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            let w = NSWindow(contentRect: .init(origin: .zero, size: v.fittingSize), styleMask: [.titled], backing: .buffered, defer: false)
            w.isReleasedWhenClosed = false; w.appearance = v.appearance; w.contentView = v
            try? await Task.sleep(for: .milliseconds(500))
            let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds)!
            v.cacheDisplay(in: v.bounds, to: rep)
            try! rep.representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent(n + ".png"))
        }
        Share.shared.isCounted = false // тест — не користувач
        store.asking = false; store.answered()
        print("після відповіді: питає", store.asking, "чеків", store.items.count, "з", files.count, "| галочка", Share.shared.isOn)
        await settle()
        for i in store.items { print(i.url.lastPathComponent, "|", i.supplier, "|", i.dateText, i.checkDate ? "?" : "", "|", i.amount, i.checkAmount ? "?" : "") }
        store.selection = store.items[4].id
        await shot("b-list")
        await shot("c-list-dark", dark: true)
        store.editingCrop = true
        await shot("d-crop")
        let id = store.items[4].id
        var q = store.items[4].part.quad; q.tl.x += 0.01; q.bl.x += 0.01
        store.applyCrop(id, q); await settle()
        print("розмір:", store.learnedSize)
        Updates.shared.state = .available("1.2")
        store.selection = store.items.last!.id
        await shot("f-pages")
        Updates.shared.state = .none
        store.selection = id
        print("після обрізки:", store.selected!.supplier, store.selected!.dateText, "обрізок вивчено:", store.learned.crops)
        store.rotate(id); await settle(); print("поворот:", store.selected!.part.scan!.turns, Int(store.selected!.part.scan!.preview.size.width), "x", Int(store.selected!.part.scan!.preview.size.height))
        for _ in 0..<3 { store.rotate(id); await settle() }
        store.copyReport(store.reportItems, as: "all"); print("буфер:", store.pasteboard.string(forType: .string) ?? "-")
        // Закрили й відкрили: список, правки й фото на місці.
        store.update(store.items[1].id) { $0.purpose = "Перевірка"; $0.purposeEdited = true }
        store.session.save(store.items, wait: true); store.session.clean(store.items)
        let back = Session(dir: store.session.dir).load(store.learner)
        func brief(_ i: Item) -> String { "\(i.supplier)|\(i.dateText)|\(i.amount)|\(i.purpose)|\(i.parts.count)|\(i.scans.count)|\(i.reading.verdict?.title ?? "-")|\(i.part.quad == i.parts[i.at].quad)|\(FileManager.default.fileExists(atPath: i.url.path))|\(Int(i.scans[0].preview.size.width))" }
        print("після перезапуску те саме:", back.map(brief) == store.items.map(brief), back.count, "| копій фото:", (try? FileManager.default.contentsOfDirectory(atPath: store.session.dir.appendingPathComponent("photos").path).count) ?? 0)
        if back.map(brief) != store.items.map(brief) { print(back.map(brief), store.items.map(brief)) }
        store.update(store.items[1].id) { $0.purpose = "" }
        store.update(store.items[0].id) { $0.supplier = "Sinsay"; $0.purpose = "Club clothes"; $0.purposeEdited = true; $0.supplierEdited = true }
        store.update(store.items[1].id) { $0.dateText = ""; $0.dateEdited = true }
        store.save(store.unsaved)
        await shot("e-saved")
        print("повідомлення:", store.notice ?? "-", "| вибрано:", store.selected!.url.lastPathComponent)
        print(try! FileManager.default.contentsOfDirectory(atPath: pdfs.path).sorted())
        store.session.save(store.items, wait: true)
        print("після збереження в запасі:", Session(dir: store.session.dir).load(store.learner).count, "| місяці:", store.months.map(\.title))
        store.report(store.months[0], show: false); while store.reporting { try? await Task.sleep(for: .milliseconds(100)) }
        print("звіт:", store.notice ?? "-", (try? FileManager.default.subpathsOfDirectory(atPath: pdfs.path).filter { $0.hasSuffix("xlsx") }) ?? [])
        let n = try! FileManager.default.contentsOfDirectory(atPath: pdfs.path).count
        store.update(store.items[6].id) { $0.supplier = "H&M"; $0.supplierEdited = true; $0.savedURL = nil }
        store.save([store.items[6]])
        print("після виправлення збереженого:", store.items[6].savedURL!.lastPathComponent, "файлів", n, "→", try! FileManager.default.contentsOfDirectory(atPath: pdfs.path).count)
        store.add([files[0]]); await settle()
        print("вивчена назва:", store.items.last!.supplier, "|", store.items.last!.purpose)
        for k in ["folder", "share", "shareAsked", "shareWaiting", "counted", "countedDay"] { UserDefaults.standard.removeObject(forKey: k) }
        exit(0)
    }
}
