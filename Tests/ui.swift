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
        let win = NSWindow(contentRect: .init(x: 0, y: 0, width: 1300, height: 800), styleMask: [.titled], backing: .buffered, defer: false)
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
        for k in ["share", "shareLearn", "shareAsked3", "shareWaiting", "lessonsWaiting"] { UserDefaults.standard.removeObject(forKey: k) }
        store.add(Array(files.prefix(2))); store.add(Array(files.dropFirst(2)))
        print("до відповіді: питає", store.asking, "чеків", store.items.count)
        for (n, dark) in [("g-ask", false)] {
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
        print("після збереження в запасі:", Session(dir: store.session.dir).load(store.learner).count)
        let n = try! FileManager.default.contentsOfDirectory(atPath: pdfs.path).count
        store.update(store.items[6].id) { $0.supplier = "H&M"; $0.supplierEdited = true; $0.savedURL = nil }
        store.save([store.items[6]])
        print("після виправлення збереженого:", store.items[6].savedURL!.lastPathComponent, "файлів", n, "→", try! FileManager.default.contentsOfDirectory(atPath: pdfs.path).count)
        store.add([files[0]]); await settle()
        print("вивчена назва:", store.items.last!.supplier, "|", store.items.last!.purpose)
        let kept = (try? FileManager.default.subpathsOfDirectory(atPath: pdfs.path).filter { $0.hasSuffix(".pdf") }.count) ?? 0
        // Той самий файл удруге — повтор уже збереженого.
        func where_(_ i: Item) -> String { switch store.twin(i) { case .item: return "у списку"; case .file: return "у папці"; case nil: return "нема" } }
        print("повтор у списку:", where_(store.items.last!), "| перший чек сам собі не повтор:", where_(store.items[2]))
        await shot("i-twin"); store.selection = store.items.last!.id; await shot("i-twin")
        let before = store.unsaved.count; store.save(store.items); print("разом не зберігся:", store.unsaved.count == before, "|", store.notice ?? "-")
        let again = store.items[2].part.url; store.clear(); store.add([again]); await settle(); try? await Task.sleep(for: .seconds(1))
        print("повтор у папці:", store.items.map(where_))
        store.save(store.items); print("окремо зберігся:", store.unsaved.isEmpty)
        // Підпапки збоку: нова, вибір папки місяця, без підпапки, видалена.
        func again_() -> String { store.update(store.items[0].id) { $0.savedURL = nil }; store.save(store.items); return store.items[0].savedURL!.deletingLastPathComponent().lastPathComponent }
        store.makeSub(" Табір/літо "); print("підпапка:", again_(), "| список:", store.subs)
        await shot("j-subs")
        do {
            let v = NSHostingView(rootView: Targets {}.environmentObject(store).padding(12).frame(width: 270).foregroundStyle(Color.ink).background(Color.white)); v.appearance = NSAppearance(named: .aqua)
            let w = NSWindow(contentRect: .init(origin: .zero, size: v.fittingSize), styleMask: [.titled], backing: .buffered, defer: false)
            w.isReleasedWhenClosed = false; w.contentView = v; try? await Task.sleep(for: .milliseconds(500))
            let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds)!; v.cacheDisplay(in: v.bounds, to: rep)
            try! rep.representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent("k-where.png"))
        }
        store.update(store.items[0].id) { $0.savedURL = nil }; store.askWhere(); print("питає, куди:", store.choosing); store.choosing = false
        store.pick(pdfs.appendingPathComponent("Липень 26")); print("вибрано місяць:", again_(), "| корінь той самий:", store.place!.lastPathComponent == pdfs.lastPathComponent)
        store.save(into: nil); print("без підпапки:", again_() == pdfs.lastPathComponent)
        store.save(into: "Табір:літо"); try! FileManager.default.removeItem(at: pdfs.appendingPathComponent("Табір:літо")); store.findSubs(); print("видалена:", store.sub ?? "нема", "|", store.notice ?? "-")
        store.saveByMonth(); print("за місяцями:", again_())
        store.add([files[1]]); store.clear() // очистити, поки ще читається
        await settle(); try? await Task.sleep(for: .seconds(4))
        await shot("h-cleared")
        print("після очищення: чеків", store.items.count, "| у запасі", Session(dir: store.session.dir).load(store.learner).count,
              "| PDF", kept, "→", (try? FileManager.default.subpathsOfDirectory(atPath: pdfs.path).filter { $0.hasSuffix(".pdf") }.count) ?? 0, "| оригінали на місці:", files.allSatisfy { FileManager.default.fileExists(atPath: $0.path) })
        for k in ["folder", "byMonth", "sub", "share", "shareLearn", "shareAsked3", "shareWaiting", "lessonsWaiting", "counted", "countedDay"] { UserDefaults.standard.removeObject(forKey: k) }
        exit(0)
    }
}
