import AppKit

/// Незбережені чеки лежать на диску, доки їх не збережуть або не приберуть зі списку.
/// Поруч копія самого фото: оригінал могли перенести, а з «Фото» приходить узагалі тимчасовий файл.
final class Session {
    private struct Page: Codable {
        var source: String, page: Int?, quad: Quad, candidates: [Candidate], cropEdited: Bool
        var image: String?, turns: Int?, words: [Word]?, rows: [String]?, codes: [String]?
    }
    private struct Entry: Codable {
        var ready: Bool, at: Int, supplier: String, supplierEdited: Bool, dateText: String, dateEdited: Bool, amount: String, amountEdited: Bool
        var purpose: String, purposeEdited: Bool, lastURL: String?, pages: [Page]
    }

    let dir: URL
    private let disk = DispatchQueue(label: "session")
    private var list: URL { dir.appendingPathComponent("list.json") }
    init(dir: URL) { self.dir = dir }

    /// Копія файлу. На диску Mac вона не займає місця, доки оригінал на місці.
    func keep(_ url: URL) -> URL {
        if url.path.hasPrefix(dir.path + "/") { return url }
        let to = dir.appendingPathComponent("photos/\(UUID().uuidString)")
        let copy = to.appendingPathComponent(url.lastPathComponent)
        do {
            try FileManager.default.createDirectory(at: to, withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: url, to: copy)
            return copy
        } catch { return url }
    }

    /// Шлях у папці сесії зберігаємо відносним.
    private func short(_ u: URL) -> String { u.path.hasPrefix(dir.path + "/") ? String(u.path.dropFirst(dir.path.count + 1)) : u.path }
    private func full(_ s: String) -> URL { s.hasPrefix("/") ? URL(fileURLWithPath: s) : dir.appendingPathComponent(s) }

    func save(_ items: [Item], wait: Bool = false) {
        let left = items.filter { $0.savedURL == nil }
        let work = { [self] in
            try? FileManager.default.createDirectory(at: dir.appendingPathComponent("pages"), withIntermediateDirectories: true)
            let entries = left.map { it in
                Entry(ready: it.phase == .ready || !it.scans.isEmpty, at: it.at, supplier: it.supplier, supplierEdited: it.supplierEdited, dateText: it.dateText, dateEdited: it.dateEdited,
                      amount: it.amount, amountEdited: it.amountEdited, purpose: it.purpose, purposeEdited: it.purposeEdited, lastURL: it.lastURL?.path, pages: it.parts.map { p in
                    var image: String?
                    if let s = p.scan {
                        let name = "pages/\(p.id.uuidString)-\(s.turns)-\(s.jpeg.count).jpg", u = dir.appendingPathComponent(name)
                        if FileManager.default.fileExists(atPath: u.path) || (try? s.jpeg.write(to: u, options: .atomic)) != nil { image = name }
                    }
                    return Page(source: short(p.url), page: p.page, quad: p.quad, candidates: p.candidates, cropEdited: p.cropEdited,
                                image: image, turns: p.scan?.turns, words: p.scan?.words, rows: p.scan?.rows, codes: p.scan?.codes)
                })
            }
            if let d = try? JSONEncoder().encode(entries) { try? d.write(to: list, options: .atomic) }
        }
        if wait { disk.sync(execute: work) } else { disk.async(execute: work) }
    }

    /// Чеки з минулого разу. Розпізнане не читаємо вдруге, тож список з'являється одразу.
    func load(_ learner: Learner) -> [Item] {
        guard let d = try? Data(contentsOf: list), let entries = try? JSONDecoder().decode([Entry].self, from: d) else { return [] }
        return entries.compactMap { e in
            var whole = true
            let parts = e.pages.map { p -> Part in
                var part = Part(url: full(p.source), page: p.page, quad: p.quad, candidates: p.candidates, cropEdited: p.cropEdited)
                if let i = p.image {
                    if let jpeg = try? Data(contentsOf: full(i)), let img = NSImage(data: jpeg), let turns = p.turns, let words = p.words, let rows = p.rows, let codes = p.codes {
                        if let r = img.representations.first { img.size = NSSize(width: r.pixelsWide, height: r.pixelsHigh) }
                        part.scan = Scan(jpeg: jpeg, preview: img, turns: turns, words: words, rows: rows, codes: codes, reading: Parser.parse(rows, qr: codes, learner: learner))
                    } else { whole = false }
                }
                return part
            }
            guard let first = parts.first else { return nil }
            // Не встигли розпізнати — почнемо спочатку, якщо фото ще є.
            if !e.ready || !whole { return FileManager.default.fileExists(atPath: first.url.path) ? Item(url: first.url) : nil }
            var it = Item(parts: parts)
            it.phase = .ready
            it.at = min(max(0, e.at), parts.count - 1)
            it.supplier = e.supplier; it.supplierEdited = e.supplierEdited; it.dateText = e.dateText; it.dateEdited = e.dateEdited
            it.amount = e.amount; it.amountEdited = e.amountEdited; it.purpose = e.purpose; it.purposeEdited = e.purposeEdited
            if !it.scans.isEmpty { it.reading = Imaging.read(it.scans, learner: learner) }
            if let l = e.lastURL { it.savedURL = URL(fileURLWithPath: l); it.savedURL = nil } // щоб замінити старий PDF, а не покласти другий
            return it
        }
    }

    /// Прибирає копії, на які вже ніхто не посилається. Лише коли нічого не додається: під час запуску й закриття.
    func clean(_ items: [Item]) {
        let left = items.filter { $0.savedURL == nil }
        disk.sync {
            let used = Set(left.flatMap { $0.parts.map { short($0.url).split(separator: "/").prefix(2).joined(separator: "/") } })
            let pages = Set(left.flatMap { $0.parts.map(\.id.uuidString) })
            let fm = FileManager.default
            for n in (try? fm.contentsOfDirectory(atPath: dir.appendingPathComponent("photos").path)) ?? [] where !used.contains("photos/" + n) { try? fm.removeItem(at: dir.appendingPathComponent("photos/" + n)) }
            for n in (try? fm.contentsOfDirectory(atPath: dir.appendingPathComponent("pages").path)) ?? [] where !pages.contains(String(n.prefix(36))) { try? fm.removeItem(at: dir.appendingPathComponent("pages/" + n)) }
        }
    }
}
