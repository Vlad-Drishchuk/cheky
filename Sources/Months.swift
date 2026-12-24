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

    static func files(_ m: Month, chosen: URL) -> [URL] {
        func pdfs(_ u: URL) -> [URL] { inside(u).filter { $0.pathExtension.lowercased() == "pdf" } }
        return folders(chosen).filter { $0.month == m }.flatMap { pdfs($0.url) } + pdfs(base(chosen)).filter { name($0).map { Month($0.date) == m } ?? false }
    }
    /// Місяці, за які є PDF, найновіші першими.
    static func all(_ chosen: URL) -> [Month] {
        let loose = inside(base(chosen)).filter { $0.pathExtension.lowercased() == "pdf" }.compactMap { name($0).map { Month($0.date) } }
        return Set(folders(chosen).map(\.month) + loose).sorted(by: >).filter { !files($0, chosen: chosen).isEmpty }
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

/// Те, що було у вікні під час збереження, лежить у самому PDF, тож звіт не губить його, навіть якщо файл перенесли.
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

// MARK: Звіт за місяць

enum MonthReport {
    struct Line { var date: Date?; var supplier = "", purpose = "", amount = "", level = "", why = "", file = "", stamp: String? }

    /// PDF від цієї програми читаємо миттєво, старі — розпізнаванням.
    static func lines(_ files: [URL], month: Months.Month? = nil, learner: Learner, step: (Int) -> Void = { _ in }) -> [Line] {
        var out: [Line] = []
        for (i, f) in files.enumerated() {
            step(i + 1)
            let named = Months.name(f), file = Naming.shown(f)
            func line(_ c: Card, alone: Bool) -> Line {
                var l = Line(date: Naming.parse(c.date), supplier: c.supplier, purpose: c.purpose, amount: c.amount, level: c.level, why: c.title + ". " + c.why, file: file, stamp: c.stamp)
                // Файл перейменували вручну — вірю назві.
                if alone, let named {
                    // «… 2» у кінці може бути номером копії.
                    let shown = Naming.title(named.date, named.supplier)
                    let same = l.date.map { d in let own = Naming.title(d, l.supplier); return shown == own || shown.hasPrefix(own + " ") && Int(shown.dropFirst(own.count + 1)) != nil } ?? false
                    if !same {
                        l.date = named.date
                        // «tax», «military tax» — це за що платили, а не кому.
                        if !l.supplier.isEmpty, named.supplier == named.supplier.lowercased(), !named.supplier.isEmpty { if l.purpose.isEmpty { l.purpose = named.supplier } }
                        else if !named.supplier.isEmpty { l.supplier = named.supplier }
                    }
                }
                if c.amount.isEmpty { l.why = "Суму не прочитано, впишіть її. " + l.why } else if c.check { l.why = "Звірте суму. " + l.why }
                if let month, let d = l.date, Months.Month(d) != month { l.why = "Дата не з цього місяця, перевірте її. " + l.why }
                return l
            }
            if let c = Card(pdf: f) { out.append(line(c, alone: true)); continue }
            guard let list = try? autoreleasepool(invoking: { try Imaging.receipts(in: f, learner: learner).map { Imaging.read($0.compactMap(\.scan), learner: learner) } }) else {
                out.append(Line(date: named?.date, supplier: named?.supplier ?? "", level: "Перевірити", why: "Файл не відкрився.", file: file)); continue
            }
            for r in list {
                let d = r.date ?? named?.date
                var l = line(Card(date: d ?? Date(), supplier: r.supplier, purpose: r.purpose, amount: r.amount, verdict: r.verdict, check: r.amountIsUncertain, stamp: r.stamp), alone: list.count == 1)
                if d == nil { l.date = nil; l.why = "Дату не прочитано. " + l.why }
                out.append(l)
            }
        }
        out = out.enumerated().sorted { ($0.element.date ?? .distantFuture, $0.offset) < ($1.element.date ?? .distantFuture, $1.offset) }.map(\.element)
        // Той самий чек двічі подвоїв би суму.
        let stubs = out.map { Stub(date: $0.date.map(Naming.screen.string) ?? "", supplier: $0.supplier, amount: $0.amount, stamp: $0.stamp) }
        for i in out.indices { if let j = stubs[..<i].firstIndex(where: { $0.same(stubs[i]) }) { out[i].level = "Перевірити"; out[i].why = "Схожий чек уже є: \(out[j].file). " + out[i].why } }
        return out
    }

    static func xlsx(_ lines: [Line], title: String) -> Data {
        func esc(_ s: String) -> String {
            String(String.UnicodeScalarView(s.unicodeScalars.filter { $0.value >= 32 && $0.value != 0xFFFE && $0.value != 0xFFFF }))
                .replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
        }
        func text(_ ref: String, _ s: String, _ style: Int) -> String { "<c r=\"\(ref)\" s=\"\(style)\" t=\"inlineStr\"><is><t xml:space=\"preserve\">\(esc(s))</t></is></c>" }
        func cents(_ s: String) -> Int? {
            guard let g = Parser.groups(#"^\s*(\d{1,9})(?:\.(\d{1,2}))?\s*$"#, s.replacingOccurrences(of: ",", with: ".").replacingOccurrences(of: " ", with: "")).first else { return nil }
            return Int(g[1])! * 100 + Int((g[2] + "00").prefix(2))!
        }
        func money(_ c: Int) -> String { String(format: "%d.%02d", c / 100, c % 100) }
        let zero = Parser.calendar.date(from: DateComponents(year: 1899, month: 12, day: 30, hour: 12))!
        var rows = "<row r=\"1\" ht=\"24\" customHeight=\"1\">" + zip("ABCDEFG", ["Дата", "Постачальник", "Призначення", "Сума, грн", "Для звіту", "Пояснення", "Файл"]).map { text("\($0)1", $1, 1) }.joined() + "</row>"
        for (i, l) in lines.enumerated() {
            let r = i + 2
            rows += "<row r=\"\(r)\">"
            rows += l.date.map { "<c r=\"A\(r)\" s=\"2\"><v>\(Parser.calendar.dateComponents([.day], from: zero, to: $0).day!)</v></c>" } ?? text("A\(r)", "", 4)
            rows += text("B\(r)", l.supplier, 4) + text("C\(r)", l.purpose, 4)
            // Нечислову суму лишаємо текстом, щоб було видно.
            rows += cents(l.amount).map { "<c r=\"D\(r)\" s=\"3\"><v>\(money($0))</v></c>" } ?? text("D\(r)", l.amount, 4)
            rows += text("E\(r)", l.level, l.level == "Годиться" ? 5 : l.level == "Перевірити" ? 6 : 7) + text("F\(r)", l.why, 4) + text("G\(r)", l.file, 4) + "</row>"
        }
        let end = lines.count + 1
        func sum(_ level: String?) -> Int { lines.filter { level == nil || $0.level == level }.compactMap { cents($0.amount) }.reduce(0, +) }
        for (i, level) in ["Годиться", "Перевірити", "Не годиться", nil].enumerated() {
            let r = end + 2 + i, n = lines.filter { level == nil || $0.level == level }.count
            rows += "<row r=\"\(r)\">" + text("B\(r)", level ?? "Разом", 8) + text("C\(r)", "чеків: \(n)", 4)
                + "<c r=\"D\(r)\" s=\"9\"><f>\(level.map { "SUMIF(E2:E\(end),\"\($0)\",D2:D\(end))" } ?? "SUM(D2:D\(end))")</f><v>\(money(sum(level)))</v></c></row>"
        }
        let head = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n", main = "http://schemas.openxmlformats.org/spreadsheetml/2006/main"
        let rel = "http://schemas.openxmlformats.org/officeDocument/2006/relationships", pack = "http://schemas.openxmlformats.org/package/2006"
        let widths = [11, 36, 22, 13, 14, 60, 44].enumerated().map { "<col min=\"\($0 + 1)\" max=\"\($0 + 1)\" width=\"\($1)\" customWidth=\"1\"/>" }.joined()
        func fill(_ c: String) -> String { "<fill><patternFill patternType=\"solid\"><fgColor rgb=\"FF\(c)\"/><bgColor indexed=\"64\"/></patternFill></fill>" }
        func xf(_ num: Int, _ font: Int, _ fill: Int, _ align: String) -> String {
            "<xf numFmtId=\"\(num)\" fontId=\"\(font)\" fillId=\"\(fill)\" borderId=\"0\" xfId=\"0\" applyNumberFormat=\"1\" applyFont=\"1\" applyFill=\"1\" applyAlignment=\"1\"><alignment vertical=\"\(fill == 2 ? "center" : "top")\"\(align)/></xf>"
        }
        let wrap = " wrapText=\"1\"", left = " horizontal=\"left\""
        return Zip.pack([
            ("[Content_Types].xml", head + "<Types xmlns=\"\(pack)/content-types\"><Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/><Default Extension=\"xml\" ContentType=\"application/xml\"/><Override PartName=\"/xl/workbook.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml\"/><Override PartName=\"/xl/worksheets/sheet1.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml\"/><Override PartName=\"/xl/styles.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml\"/></Types>"),
            ("_rels/.rels", head + "<Relationships xmlns=\"\(pack)/relationships\"><Relationship Id=\"rId1\" Type=\"\(rel)/officeDocument\" Target=\"xl/workbook.xml\"/></Relationships>"),
            ("xl/workbook.xml", head + "<workbook xmlns=\"\(main)\" xmlns:r=\"\(rel)\"><sheets><sheet name=\"\(esc(title))\" sheetId=\"1\" r:id=\"rId1\"/></sheets><definedNames><definedName name=\"_xlnm._FilterDatabase\" localSheetId=\"0\" hidden=\"1\">'\(esc(title))'!$A$1:$G$\(end)</definedName></definedNames><calcPr fullCalcOnLoad=\"1\"/></workbook>"),
            ("xl/_rels/workbook.xml.rels", head + "<Relationships xmlns=\"\(pack)/relationships\"><Relationship Id=\"rId1\" Type=\"\(rel)/worksheet\" Target=\"worksheets/sheet1.xml\"/><Relationship Id=\"rId2\" Type=\"\(rel)/styles\" Target=\"styles.xml\"/></Relationships>"),
            ("xl/styles.xml", head + "<styleSheet xmlns=\"\(main)\"><numFmts count=\"2\"><numFmt numFmtId=\"164\" formatCode=\"mm\\/dd\\/yy\"/><numFmt numFmtId=\"165\" formatCode=\"#,##0.00\"/></numFmts><fonts count=\"3\"><font><sz val=\"11\"/><name val=\"Calibri\"/></font><font><b/><sz val=\"11\"/><color rgb=\"FFFFFFFF\"/><name val=\"Calibri\"/></font><font><b/><sz val=\"11\"/><name val=\"Calibri\"/></font></fonts><fills count=\"6\"><fill><patternFill patternType=\"none\"/></fill><fill><patternFill patternType=\"gray125\"/></fill>\(fill("0C0E16"))\(fill("9FE8BE"))\(fill("FFE66B"))\(fill("FF9FB2"))</fills><borders count=\"1\"><border><left/><right/><top/><bottom/><diagonal/></border></borders><cellStyleXfs count=\"1\"><xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\" borderId=\"0\"/></cellStyleXfs><cellXfs count=\"10\"><xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\" borderId=\"0\" xfId=\"0\"/>\(xf(0, 1, 2, left))\(xf(164, 0, 0, left))\(xf(165, 0, 0, ""))\(xf(0, 0, 0, wrap))\(xf(0, 2, 3, ""))\(xf(0, 2, 4, ""))\(xf(0, 2, 5, ""))\(xf(0, 2, 0, ""))\(xf(165, 2, 0, ""))</cellXfs></styleSheet>"),
            ("xl/worksheets/sheet1.xml", head + "<worksheet xmlns=\"\(main)\"><sheetPr><pageSetUpPr fitToPage=\"1\"/></sheetPr><sheetViews><sheetView workbookViewId=\"0\" showGridLines=\"1\"><pane ySplit=\"1\" topLeftCell=\"A2\" activePane=\"bottomLeft\" state=\"frozen\"/></sheetView></sheetViews><cols>\(widths)</cols><sheetData>\(rows)</sheetData><autoFilter ref=\"A1:G\(end)\"/><pageSetup paperSize=\"9\" orientation=\"landscape\" fitToHeight=\"0\"/></worksheet>"),
        ])
    }
}

/// Найпростіший zip без стиснення: саме в ньому лежить файл Excel.
enum Zip {
    private static let table: [UInt32] = (0..<256).map { n in (0..<8).reduce(UInt32(n)) { c, _ in c & 1 == 1 ? 0xEDB88320 ^ (c >> 1) : c >> 1 } }
    static func crc(_ d: Data) -> UInt32 { ~d.reduce(~UInt32(0)) { table[Int(($0 ^ UInt32($1)) & 255)] ^ ($0 >> 8) } }
    static func pack(_ files: [(String, String)]) -> Data {
        var out = Data(), list = Data()
        func le16(_ v: Int) -> Data { withUnsafeBytes(of: UInt16(v).littleEndian) { Data($0) } }
        func le32(_ v: UInt32) -> Data { withUnsafeBytes(of: v.littleEndian) { Data($0) } }
        for (name, body) in files {
            let n = Data(name.utf8), b = Data(body.utf8), at = UInt32(out.count)
            // 0x0800 — назви в UTF-8; дата 1 січня 1980.
            let same = le16(20) + le16(0x0800) + le16(0) + le16(0) + le16(33) + le32(crc(b)) + le32(UInt32(b.count)) + le32(UInt32(b.count)) + le16(n.count) + le16(0)
            out += le32(0x04034B50) + same + n + b
            list += le32(0x02014B50) + le16(20) + same + le16(0) + le16(0) + le16(0) + le32(0) + le32(at) + n
        }
        let start = UInt32(out.count)
        return out + list + le32(0x06054B50) + le16(0) + le16(0) + le16(files.count) + le16(files.count) + le32(UInt32(list.count)) + le32(start) + le16(0)
    }
}
