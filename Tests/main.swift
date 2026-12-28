import AppKit
import CryptoKit
import CoreImage
import CoreImage.CIFilterBuiltins
import PDFKit

let full: DateFormatter = { let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "MM/dd/yyyy"; return f }()
var failed = 0
func check(_ name: String, _ got: String, _ want: String) {
    let ok = got == want
    if !ok { failed += 1 }
    print(ok ? "ok  " : "FAIL", name, ok ? "" : "| got: \(got) | want: \(want)")
}
let now = Naming.parse("12/23/2026")!
let ua = "Дякуємо за покупку"
let fresh = Learner(url: nil)
func d(_ rows: [String], qr: [String] = []) -> String { let r = Parser.parse(rows, qr: qr, learner: fresh, now: now); return r.date.map { full.string(from: $0) + (r.dateIsUncertain ? "?" : "") } ?? "-" }
check("worn dots", d([ua, "ЧЕК 0048724 18 12-2026 18:34:18"]), "12/18/2026")
check("dash time", d([ua, "36874 19.12.2026 09-48-56"]), "12/19/2026")
check("qr wins", d([ua, "10.12.2026 10:00"], qr: ["https://cabinet.tax.gov.ua/cashreg/check?id=1&date=20261211&time=100000&fn=3001235445&sm=5"]), "12/11/2026")
check("ua dots", d([ua, "23.12.2026 14:05:11"]), "12/23/2026")
check("ua ambiguous is day-first", d([ua, "05-03-2026 10:00"]), "03/05/2026")
check("short year", d([ua, "Дата 01.02.26"]), "02/01/2026")
check("us", d(["WALMART", "12/05/2026 10:22"]), "12/05/2026?")
check("us sure", d(["WALMART", "11/25/2026"]), "11/25/2026")
check("iso", d(["2026-07-09"]), "07/09/2026")
check("ua words", d(["9 липня 2026 р."]), "07/09/2026")
check("en words", d(["Jul 9, 2026"]), "07/09/2026")
check("glued time", d([ua, "23.12.202614:05"]), "12/23/2026")
check("prefers purchase date", d([ua, "Ліцензія дійсна з 01.01.2025", "Дата 20.12.2026"]), "12/20/2026")
check("no date", d([ua, "Сума 125.50", "тел 044-12-12-123"]), "-")
check("bad manual", Naming.parse("13/40/2026") == nil ? "nil" : "date", "nil")
func s(_ r: [String]) -> String { Parser.suppliers(r).first ?? "-" }
check("legal", s(["АТБ", "ТОВ \"АТБ-МАРКЕТ\"", "м. Київ"]), "ТОВ \"АТБ-МАРКЕТ\"")
check("latin twins", s(["TOB \"Сільпо-Фуд\""]), "ТОВ \"Сільпо-Фуд\"")
check("long form", s(["ТОВАРИСТВО З ОБМЕЖЕНОЮ", "ВІДПОВІДАЛЬНІСТЮ", "\"ЕПІЦЕНТР К\"", "вул. Берковецька"]), "ТОВ \"ЕПІЦЕНТР К\"")
check("fop", s(["ФОП Коваленко Олена Іванівна", "Кав'ярня"]), "ФОП Коваленко Олена Іванівна")
check("plain", s(["Welcome", "TRADER JOE'S", "123 Main Street"]), "TRADER JOE'S")

// MARK: Синтетичні фото
let out = URL(fileURLWithPath: CommandLine.arguments[1])
try! FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
let ciCtx = CIContext()

func paper(_ lines: [String], width: CGFloat = 760) -> CGImage {
    let lh: CGFloat = 46, h = CGFloat(lines.count) * lh + 110
    let c = CGContext(data: nil, width: Int(width), height: Int(h), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.setFillColor(CGColor(srgbRed: 0.95, green: 0.95, blue: 0.93, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: width, height: h))
    NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
    let font = NSFont(name: "Menlo", size: 27)!
    for (i, l) in lines.enumerated() {
        let p = NSMutableParagraphStyle(); p.alignment = i < 4 ? .center : .left
        (l as NSString).draw(in: CGRect(x: 40, y: h - 60 - CGFloat(i + 1) * lh, width: width - 80, height: lh),
                             withAttributes: [.font: font, .paragraphStyle: p, .foregroundColor: NSColor(white: 0.15, alpha: 1)])
    }
    return c.makeImage()!
}

/// quads — у пікселях сцени, tl tr br bl.
func scene(_ name: String, _ items: [(CGImage, [CGPoint])], bg: (CGFloat, CGFloat, CGFloat)) -> URL {
    let size = CGRect(x: 0, y: 0, width: 3000, height: 4000)
    let noise = CIFilter.randomGenerator().outputImage!.transformed(by: .init(scaleX: 9, y: 2))
        .applyingFilter("CIColorMatrix", parameters: ["inputRVector": CIVector(x: 0.10, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0.10, y: 0, z: 0, w: 0), "inputBVector": CIVector(x: 0.08, y: 0, z: 0, w: 0), "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0), "inputBiasVector": CIVector(x: bg.0, y: bg.1, z: bg.2, w: 1)])
    var img = noise.cropped(to: size)
    for (p, q) in items {
        let f = CIFilter.perspectiveTransform()
        f.inputImage = CIImage(cgImage: p); f.topLeft = q[0]; f.topRight = q[1]; f.bottomRight = q[2]; f.bottomLeft = q[3]
        let r = f.outputImage!
        let shadow = r.applyingFilter("CIColorMatrix", parameters: ["inputRVector": CIVector(x: 0, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: 0, z: 0, w: 0), "inputBVector": CIVector(x: 0, y: 0, z: 0, w: 0), "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0.45)])
            .transformed(by: .init(translationX: 14, y: -18)).applyingGaussianBlur(sigma: 18)
        img = r.composited(over: shadow.composited(over: img))
    }
    img = img.applyingGaussianBlur(sigma: 1).cropped(to: size)
    let url = out.appendingPathComponent(name + ".jpg")
    try! ciCtx.writeJPEGRepresentation(of: img, to: url, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
    return url
}
func P(_ x: CGFloat, _ y: CGFloat) -> CGPoint { .init(x: x, y: y) }

let goods = ["Хліб житній           32,50", "Молоко 2,5%           48,90", "Сир твердий 200г     129,00", "Яблука 1,2 кг         41,30", "--------------------------", "СУМА                 251,70", "ПДВ А 20%             41,95"]
let silpo = paper(["ТОВ \"СІЛЬПО-ФУД\"", "Магазин Сільпо", "м. Київ, вул. Хрещатик, 12", "ПН 407201926538"] + goods + ["ЧЕК № 000123", "19.12.2026 18:42:07", "ФІСКАЛЬНИЙ ЧЕК"])
let atb = paper(["ТОВ \"АТБ-МАРКЕТ\"", "Продукти", "м. Дніпро, просп. Поля, 40", "ПН 304872104175"] + goods + ["05.12.2026 09:15:44", "ФІСКАЛЬНИЙ ЧЕК"])
let fop = paper(["Кав'ярня Зерно", "ФОП Коваленко О. І.", "м. Львів, вул. Руська, 3", "ІПН 2938475610"] + goods + ["Дата: 21.12.2026  Час: 08:30", "ФІСКАЛЬНИЙ ЧЕК"])
let us = paper(["OFFICE DEPOT", "Store 2231", "1200 Main Street, Austin TX", "Tel 512-555-0142", "Copy paper            24.99", "Black pens             8.49", "Stapler               15.00", "Subtotal              48.48", "Sales tax              4.00", "TOTAL                 52.48", "11/28/2026 3:12 PM", "Thank you for shopping"])

check("ticket: paid, not travel date", d(["АТ 'УКРЗАЛІЗНИЦЯ' #ЖЖ2", "ПІДСТАВОЮ ДЛЯ ПРОЇЗДУ 2026.09.30", "Дата/час відпр. 04.10.2026 17:04", "Дата/час приб. 04.10.2026 22:14"]), "09/30/2026")
check("ticket supplier", s(["АТ 'УКРЗАЛІЗНИЦЯ' #ЖЖ2-А1-0556139-3009"]), "АТ 'УКРЗАЛІЗНИЦЯ'")
check("nested quotes", s(["ТОВАРИСТВО З ОБМЕЖЕНОЮ ВІДПОВІДАЛЬНІСТЮ \"ТОРГОВИЙ ДІМ \"СИСТЕМИ ТЕХНІЧНОЇ", "Постачальник: БЕЗПЕКИ\""]), "ТОВ \"ТОРГОВИЙ ДІМ \"СИСТЕМИ ТЕХНІЧНОЇ БЕЗПЕКИ\"")
let bank = ["АТ «УНІВЕРСАЛ БАНК»", "monobank Телефон: 0 800 205 205", "Адреса: 04080, м.Київ, вул. Оленівська, 23", "Квитанція від 11.12.2026", "Відправник", "Імʼя Іваненко Іван Іванович", "Платіжний інструмент UA113220010000026200000000001,", "Одержувач"]
func pay(_ card: String, _ name: String? = nil) -> [String] { bank + (name.map { ["Імʼя " + $0] } ?? []) + ["Банк одержувач ПриватБанк", "Платіжний інструмент " + card, "Деталі транзакції", "Сума (грн) 3 000.00", "Дата і час операції 11.12.2026 15:49"] }
check("bank payment: recipient", s(pay("4000000000000001", "Марія К.")) + "|" + s(pay("4000000000000001")) + "|" + s(["Платник ФОП", "Імʼя Іваненко Іван", "Отримувач", "Назва ГУ ДПС у м. Києві", "Код 37941997"]), "Марія К|-|ГУ ДПС у м. Києві")
do {
    let l = Learner(url: nil)
    func save(_ r: [String], _ n: String) { let x = Parser.parse(r, learner: l, now: now); l.learnShop(keys: x.keys, header: x.header, name: n, dayFirst: nil) }
    save(pay("4000000000000001"), "Rent - A"); save(pay("4000000000000002"), "Rent - B"); save(pay("4000000000000003", "Марія К."), "Kovalenko Mariia")
    check("payments told apart by recipient", ["1", "2", "3", "4"].map { Parser.parse(pay("400000000000000" + $0), learner: l, now: now).supplier }.joined(separator: "|"), "Rent - A|Rent - B|Kovalenko Mariia|")
    check("same person, new card", Parser.parse(pay("4000000000000009", "Марія К."), learner: l, now: now).supplier, "Kovalenko Mariia")
    check("masked card is the same card", Parser.parse(pay("400000******0002"), learner: l, now: now).supplier, "Rent - B")
    save(pay("4000000000000001"), "Rent - C")
    check("later correction wins", Parser.parse(pay("4000000000000001"), learner: l, now: now).supplier, "Rent - C")
    check("card number is not stored", Parser.keys(pay("4000000000000001"), qr: []).joined().contains("4000000000000001") ? "stored" : "no", "no")
}
for (ua, en) in [
    ("КОВАЛЬ ДАРІЯ ВОЛОДИМИРІВНА", "PE \"KOVAL DARIIa\""), ("ФІЗИЧНА ОСОБА-підприємець КОВАЛЬ ІВАН СЕРГІЙОВИЧ", "PE \"KOVAL IVAN\""),
    ("ТОВ \"ТОРГОВИЙ ДІМ \"СИСТЕМИ ТЕХНІЧНОЇ БЕЗПЕКИ\"", "TOV TORHOVYI DIM \"SYSTEMY TEKhNIChNOI BEZPEKY\""),
    ("АТ 'УКРЗАЛІЗНИЦЯ'", "AT \"UKRZALIZNYTsIa\""), ("ТОВ \"Провайдер Бест\"", "TOV \"Provaider Best\""), ("ТОВ \"ГЛУСКО РІТЕЙЛ\"", "TOV \"HLUSKO RITEIL\""),
    ("ТОВ «ОРВЕЛАН ПЛЮС»", "TOV \"ORVELAN PLIuS\""), ("ФОП Мельник Оксана Петрівна", "PE \"Melnyk Oksana\""), ("ФОП ДЯЧЮК ОЛЕНА ІВАНІВНА", "PE \"DIaChIuK OLENA\""),
    ("ГУК у Зап.обл/ТГ", "State Tax Service of Ukraine"), ("Єва Згурська Яна", "Yeva Zghurska Yana"), ("Дем'ян", "Demian"), ("Club room rent - A", "Club room rent - A"),
] { check("latin " + en, Latin.name(ua), en) }
check("latin while typing", "ЗГУРСЬКА Я".reduce("") { Latin.letters($0 + String($1)) }, "ZGhURSKA Ya")
func t(_ r: [String]) -> String { Parser.total(r).map { $0.amount + ($0.uncertain ? "?" : "") } ?? "-" }
check("date: short month", d(["Переказ", "24 груд. 2026 р."].dropLast(0).map { $0.replacingOccurrences(of: "24 груд", with: "10 вер") }), "09/10/2026")
check("date: month in latin twins", d(["Чек переказу", "29 cepn. 2025 p. 13:00:15"]), "08/29/2025")
check("date: 15-Sep-25", d(["Рахунок на оплату", "ДАТА: 15-Sep-25"]), "09/15/2025")
check("date: not the promo period", d(["НОВУС", "04.09.2025 - 17.09.2025 1+1 Яготин", "11.09.2025 14:48:00"]), "09/11/2025")
check("date: not delivery deadline", d(["ДАТА ОФОРМЛЕННЯ СР 05.02.2025", "ЧТ 06.02.2025 ДО 18:00", "05.02.2025 13:47:52"]), "02/05/2025")
check("nova poshta via NovaPay", Latin.name(s(["Чек переказу коштів", "Переказ коштів за послуги ТОВ \"Нова", "пошта\" за ЕН"])), "TOV \"Nova poshta\"")
check("no address after name", Latin.name("ТОВ \"Петрол Контракт\", АЗС з магазином"), "TOV \"Petrol Kontrakt\"")
check("date: not the licence", d(["Квитанція", "ліц. від 27.04.2023 р.", "ідент. 27.04.2023 10:00", "Сплачено 23.02.2026"]), "02/23/2026")
check("goods codes are not shop keys", Parser.keys(["ROSS", "400304609891 X COLUMBIA 6PK BLK $8.99R"], qr: []).joined(), "")
check("buyer is not the supplier", s(["Bolt Рахунок", "Покупець:", "Oleg Example"]), "-")
check("sum: plain", t(["СУМА 3869,57 ГРН", "ДО СПЛАТИ 3869,57 ГРН", "ПДВ А 20,00% 644,93"]), "3869.57")
check("sum: next row", t(["БЕЗГОТІВКОВА", "Онлайн-замовлення", "115.00 грн", "Сума", "ПДВ_А А = 20.00% 115.00"]), "115.00")
check("sum: VAT below is not the sum", t(["115.00 грн", "VISA", "Сума", "ПДВ_А А = 20.00% 115.00", "19.17"]), "115.00")
check("sum: printed above", t(["1120.92", "186.82", "СУМА", "ПДВ А = 20.00% 1120.92 грн"]), "1120.92")
check("sum: bank, letter for 3", t(["Сума (грн) З 000.00", "Комісія (грн) 0.00"]), "3000.00")
check("sum: with VAT", t(["Разом: 2 165,83", "Сума ПДВ: 433,17", "Усього з ПДВ: 2 599,00", "Всього найменувань 1, на суму 2 599,00 грн."]), "2599.00")
check("sum: ticket", t(["ВАРТ=347.18ГРН(КВ.43.60+ПЛ.124.88+ПДВ.57.86)"]), "347.18")
check("sum: disagreement is flagged", t(["Безготівкова 1225.00 ГРН", "СУМА 1226.00 ГРН"]), "1226.00?")
check("sum: none", t(["ТОВ \"А\"", "19.12.2026 10:00"]), "-")
check("report row", Report.row(now, "TOV \"Silpo Food\"", "club\nsnacks"), "12/23/26\tTOV \"Silpo Food\"\tclub snacks\tY")
do {
    let l = Learner(url: nil); l.learnShop(keys: ["11111111"], header: [], name: "A", dayFirst: nil, purpose: "Club room rent")
    l.learnShop(keys: ["11111111"], header: [], name: "A", dayFirst: nil)
    check("remembers purpose", Parser.parse(["ЄДРПОУ 11111111"], learner: l, now: now).purpose, "Club room rent")
}
do {
    let l = Learner(url: nil), food = ["Кава 50,00 А", "Круасан 60,00 А"]
    func p(_ rows: [String]) -> String { Parser.parse(rows, learner: l, now: now).purpose }
    check("purpose: goods", [p(food), p(["Бензин А95-Євро5 1999,57", "Кава"]), p(["Футболка 300,00", "Шкарпетки 50,00"]), p(["АЗК з магазином та кафе", "Напій Кола 90,00"]), p(["Інтернет магазин", "Знижка"])].joined(separator: "|"), "food|gas|clothes|food|")
    check("purpose: mixed", p(["Фарба гуаш", "Зошит", "Зефір"]), "supplies, food")
    let a = ["ЄДРПОУ 11111111"], b = ["ЄДРПОУ 22222222"]
    l.learnPurpose(kind: "food", keys: ["11111111"], text: "small group", edited: true)
    check("purpose: same shop, same goods", p(a + food), "small group")
    check("purpose: same shop, other goods", p(a + ["Фарба гуаш"]), "supplies")
    check("purpose: one wording does not spread", p(b + food), "food")
    for k in ["33333333", "44444444"] { l.learnPurpose(kind: "food", keys: [k], text: "small group", edited: true) }
    check("purpose: steady wording spreads", p(b + food), "small group")
    check("purpose: often used", l.purposes.joined(separator: ","), "small group")
    l.learnPurpose(kind: "food", keys: ["11111111"], text: "", edited: true)
    check("purpose: cleared stays empty", p(a + food), "")
    // Файл навчання з версій до 1.8 не має губитися.
    let old = URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent("old-learning.json")
    var j = try! JSONSerialization.jsonObject(with: JSONEncoder().encode(Learner.State())) as! [String: Any]
    j["wordings"] = nil; j["confirmed"] = 7; try! JSONSerialization.data(withJSONObject: j).write(to: old)
    check("old learning file is kept", "\(Learner(url: old).summary.receipts)", "7")
}
check("file title", Naming.title(now, "Rent: A/B\n"), "12/23/26 Rent- A/B")
check("file title without supplier", Naming.title(now, ""), "12/23/26")
check("keys skip goods, bank, phone", Parser.keys(["ТОВ \"Б\"", "ЄДРПОУ 44222116", "Код: 14282829", "КОД УКТЗЕД 2710124501", "тел 380636878069", "ФН 3001262052"], qr: []).joined(separator: ","), "44222116,3001262052")
do {
    let l = Learner(url: nil)
    l.learnShop(keys: ["11111111", "99999999"], header: [], name: "А", dayFirst: nil)
    l.learnShop(keys: ["22222222", "99999999"], header: [], name: "Б", dayFirst: nil)
    check("shared number proves nothing", [["11111111"], ["22222222", "99999999"], ["33333333", "99999999"]].map { l.recall(keys: $0, header: [])?.name ?? "-" }.joined(), "АБ-")
    let b = Learner(url: nil, seed: URL(fileURLWithPath: "Sources/seed.json"))
    check("knows chains at install", ["304872104175", "324902426531", "31316718"].map { b.recall(keys: [$0], header: [])?.name ?? "-" }.joined(separator: "|"), "ТОВ \"АТБ-маркет\"|TOV \"Epitsentr\"|ТОВ \"Нова пошта\"")
    b.learnShop(keys: ["304872104175"], header: [], name: "АТБ", dayFirst: nil)
    check("own name beats built-in", b.recall(keys: ["304872104175"], header: [])?.name ?? "-", "АТБ")
}

// MARK: Навчання
do {
    let file = out.appendingPathComponent("learn-\(UUID().uuidString).json")
    let l = Learner(url: file)
    let rows = ["ROSHEN", "Магазин", "ПН 228739626104", "Дата 05.03.2026"]
    l.learnShop(keys: Parser.keys(rows, qr: []), header: rows, name: "Рошен", dayFirst: nil)
    let again = Learner(url: file) // з диска
    let r = Parser.parse(["R0SHEN", "ПН 228739626184"], learner: again, now: now)
    check("learns supplier, tolerates one wrong digit", r.supplier, "Roshen")
    check("unknown shop untouched", Parser.parse(["NOVUS", "ПН 111122223333"], learner: again, now: now).supplier, "NOVUS")

    let two = ["Замовлення 01.12.2026 10:00", "Відвантажено 04.12.2026"]
    let hits = Parser.dates(two, now: now)
    let before = full.string(from: hits[l.pickDate(hits.map(\.features))].date)
    for _ in 0..<8 { l.learnDate(hits, truth: Naming.parse("12/04/2026")!) }
    let after = full.string(from: hits[l.pickDate(hits.map(\.features))].date)
    check("learns date", before + ">" + after, "12/01/2026>12/04/2026")

    let a = Quad(rect: CGRect(x: 0.2, y: 0.1, width: 0.5, height: 0.8)), b = Quad(rect: CGRect(x: 0.3, y: 0.2, width: 0.3, height: 0.6))
    let c = [Candidate(quad: a, features: [1, 0, 0, 1, 1, 1]), Candidate(quad: b, features: [0, 1, 0, 1, 1, 0.45])]
    let p0 = l.pickCrop(c)
    for _ in 0..<8 { l.learnCrop(c, truth: Quad(rect: CGRect(x: 0.29, y: 0.2, width: 0.32, height: 0.6))) }
    check("learns crop", "\(p0)>\(l.pickCrop(c))", "0>1")
    let truth = Quad(rect: CGRect(x: 0.29, y: 0.2, width: 0.32, height: 0.6))
    check("learns margin", l.adjust(b).overlap(truth) > b.overlap(truth) ? "closer" : "not closer", "closer")
}

func run(_ name: String, _ url: URL, _ want: [String], _ l: Learner = fresh) {
    let t = Date()
    let img = try! Imaging.load(url)
    let found = Imaging.findReceipts(img, learner: l)
    let scans = found.map { try! Imaging.scan(img, quad: $0.quad, learner: l) }
    let got = scans.map { "\($0.reading.supplier) \($0.reading.date.map(full.string) ?? "-")" }
    check("photo \(name)", got.joined(separator: " | "), want.joined(separator: " | "))
    print("     ", String(format: "%.1fs", Date().timeIntervalSince(t)), "turns", scans.map(\.turns), "area", found.map { String(format: "%.2f", $0.quad.area) }, "candidates", found.map(\.candidates.count))
    for (i, s) in scans.enumerated() { try! s.jpeg.write(to: out.appendingPathComponent("crop-\(name)-\(i).jpg")) }
}
let wood: (CGFloat, CGFloat, CGFloat) = (0.33, 0.22, 0.15), grey: (CGFloat, CGFloat, CGFloat) = (0.42, 0.44, 0.47)
run("tilted", scene("tilted", [(silpo, [P(820, 3500), P(2250, 3340), P(2130, 1050), P(560, 1220)])], bg: wood), ["TOV \"SILPO-FUD\" 12/19/2026"])
run("two", scene("two", [(atb, [P(230, 3300), P(1380, 3380), P(1420, 1400), P(200, 1380)]), (fop, [P(1660, 3450), P(2800, 3350), P(2780, 1420), P(1640, 1460)])], bg: grey), ["TOV \"ATB-MARKET\" 12/05/2026", "PE \"Kovalenko O. I\" 12/21/2026"])
run("sideways", scene("sideways", [(us, [P(2700, 2900), P(2650, 1200), P(300, 1250), P(330, 2850)])], bg: grey), ["OFFICE DEPOT 11/28/2026"])
run("upsidedown", scene("upsidedown", [(fop, [P(2250, 900), P(800, 940), P(760, 3300), P(2230, 3280)])], bg: wood), ["PE \"Kovalenko O. I\" 12/21/2026"])

// PDF і назви
let dir = out.appendingPathComponent("pdf-\(UUID().uuidString)"); try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
let sc = try! Imaging.scan(silpo, quad: .full, learner: fresh)
for _ in 0..<2 { try! Imaging.pdf([sc], title: "t").write(to: Naming.freeURL(for: now, in: dir)) }
let names = try! FileManager.default.contentsOfDirectory(atPath: dir.path).sorted()
check("pdf names", names.joined(separator: ","), "12:23:26 2.pdf,12:23:26.pdf")
let pdfURL = dir.appendingPathComponent("12:23:26.pdf")
let doc = PDFDocument(url: pdfURL)!
check("pdf pages", "\(doc.pageCount)", "1")
check("pdf text", (doc.string ?? "").contains("19.12.2026") ? "yes" : "no", "yes")
let back = try! Imaging.load(pdfURL, page: 0)
check("pdf as input", Imaging.findReceipts(back, learner: fresh).map { full.string(from: try! Imaging.scan(back, quad: $0.quad, learner: fresh).reading.date ?? .distantPast) }.joined(), "12/19/2026")

check("shown like Finder", Naming.shown(pdfURL), "12/23/26.pdf")
check("short date", Naming.screen.string(from: Naming.parse("3/5/26")!) + " " + Naming.screen.string(from: Naming.parse("12/23/2026")!), "03/05/26 12/23/26")

// Багатосторінкові PDF
func groupsOf(_ u: URL, _ l: Learner = fresh) -> String {
    try! Imaging.receipts(in: u, learner: l).map { g in
        let r = Imaging.read(g.map { $0.scan! }, learner: l)
        for (i, p) in g.enumerated() { try! p.scan!.jpeg.write(to: out.appendingPathComponent("page-\(u.deletingPathExtension().lastPathComponent)-\(i).jpg")) }
        return "\(g.count)p \(r.supplier) \(r.date.map(full.string) ?? "-")"
    }.joined(separator: " | ")
}
func write(_ name: String, _ images: [CGImage]) -> URL {
    let u = dir.appendingPathComponent(name)
    try! Imaging.pdf(images.map { Scan(jpeg: try! Imaging.jpeg($0), preview: NSImage(), turns: 0, words: [], rows: [], codes: [], reading: Reading()) }, title: "t").write(to: u)
    return u
}
check("two receipts in one pdf stay separate", groupsOf(write("two.pdf", [atb, fop])), "1p TOV \"ATB-MARKET\" 12/05/2026 | 1p PE \"Kovalenko O. I\" 12/21/2026")
let top = paper(["ТОВ \"СІЛЬПО-ФУД\"", "Магазин Сільпо", "м. Київ, вул. Хрещатик, 12", "ПН 407201926538"] + goods), tail = paper(["ФН ПРРО 4001127066", "ЧЕК № 123", "ЧАС 11:45:32 19.10.2026", "ФІСКАЛЬНИЙ ЧЕК"])
check("one receipt on two pages is joined", groupsOf(write("long.pdf", [top, tail])), "2p TOV \"SILPO-FUD\" 10/19/2026")
let both = try! Imaging.receipts(in: write("again.pdf", [top, tail]), learner: fresh)[0].map { $0.scan! }
check("joined pdf keeps pages", "\(PDFDocument(data: try! Imaging.pdf(both, title: "t"))!.pageCount)", "2")
if CommandLine.arguments.count > 3 {
    for (f, w) in zip(CommandLine.arguments[3...], ["2p TOV \"Silpo-Fud\" 10/19/2026", "2p TOV \"Silpo-Fud\" 12/17/2026"]) { check("real pdf", groupsOf(URL(fileURLWithPath: f)).replacingOccurrences(of: "FUd", with: "Fud"), w) }
}

// Спільне навчання: що можна надіслати, а що ніколи
func sent(_ keys: [String], _ name: String) -> String { Share.entry(keys: keys, name: name).map { $0.code + " " + $0.name } ?? "-" }
check("share: company code", sent(["42435174"], "TOV \"Avantazh-7\""), "42435174 TOV \"Avantazh-7\"")
for (vat, code) in [("324355113247", "32435515"), ("407201926538", "40720198"), ("001353926654", "00135390")] {
    check("share: vat number \(vat)", sent([vat, "3001137262"], "TOV \"Silpo Food\"").prefix(7) + "", code.prefix(7) + "")
}
check("share: random 12 digits", sent(["407201926539"], "TOV \"Silpo Food\""), "-")
check("share: wrong control digit", sent(["42435175"], "TOV \"Avantazh-7\""), "-")
check("share: person", sent(["3001137262"], "PE \"Kovalenko O\""), "-")
check("share: person with a company code", sent(["42435174"], "PE \"Kovalenko O\""), "-")
check("share: cyrillic", sent(["42435174"], "ТОВ \"Авантаж\""), "-")
check("share: bank receipt", "\(Share.isBank(["Універсал Банк", "Отримувач: ТОВ Авантаж-7", "ЄДРПОУ 42435174"])) \(Share.isBank(["ПЛАТІЖНА ІНСТРУКЦІЯ"])) \(Share.isBank(["ТОВ Авантаж-7", "ПН 407201926538", "ПЛАТІЖНА СИСТЕМА VISA"]))", "true true false")
let signer = Curve25519.Signing.PrivateKey(), body = try! JSONEncoder().encode([Share.Entry(code: "40720198", name: "TOV \"Shared\"")])
let env = try! JSONSerialization.data(withJSONObject: ["payload": body.base64EncodedString(), "sig": signer.signature(for: body).base64EncodedString()])
check("shared base: signature ok", "\(Share.open(env, publicKey: signer.publicKey.rawRepresentation.base64EncodedString())?.count ?? -1)", "1")
check("shared base: other key refused", "\(Share.open(env, publicKey: Curve25519.Signing.PrivateKey().publicKey.rawRepresentation.base64EncodedString())?.count ?? -1)", "-1")
let both3 = Learner(url: nil, seed: URL(fileURLWithPath: "Sources/seed.json"))
both3.setShared([.init(code: "40720198", name: "TOV \"Shared\"", purpose: "gifts")])
check("shared purpose when goods are unreadable", Parser.parse(["ПН 407201926538"], learner: both3, now: now).purpose + "|" + Parser.parse(["ПН 407201926538", "Фарба гуаш"], learner: both3, now: now).purpose, "gifts|supplies")
check("share: only common purposes", ["gas", "small group Ivan"].map { Share.entry(keys: ["42435174"], name: "TOV \"Avantazh-7\"", purpose: $0)?.purpose ?? "-" }.joined(separator: "|"), "gas|-")
check("shared base: old file without purposes", "\((try? JSONDecoder().decode([Share.Entry].self, from: Data(#"[{"code":"40720198","name":"A"}]"#.utf8)))?.count ?? -1)", "1")
check("shared beats built-in", both3.recall(keys: ["407201926538"], header: [])?.name ?? "-", "TOV \"Shared\"")
both3.learnShop(keys: ["407201926538"], header: [], name: "Mine", dayFirst: nil)
check("mine beats shared", both3.recall(keys: ["407201926538"], header: [])?.name ?? "-", "Mine")
let boxName = "cheky-share-test-\(getpid())" // свої в кожного запуску, щоб два прогони не заважали один одному
let box = UserDefaults(suiteName: boxName)!; box.removePersistentDomain(forName: boxName)
let sharing = Share(defaults: box); var bodies: [String] = [], answer = 503
sharing.post = { r in bodies.append(String(decoding: r.httpBody!, as: UTF8.self)); return answer }
sharing.offer(keys: ["42435174"], name: "TOV \"Avantazh-7\"")
check("share: off by default, nothing queued", "\(sharing.isOn) \(sharing.waiting.count) \(bodies.count)", "false 0 0")
check("share: not asked yet", "\(sharing.asked)", "false")
await sharing.count(); check("count: silent before the answer", "\(bodies.count)", "0")
sharing.isOn = true; sharing.asked = true
check("share: asked once", "\(Share(defaults: box).asked)", "true")
sharing.offer(keys: ["42435174"], name: "TOV \"Avantazh-7\"", purpose: "gas")
await sharing.flush(); check("share: kept while offline", "\(sharing.waiting.count)", "1")
check("share: kept after restart", "\(Share(defaults: box).waiting.map(\.code))", "[\"42435174\"]")
answer = 200; await sharing.flush(); check("share: sent", "\(sharing.waiting.count) \(bodies.last!.contains("42435174") && bodies.last!.contains("\"gas\""))", "0 true")
sharing.offer(keys: ["42435174"], name: "TOV \"Avantazh-7\"", purpose: "gas"); check("share: same knowledge once", "\(sharing.waiting.count)", "0")
sharing.offer(keys: ["42435174"], name: "TOV \"Avantazh-7\"", purpose: "food"); check("share: changed knowledge again", "\(sharing.waiting.count)", "1")
await sharing.flush()
let sentBefore = bodies.count; await sharing.count(now: now); await sharing.count(now: now)
let dec = bodies.last!
check("count: once a day", "\(bodies.count - sentBefore) \(dec.contains("2026-12_"))", "1 true")
await sharing.count(now: Naming.parse("11/05/2026")!)
func number(_ s: String) -> String { Parser.groups("_([0-9a-f]{32})", s).first?[1] ?? "-" }
check("count: months are not linked", number(dec) != number(bodies.last!) && number(dec).count == 32 ? "different" : "same", "different")

// Модель: окрема галочка і самі лише числа
let twoDates = Parser.dates(["Замовлення 01.12.2026 10:00", "Відвантажено 04.12.2026", "Дата 01.12.2026"], now: now)
let lesson = Learner.dateExample(twoDates, truth: Naming.parse("12/01/2026")!)
check("lesson: other days only", "\(lesson?.x.count ?? -1) \(lesson?.best ?? -1)", "2 0")
check("lesson: one day teaches nothing", "\(Learner.dateExample(twoDates.filter { Parser.calendar.component(.day, from: $0.date) == 1 }, truth: Naming.parse("12/01/2026")!) == nil)", "true")
check("lesson: numbers", Share.numbers([[1, 0, 0.123, 0.5, 1.2, 7], [0, 0, 0, 0, 0.999, -1]]) ?? "-", "1,0,0.12,0.50,1.20,1.99;0,0,0,0,1,0")
check("lesson: broken numbers", "\(Share.numbers([[1, 0, .nan, 0, 0, 0], [0, 0, 0, 0, 0, 0]]) ?? "-") \(Share.numbers([[1, 0, 0, 0, 0, 0]]) ?? "-")", "- -")
let silent = bodies.count
sharing.teach(.date, lesson, now: now); await sharing.flush()
check("lesson: needs its own consent", "\(sharing.isOn) \(sharing.isTeaching) \(sharing.lessons.count) \(bodies.count - silent)", "true false 0 0")
sharing.isTeaching = true; answer = 503
sharing.teach(.date, lesson, now: now); await sharing.flush(); check("lesson: kept while offline", "\(sharing.lessons.count)", "1")
answer = 200; await sharing.flush()
let taught = bodies.last!
check("lesson: sent", "\(sharing.lessons.count) \(taught.contains("date_"))", "0 true")
check("lesson: no date inside", lesson.flatMap { Share.numbers($0.x) }.map { $0.contains("2026") || $0.contains("12") ? "date" : "numbers" } ?? "-", "numbers")
check("lesson: month in the number", "\(taught.contains("lessons/date_2026-12_") || taught.contains("lessons\\/date_2026-12_"))", "true")
// Багато чеків одразу: кожен приклад іде один раз, а не вся черга на кожен чек.
let calm = sharing.post, burst = bodies.count
sharing.post = { r in try await Task.sleep(nanoseconds: 2_000_000); return try await calm(r) }
for _ in 0..<60 { sharing.teach(.date, lesson, now: now) }
check("lesson: at most 50 a month", "\(sharing.lessons.count)", "50")
for _ in 0..<500 where !sharing.lessons.isEmpty { try! await Task.sleep(nanoseconds: 10_000_000) }
try! await Task.sleep(nanoseconds: 100_000_000)
check("lesson: each sent once", "\(sharing.lessons.count) \(bodies.count - burst)", "0 50")
sharing.post = calm
answer = 503; sharing.teach(.date, lesson, now: now); sharing.isTeaching = false
check("lesson: turned off, nothing left", "\(sharing.lessons.count)", "0")
answer = 200

func signed(_ m: Learner.Model) -> Data { let b = try! JSONEncoder().encode(m); return try! JSONSerialization.data(withJSONObject: ["payload": b.base64EncodedString(), "sig": signer.signature(for: b).base64EncodedString()]) }
let signerKey = signer.publicKey.rawRepresentation.base64EncodedString(), good = Learner.Model(crop: nil, date: [1, -3, 3, -9, 0.2, 10])
check("model: signature ok", "\(Share.openModel(signed(good), publicKey: signerKey) == good)", "true")
check("model: other key refused", "\(Share.openModel(signed(good), publicKey: Curve25519.Signing.PrivateKey().publicKey.rawRepresentation.base64EncodedString()) == nil)", "true")
check("model: broken weights refused", "\(Share.openModel(signed(.init(crop: [1, 2], date: nil)), publicKey: signerKey) == nil)", "true")
let modest = Learner(url: nil), pair: [[Double]] = [[1, 1, 0, 0, 0, 0], [1, 0, 0, 0, 0, 0]], firstPick = modest.pickDate(pair)
modest.setModel(good); check("model: changes the choice", "\(firstPick)>\(modest.pickDate(pair))", "0>1")

sharing.isCounted = false; let quiet = bodies.count; await sharing.count(now: Naming.parse("11/06/2026")!)
check("count: can be turned off", "\(bodies.count - quiet)", "0")
box.removePersistentDomain(forName: boxName)

// Складні фото: загублені цифри, пробіли замість крапок, слово «СУМА» з помилкою
let worn = Learner(url: nil, seed: URL(fileURLWithPath: "Sources/seed.json"))
func hard(_ r: [String], _ qr: [String] = []) -> Reading { Parser.parse(r, qr: qr, learner: worn, now: now) }
check("worn: tax number", ["TR1 324.355115247 01", "TH 228/35826104", "I 37673912259", "ПН 999999999999"].map { hard([$0, "Товар"]).supplier }.joined(separator: "|"), "DP \"LPP Ukraina\" AT \"LPP\"|DP \"IZIuMINKA\"|TOV \"HALAPROD\"|\(hard(["ПН 999999999999", "Товар"]).supplier)")
check("worn: date", ["13 12 26 18-00-34 ЧЕК", "K 0973549 10 12-2026"].map { hard([$0]).date.map(Naming.screen.string) ?? "-" }.joined(separator: "|"), "12/13/26|12/10/26")
check("worn: total", hard([":SNA 3119,46 ГРН", "519,91", "ЕЗГОТ КОВА 3119,46 ГРН"]).amount, "3119.46")
check("acquirer is not a supplier", hard(["Товар", "#ТОВ Аваль"]).candidates.contains { $0.contains("Aval") } ? "yes" : "no", "no")
check("price is not a supplier", hard(["ТОВ БУТ 147,00"]).supplier, "")

// Чи годиться для звіту
func v(_ r: [String], _ qr: [String] = []) -> String { Parser.verdict(r, qr: qr).map { "\($0.level) \($0.title)" } ?? "-" }
let shop = ["ТОВ \"Приклад\"", "ПН 407201926538", "СУМА 100,00 ГРН"]
check("verdict: fiscal", v(shop + ["ФН ПРРО 4000000001", "ФІСКАЛЬНИЙ ЧЕК"]), "good Фіскальний чек")
check("verdict: fiscal with a bonus slip below", v(shop + ["ФН 3000000001", "ФІСКАЛЬНИЙ ЧЕК", "НЕФІСКАЛЬНИЙ ЧЕК"]), "good Фіскальний чек")
check("verdict: only a non-fiscal slip", v(["Кафе Приклад", "СУМА 100,00", "НЕФІСКАЛЬНИЙ ЧЕК"]), "bad Не фіскальний чек")
check("verdict: bill with a fiscal number is fine", v(["ГОСТЬОВИЙ РАХУНОК"] + shop + ["ФН 3000000001"]), "good Фіскальний чек")
check("verdict: copy", v(shop + ["КОПІЯ", "ФН ПРРО 4000000001", "СЛУЖБОВИЙ ЧЕК"]), "good Копія фіскального чека")
check("verdict: copy without a number", v(shop + ["КОПІЯ"]), "check Копія без фіскального номера")
check("date: goods note", ["Видаткова накладна № 5 від 16 липня 2026 р.", "Накладна від «16» липня 2026 р.", "Накладна № 5 від 16 липня 20 26 р.", "Від \"16\" липня 2026р."].map { d([$0]) }.joined(separator: " "), "07/16/2026 07/16/2026 07/16/2026 07/16/2026")
check("date: the note, not the contract", d(["Накладна № 5 від 16 липня 2026 р.", "Договір № 1 від 2 серпня 2026 р.", "Підстава: рахунок від 10.07.2026 12:00"]), "07/16/2026")
check("verdict: bottom is cut off", v(shop), "check Не видно фіскального номера")
check("verdict: restaurant bill", v(["Кафе Приклад", "ГОСТЬОВИЙ РАХУНОК", "РАЗОМ ДО СПЛАТИ: 340,00"]), "bad Рахунок із закладу")
check("verdict: invoice to pay", v(["Рахунок на оплату № 5 від 19 червня 2026 р.", "Постачальник: ФОП Приклад", "ІПН 1234567890"]), "bad Рахунок на оплату")
check("verdict: goods note", v(["Видаткова накладна № 5 від 16 липня 2026 р.", "Постачальник: ФОП Приклад", "код за ЄДРПОУ 1234567890"]), "good Накладна")
check("verdict: shop order called a note", v(["Накладна №1", "Продавець:", "Приклад"]), "check Накладна без коду продавця")
check("verdict: card slip", v(["ПРИКЛАДБАНК", "ФОП Приклад", "ОПЛАТА", "Сума: 160,00 грн", "Мерчант: S1", "AID: A000"]), "bad Чек термінала")
check("verdict: money transfer", v(["Чек переказу коштів", "ФН ПРРО 4000000001"]), "check Лише підтвердження оплати")
check("verdict: tax site mentioned on a transfer", v(["Чек переказу коштів", "Платник", "Приклад Олена", "Отримувач", "Назва ТОВ \"Приклад\"", "Сайт ДПС України"]), "check Лише підтвердження оплати")
check("verdict: tax paid", v(["Платник ФОП", "Імʼя Приклад Олена", "Отримувач", "Назва ГУ ДПС у м. Києві", "Код 37941997"]), "good Сплата податку")
check("verdict: online receipt for internet", v(["ТОВ \"Приклад\"", "КВИТАНЦІЯ ЄДРПОУ 44222116", "Призначення платежу: інтернет"]), "check Лише підтвердження оплати")
check("verdict: link only to the tax site", Parser.verdict(shop, qr: ["https://cabinet.tax.gov.ua.evil.com/cashregs/check?id=1"])?.link == nil ? "none" : "link", "none")

check("sum: 3.109,50", t(["Загальна сума: 3.109,50", "Загальна сума: Три тисячі сто девʼять гривень 50 копійок"]), "3109.50")
check("sum: 6,164.00", t(["Разом до 6,164.00", "сплати:"]), "6164.00")
check("sum: 2'139.70", t(["СУМА 2'139.70"]), "2139.70")
check("sum: tax next to the word sum", t(["1669.80", "СУМА 278.30", "ПДВ А = 20.00%"]), "1669.80?")
check("sum: from the tax QR", Parser.total(["СУМА 5.67"], qr: ["https://cabinet.tax.gov.ua/cashregs/check?id=1&sm=514.00&fn=4000000001"])?.amount ?? "-", "514.00")
check("bank code is not the seller", Parser.keys(["Р/р у банку, МФО 336677, ЄДРПОУ 14360570", "код за ЄДРПОУ 1234567890"], qr: []).joined(separator: ","), "1234567890")
check("goods note supplier", Latin.name(s(["Видаткова накладна № 5", "Постачальник: ФОП Зор\"янів Іван Васильович", "P/p UA000000000000000000000000000"])), "PE \"Zorianiv Ivan\"")
check("private enterprise", Latin.name(s(["ПРИВАТНЕ ПІДПРИЄМСТВО", "\"ЗОРЯ-СЕРВІС\"", "Аптека"])), "PP \"ZORIa-SERVIS\"")
check("transfer: name on the next rows", Latin.name(s(["Чек переказу коштів", "ПЛАТНИК", "Найменування/ПІБ:", "Приклад Олена", "ОТРИМУВАЧ", "Найменування/ПІБ:", "Фізична особа-підприємець Зразок Ірина", "Олександрівна", "Номер рахунку:"]), isPayment: true), "PE \"Zrazok Iryna\"")

// Два чеки на одному фото
func many(_ name: String, _ items: [(CGImage, [CGPoint])], _ bg: (CGFloat, CGFloat, CGFloat), _ want: String) {
    let img = try! Imaging.load(scene(name, items, bg: bg)), found = Imaging.findReceipts(img, learner: fresh)
    let got = found.enumerated().map { i, f -> String in
        let s = try! Imaging.scan(img, quad: f.quad, learner: fresh); try! s.jpeg.write(to: out.appendingPathComponent("crop-\(name)-\(i).jpg"))
        return s.reading.date.map(full.string) ?? "-"
    }.sorted()
    check("photo \(name)", got.joined(separator: " "), want)
}
let white: (CGFloat, CGFloat, CGFloat) = (0.86, 0.86, 0.85)
many("side by side, close", [(atb, [P(250, 3300), P(1450, 3300), P(1450, 1400), P(250, 1400)]), (fop, [P(1500, 3300), P(2700, 3300), P(2700, 1400), P(1500, 1400)])], grey, "12/05/2026 12/21/2026")
many("side by side, white table", [(atb, [P(230, 3300), P(1380, 3380), P(1420, 1400), P(200, 1380)]), (fop, [P(1600, 3450), P(2800, 3350), P(2780, 1420), P(1580, 1460)])], white, "12/05/2026 12/21/2026")
many("both tilted", [(atb, [P(500, 3600), P(1600, 3350), P(1200, 1500), P(100, 1750)]), (fop, [P(1750, 3300), P(2850, 3050), P(2450, 1200), P(1350, 1450)])], wood, "12/05/2026 12/21/2026")
many("one above another", [(atb, [P(900, 3900), P(2000, 3900), P(2000, 2150), P(900, 2150)]), (silpo, [P(900, 1950), P(2000, 1950), P(2000, 100), P(900, 100)])], grey, "12/05/2026 12/19/2026")
many("two on their side", [(atb, [P(2700, 3700), P(2700, 2500), P(800, 2500), P(800, 3700)]), (fop, [P(2700, 2200), P(2700, 1000), P(800, 1000), P(800, 2200)])], wood, "12/05/2026 12/21/2026")
many("three", [(atb, [P(80, 3000), P(980, 3000), P(980, 1500), P(80, 1500)]), (fop, [P(1040, 3000), P(1940, 3000), P(1940, 1500), P(1040, 1500)]), (silpo, [P(2000, 3000), P(2900, 3000), P(2900, 1500), P(2000, 1500)])], grey, "12/05/2026 12/19/2026 12/21/2026")

// Папки за місяцями
func m(_ s: String) -> String { Months.parse(s)?.title ?? "-" }
check("month folders", ["Грудень 26", "грудень 2026", "Uheltym 26", "Iheltym 26", "Жовтнь 26", "Чеки", "Липень26", "Січень", "Лютий 27"].map(m).joined(separator: "|"), "Грудень 26|Грудень 26|Грудень 26|Грудень 26|Жовтень 26|-|-|-|Лютий 27")
check("every month reads itself", Months.names.map { m($0 + " 27") }.joined(), Months.names.map { $0 + " 27" }.joined())
do {
    let fm = FileManager.default, root = out.appendingPathComponent("months-\(UUID().uuidString)")
    for d in ["Iheltym 26", "Листопад 26", "Інше"] { try! fm.createDirectory(at: root.appendingPathComponent(d), withIntermediateDirectories: true) }
    func to(_ d: String, _ chosen: String) -> String { Months.folder(for: Naming.parse(d)!, chosen: chosen.isEmpty ? root : root.appendingPathComponent(chosen)).path.components(separatedBy: root.lastPathComponent + "/").last! } // /tmp на macOS — це /private/tmp
    check("month: goes to the right folder", [to("12/23/26", "Iheltym 26"), to("11/02/26", "Iheltym 26"), to("01/05/27", "Iheltym 26"), to("12/23/26", ""), to("01/05/27", "Інше")].joined(separator: "|"), "Iheltym 26|Листопад 26|Січень 27|Iheltym 26|Інше/Січень 27")

    let dec = root.appendingPathComponent("Iheltym 26"), good = Parser.verdict(shop + ["ФН 3000000001"]), bad = Parser.verdict(["Кафе Приклад", "ГОСТЬОВИЙ РАХУНОК"])
    func put(_ d: String, _ s: String, _ a: String, _ v: Verdict?, _ purpose: String = "", check c: Bool = false) -> URL {
        let date = Naming.parse(d)!, u = Naming.freeURL(for: date, s, in: dec)
        try! Imaging.pdf([sc], title: s, keywords: Card(date: date, supplier: s, purpose: purpose, amount: a, verdict: v, check: c).keywords).write(to: u); return u
    }
    let a = put("12/23/26", "TOV \"A & B\" <x>", "100.50", good, "club, supplies")
    _ = put("12/01/26", "Kafe: Pryklad", "3000.00", bad); _ = put("12/23/26", "TOV \"A & B\" <x>", "1.05", good, check: true); let moved = put("12/05/26", "Stara nazva", "", good)
    check("card inside pdf", Card(pdf: a).map { "\($0.amount) \($0.purpose) \($0.level)" } ?? "-", "100.50 club, supplies Годиться")
    try! fm.moveItem(at: moved, to: dec.appendingPathComponent("12:06:26 Nova nazva.pdf"))
    try! fm.moveItem(at: a, to: root.appendingPathComponent(a.lastPathComponent))
    check("saved receipts, in months and loose", Months.files(dec).map(Naming.shown).sorted().joined(separator: "|"), "12/01/26 Kafe- Pryklad.pdf|12/06/26 Nova nazva.pdf|12/23/26 TOV \"A & B\" <x> 2.pdf|12/23/26 TOV \"A & B\" <x>.pdf")
    try! fm.createDirectory(at: root.appendingPathComponent("Програма.app"), withIntermediateDirectories: true)
    check("subfolders to choose", Months.subfolders(dec).joined(separator: "|"), "Iheltym 26|Листопад 26|Інше")
    // Повтор: за номером чека з QR або за датою, сумою й постачальником
    let one = Stub(date: "12/23/26", supplier: "TOV \"A\"", amount: "5.00", stamp: "4000000001/7")
    func twin(_ d: String, _ s: String, _ a: String, _ n: String?) -> Bool { one.same(Stub(date: d, supplier: s, amount: a, stamp: n)) }
    check("twin", "\(twin("", "", "", "4000000001/7")) \(twin("12/23/26", "TOV \"A\"", "5.00", "4000000001/8")) \(twin("12/23/26", "tov \"a\"", "5.00", nil)) \(twin("12/23/26", "TOV \"A\"", "6.00", nil)) \(Stub(date: "", supplier: "", amount: "", stamp: nil).same(Stub(date: "", supplier: "", amount: "", stamp: nil)))", "true false true false false")
}

// Справжні чеки (не входять у проєкт): другий аргумент — папка з 1.jpg… і expected.json
if CommandLine.arguments.count > 2 {
    let real = URL(fileURLWithPath: CommandLine.arguments[2])
    let seeded = Learner(url: nil, seed: URL(fileURLWithPath: "Sources/seed.json"))
    let want = try! JSONDecoder().decode([String].self, from: Data(contentsOf: real.appendingPathComponent("expected.json")))
    for (i, w) in want.enumerated() {
        let u = real.appendingPathComponent("\(i + 1).jpg"), img = try! Imaging.load(u)
        let r = try! Imaging.scan(img, quad: Imaging.findReceipts(img, learner: fresh)[0].quad, learner: fresh).reading
        print("     без навчання:", r.supplier, "|", r.date.map(full.string) ?? "-", "| ключі", r.keys)
        run("real\(i + 1)", u, [w], seeded)
    }
    run("pair", real.appendingPathComponent("pair.jpg"), [want[4], want[5]], seeded)
}
print(failed == 0 ? "ALL OK" : "\(failed) FAILED"); exit(failed == 0 ? 0 : 1)
