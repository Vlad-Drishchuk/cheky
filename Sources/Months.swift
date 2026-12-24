import CoreGraphics
import Foundation

/// Папки за місяцями: «Грудень 26». Місяць беремо з дати чека.
enum Months {
    struct Month: Hashable, Comparable {
        var year: Int, month: Int // 2026, 12
        var title: String { "\(names[month - 1]) \(String(format: "%02d", year % 100))" }
        static func < (a: Month, b: Month) -> Bool { (a.year, a.month) < (b.year, b.month) }
        init(year: Int, month: Int) { self.year = year; self.month = month }
        init(_ d: Date) { let c = Parser.calendar.dateComponents([.year, .month], from: d); year = c.year!; month = c.month! }
    }
    static let names = ["Січень", "Лютий", "Березень", "Квітень", "Травень", "Червень", "Липень", "Серпень", "Вересень", "Жовтень", "Листопад", "Грудень"]

    /// «Грудень 26», «грудень 2026», а також набране в англійській розкладці («Uheltym 26») чи з однією помилкою.
    static func parse(_ folder: String) -> Month? {
        guard let g = Parser.groups(#"^\s*([\p{L}'\[\];,.`]+)[\s._-]+(?:20)?(\d{2})\s*$"#, folder.precomposedStringWithCanonicalMapping).first else { return nil }
        let keys = Dictionary(uniqueKeysWithValues: zip("qwertyuiop[]asdfghjkl;'zxcvbnm,.", "йцукенгшщзхїфівапролджєячсмитьбю"))
        let word = g[1].lowercased(), typed = String(word.map { keys[$0] ?? $0 })
        for w in [word, typed] {
            if let i = names.firstIndex(where: { apart(Array($0.lowercased()), Array(w)) <= ($0.count > 5 ? 1 : 0) }) { return Month(year: 2000 + Int(g[2])!, month: i + 1) }
        }
        return nil
    }
    private static func apart(_ a: [Character], _ b: [Character]) -> Int {
        var row = Array(0...b.count)
        for i in a.indices {
            var last = row[0]; row[0] = i + 1
            for j in b.indices { let up = row[j + 1]; row[j + 1] = min(up + 1, row[j] + 1, last + (a[i] == b[j] ? 0 : 1)); last = up }
        }
        return row[b.count]
    }

    /// Якщо вибрано саму папку місяця, решта місяців лягає поруч із нею.
    static func base(_ chosen: URL) -> URL { parse(chosen.lastPathComponent) == nil ? chosen : chosen.deletingLastPathComponent() }

    private static func inside(_ u: URL) -> [URL] {
        (try? FileManager.default.contentsOfDirectory(at: u, includingPropertiesForKeys: [.isDirectoryKey], options: .skipsHiddenFiles)) ?? []
    }
    private static func folders(_ chosen: URL) -> [(url: URL, month: Month)] {
        inside(base(chosen)).compactMap { u in
            guard (try? u.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true, let m = parse(u.lastPathComponent) else { return nil }
            return (u, m)
        }.sorted { $0.url.path < $1.url.path }
    }

    /// Куди покласти чек. Наявну папку місяця використовуємо, як би її не назвали.
    static func folder(for date: Date, chosen: URL) -> URL {
        let m = Month(date), own = base(chosen).appendingPathComponent(m.title)
        if parse(chosen.lastPathComponent) == m { return chosen }
        let have = folders(chosen).filter { $0.month == m }.map(\.url)
        return have.first { $0.lastPathComponent == m.title } ?? have.first ?? own
    }

    /// Дата й постачальник із назви PDF: «12:17:26 TOV "Silpo Food"».
    static func name(_ file: URL) -> (date: Date, supplier: String)? {
        let n = file.deletingPathExtension().lastPathComponent
        guard let g = Parser.groups(#"^\s*(\d{1,2})[:./-](\d{1,2})[:./-](\d{4}|\d{2})(?!\d)[\s-]*(.*)$"#, n).first, let d = Naming.parse("\(g[1])/\(g[2])/\(g[3])") else { return nil }
        var s = g[4].trimmingCharacters(in: .whitespaces)
        // «… 2» — другий такий файл, а не частина назви.
        if let r = s.range(of: #"\s+\d{1,2}$"#, options: .regularExpression), let whole = n.range(of: #"\s+\d{1,2}$"#, options: .regularExpression),
           FileManager.default.fileExists(atPath: file.deletingLastPathComponent().appendingPathComponent(n[..<whole.lowerBound] + ".pdf").path) { s = String(s[..<r.lowerBound]) }
        return (d, s)
    }

    /// Усі збережені чеки: і в папках місяців, і просто в папці.
    static func files(_ chosen: URL) -> [URL] {
        func pdfs(_ u: URL) -> [URL] { inside(u).filter { $0.pathExtension.lowercased() == "pdf" } }
        return subfolders(chosen).flatMap { pdfs(base(chosen).appendingPathComponent($0)) } + pdfs(base(chosen)).filter { name($0) != nil }
    }
    /// Підпапки для вибору: спершу місяці, найновіші вгорі, далі решта за абеткою.
    static func subfolders(_ chosen: URL) -> [String] {
        let all = inside(base(chosen)).filter { u in
            let v = try? u.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
            return v?.isDirectory == true && v?.isPackage != true
        }.map(\.lastPathComponent).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        return all.filter { parse($0) != nil }.sorted { parse($0)! > parse($1)! } + all.filter { parse($0) == nil }
    }
}

// MARK: Дублікати

/// Прикмети чека, за якими видно, що його вже додали.
struct Stub: Equatable {
    var date: String, supplier: String, amount: String, stamp: String?

    /// Обидва номери відомі — вирішують вони. Інакше мають збігтися дата, сума й постачальник.
    func same(_ o: Stub) -> Bool {
        if let a = stamp, let b = o.stamp { return a == b }
        return !date.isEmpty && !amount.isEmpty && !supplier.isEmpty && date == o.date && amount == o.amount && supplier.lowercased() == o.supplier.lowercased()
    }
}
extension Card { var stub: Stub { Stub(date: date, supplier: supplier, amount: amount, stamp: stamp) } }

// MARK: Дані чека всередині PDF

/// Те, що було у вікні під час збереження, лежить у самому PDF, тож повтор видно, навіть якщо файл перейменували.
struct Card: Codable, Equatable {
    var date: String, supplier: String, purpose: String, amount: String, level: String, title: String, why: String, check: Bool
    var stamp: String? // каса й номер чека з QR

    static func level(_ v: Verdict?) -> String { v.map { $0.level == .good ? "Годиться" : $0.level == .check ? "Перевірити" : "Не годиться" } ?? "Перевірити" }
    init(date: Date, supplier: String, purpose: String, amount: String, verdict: Verdict?, check: Bool, stamp: String? = nil) {
        self.stamp = stamp
        self.date = Naming.screen.string(from: date); self.supplier = supplier; self.purpose = purpose; self.amount = amount
        level = Self.level(verdict); title = verdict?.title ?? "Текст не прочитався"; why = verdict?.why ?? ""; self.check = check
    }
    private static let mark = "cheky1:"
    var keywords: String { Self.mark + String(decoding: (try? JSONEncoder().encode(self)) ?? Data(), as: UTF8.self) }
    init?(pdf: URL) {
        guard let doc = CGPDFDocument(pdf as CFURL) else { return nil }
        // Рядок живе, доки живий документ.
        let t = withExtendedLifetime(doc) { () -> String? in
            var s: CGPDFStringRef?
            guard let info = doc.info, CGPDFDictionaryGetString(info, "Keywords", &s), let s else { return nil }
            return CGPDFStringCopyTextString(s) as String?
        }
        guard let t, t.hasPrefix(Self.mark),
              let c = try? JSONDecoder().decode(Card.self, from: Data(t.dropFirst(Self.mark.count).utf8)) else { return nil }
        self = c
    }
}
