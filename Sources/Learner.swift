import Foundation
import CoreGraphics

/// Локальне навчання. Усе лежить в одному JSON на цьому Mac; самі фото не зберігаються.
///  • обрізка  — модель, що обирає найкращу рамку серед знайдених, + звичний відступ від краю;
///  • дата     — модель, що обирає правильну дату, якщо на чеку їх кілька;
///  • постачальник — пам'ять: податковий номер / шапка чека → назва, яку ти підтвердив.
final class Learner {
    struct Example: Codable { var x: [[Double]]; var best: Int }
    struct Shop: Codable { var keys: [String]; var header: [String]; var name: String; var dayFirst: Bool?; var purpose: String? }
    /// Як ти назвав покупку: що вгадала програма, де куплено, що написано у звіті.
    struct Wording: Codable { var kind: String; var key: String?; var text: String }
    struct State: Codable {
        var cropW = Learner.cropStart
        var dateW = Learner.dateStart
        var cropExamples: [Example] = []
        var dateExamples: [Example] = []
        var margins: [[Double]] = []
        var shops: [Shop] = []
        var confirmed = 0
        var wordings: [Wording]? // необов'язкове, щоб старий файл навчання читався
    }
    // Ознаки рамки: [сегментація, прямокутник, рамка по тексту, впевненість, частка тексту всередині, відносна площа]
    static let cropStart: [Double] = [1.6, 1.0, -1.0, 1.0, 4.0, 1.0]
    // Ознаки дати: [повний рік, поруч час, слово «дата», стороннє слово, низ чека, з QR]
    static let dateStart: [Double] = [1, 3, 3, -9, 0.2, 10]

    /// Знання, з якими програма встановлюється. Твоє власне навчання завжди важливіше.
    struct Base: Codable {
        var shops: [Shop] = []
        var dateExamples: [Example] = []
        var cropExamples: [Example] = []
        var margins: [[Double]] = []
    }
    private var base = Base()
    /// Спільна модель: лише ваги, навчені на числових прикладах тих, хто погодився. Від них починає твоє власне навчання.
    struct Model: Codable, Equatable {
        var crop: [Double]?
        var date: [Double]?
        var isSane: Bool { [crop, date].compactMap { $0 }.allSatisfy { $0.count == 6 && $0.allSatisfy { $0.isFinite && abs($0) < 100 } } }
    }
    private var model = Model()
    func setModel(_ m: Model) {
        guard m.isSane else { return }
        locked { model = m; refitCrop(); refitDate() }
    }
    private func refitCrop() { state.cropW = Self.fit(model.crop ?? Self.cropStart, base.cropExamples + state.cropExamples) }
    private func refitDate() { state.dateW = Self.fit(model.date ?? Self.dateStart, base.dateExamples + state.dateExamples) }
    /// Компанії, які підтвердили інші користувачі. Важливіші за вбудовані, але не за твої.
    private var common: [Shop] = []
    func setShared(_ list: [Share.Entry]) {
        locked {
            common = list.map { e in
                let old = base.shops.first { $0.keys.contains { Self.sameKey($0, e.code) } }
                return Shop(keys: [e.code], header: [], name: e.name, dayFirst: old?.dayFirst, purpose: e.purpose ?? old?.purpose)
            }
        }
    }
    var builtIn: (shops: Int, examples: Int) { (base.shops.count + common.filter { c in !base.shops.contains { $0.keys.contains { Self.sameKey($0, c.keys[0]) } } }.count, base.dateExamples.count + base.cropExamples.count) }

    private var state = State()
    private let url: URL?
    private let lock = NSLock()

    init(url: URL?, seed: URL? = nil) {
        self.url = url
        if let url, let d = try? Data(contentsOf: url), let s = try? JSONDecoder().decode(State.self, from: d) { state = s }
        if let seed, let d = try? Data(contentsOf: seed), let b = try? JSONDecoder().decode(Base.self, from: d) { base = b }
        refitCrop(); refitDate()
    }
    static var defaultURL: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Cheky")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("learning.json")
    }()
    private func locked<T>(_ f: () -> T) -> T { lock.lock(); defer { lock.unlock() }; return f() }
    private func save() { if let url, let d = try? JSONEncoder().encode(state) { try? d.write(to: url, options: .atomic) } }

    var summary: (receipts: Int, crops: Int, shops: Int) {
        locked { (state.confirmed, state.cropExamples.count, state.shops.count) }
    }
    /// Скільки місця займає навчене на диску.
    var bytes: Int { url.flatMap { try? FileManager.default.attributesOfItem(atPath: $0.path)[.size] as? Int } ?? 0 }
    func noteConfirmed() { locked { state.confirmed += 1; save() } }

    // MARK: Лінійна модель вибору (softmax), донавчається на всіх збережених прикладах

    private static func dot(_ a: [Double], _ b: [Double]) -> Double { zip(a, b).reduce(0) { $0 + $1.0 * $1.1 } }
    static func pick(_ x: [[Double]], _ w: [Double]) -> Int {
        x.indices.max { dot(x[$0], w) < dot(x[$1], w) } ?? 0
    }
    static func fit(_ start: [Double], _ data: [Example]) -> [Double] {
        var w = start
        for _ in 0..<200 {
            var g = zip(start, w).map { ($0 - $1) * 0.02 } // тримаємось початкових ваг, поки прикладів мало
            for e in data where e.x.count > 1 {
                let s = e.x.map { dot($0, w) }, m = s.max()!
                let p = s.map { exp($0 - m) }, z = p.reduce(0, +)
                for (i, x) in e.x.enumerated() {
                    let d = (i == e.best ? 1 : 0) - p[i] / z
                    for k in w.indices { g[k] += d * x[k] / Double(data.count).squareRoot() }
                }
            }
            for k in w.indices { w[k] += 0.1 * g[k] }
        }
        return w
    }

    // MARK: Обрізка

    func pickCrop(_ c: [Candidate]) -> Int { locked { Self.pick(c.map(\.features), state.cropW) } }

    func adjust(_ q: Quad) -> Quad {
        locked {
            // Невеликий запас, щоб не зачепити крайні рядки; далі він підлаштовується під тебе.
            let m = base.margins + state.margins, start = [0.004, 0.004, 0.005, 0.008]
            return q.expanded((0..<4).map { i in
                max(-0.05, min(0.05, (start[i] * 2 + m.reduce(0) { $0 + $1[i] }) / Double(m.count + 2)))
            })
        }
    }

    /// Користувач сам виставив рамку (або прийняв автоматичну).
    func learnCrop(_ c: [Candidate], truth: Quad) {
        guard !c.isEmpty else { return }
        locked {
            let overlaps = c.map { $0.quad.overlap(truth) }
            let best = overlaps.indices.max { overlaps[$0] < overlaps[$1] }!
            guard overlaps[best] > 0.5 else { return }
            state.cropExamples = Array((state.cropExamples + [Example(x: c.map(\.features), best: best)]).suffix(300))
            refitCrop()
            if overlaps[best] > 0.8 { state.margins = Array((state.margins + [c[best].quad.margins(to: truth)]).suffix(60)) }
            save()
        }
    }

    // MARK: Дата

    func pickDate(_ x: [[Double]]) -> Int { locked { Self.pick(x, state.dateW) } }

    func learnDate(_ hits: [DateHit], truth: Date) {
        guard hits.count > 1, let best = hits.firstIndex(where: { Parser.calendar.isDate($0.date, inSameDayAs: truth) }) else { return }
        locked {
            state.dateExamples = Array((state.dateExamples + [Example(x: hits.map(\.features), best: best)]).suffix(300))
            refitDate()
            save()
        }
    }

    // MARK: Приклади для спільної моделі — лише числа

    /// Рамки того самого чека: ознаки кожної і яка найближча до правильної.
    static func cropExample(_ c: [Candidate], truth: Quad) -> Example? {
        let overlaps = c.map { $0.quad.overlap(truth) }
        guard c.count > 1, let best = overlaps.indices.max(by: { overlaps[$0] < overlaps[$1] }), overlaps[best] > 0.5 else { return nil }
        return Example(x: c.map(\.features), best: best)
    }
    /// Правильна дата серед інших днів на чеку. Самих дат у прикладі немає; повтори правильної дати пропускаємо.
    static func dateExample(_ hits: [DateHit], truth: Date) -> Example? {
        func right(_ h: DateHit) -> Bool { Parser.calendar.isDate(h.date, inSameDayAs: truth) }
        guard let at = hits.firstIndex(where: right) else { return nil }
        let kept = hits.indices.filter { $0 == at || !right(hits[$0]) }
        guard kept.count > 1, let best = kept.firstIndex(of: at) else { return nil }
        return Example(x: kept.map { hits[$0].features }, best: best)
    }

    // MARK: Постачальник

    func recall(keys: [String], header: [String]) -> Shop? {
        locked {
            // Номери йдуть за важливістю. Якщо номер бачили в різних назвах, він спільний (банк, посередник) і нічого не доводить.
            for shops in [state.shops, common, base.shops] {
                for (i, k) in keys.enumerated() {
                    let hits = shops.filter { s in s.keys.contains { Self.sameKey($0, k) } }
                    guard let last = hits.last else { continue }
                    if let own = hits.last(where: { $0.keys.first.map { Self.sameKey($0, k) } ?? false }), i == 0 { return own }
                    if Set(hits.map(\.name)).count == 1 { return last }
                }
            }
            let mine = Self.grams(header)
            guard mine.count > 25 else { return nil }
            let scored = state.shops.map { s -> (Shop, Double) in
                let g = Self.grams(s.header)
                return (s, g.count > 25 ? Double(g.intersection(mine).count) / Double(g.union(mine).count) : 0)
            }
            guard let top = scored.max(by: { $0.1 < $1.1 }), top.1 > 0.5 else { return nil }
            return top.0
        }
    }

    /// Номер із загубленою чи хибною цифрою: шукаємо єдину компанію, чий 12-значний номер відрізняється не більше ніж двома знаками.
    func recall(near numbers: [String]) -> Shop? {
        locked {
            for shops in [state.shops, common, base.shops] {
                let hits = shops.filter { s in s.keys.contains { k in k.count == 12 && k.allSatisfy(\.isNumber) && numbers.contains { Self.distance($0, k) <= 2 } } }
                if let last = hits.last, Set(hits.map(\.name)).count == 1 { return last }
            }
            return nil
        }
    }
    private static func distance(_ a: String, _ b: String) -> Int {
        let a = Array(a.utf8), b = Array(b.utf8)
        var row = Array(0...b.count)
        for i in a.indices {
            var last = row[0]; row[0] = i + 1
            for j in b.indices { let up = row[j + 1]; row[j + 1] = min(up + 1, row[j] + 1, last + (a[i] == b[j] ? 0 : 1)); last = up }
        }
        return row[b.count]
    }

    func learnShop(keys: [String], header: [String], name: String, dayFirst: Bool?, purpose: String = "") {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !(keys.isEmpty && header.isEmpty) else { return }
        locked {
            var shop = Shop(keys: keys, header: header, name: name, dayFirst: dayFirst, purpose: purpose.isEmpty ? nil : purpose)
            state.shops.removeAll { s in
                let shared = s.keys.filter { k in keys.contains { Self.sameKey(k, $0) } }.count
                let samePrimary = zip(s.keys.prefix(1), keys.prefix(1)).contains { Self.sameKey($0, $1) }
                guard samePrimary || shared >= 2 else { return false }
                if s.name == name { shop.keys += s.keys.filter { !shop.keys.contains($0) }; shop.dayFirst = dayFirst ?? s.dayFirst; shop.purpose = shop.purpose ?? s.purpose }
                return true
            }
            state.shops = Array((state.shops + [shop]).suffix(2000))
            save()
        }
    }

    /// Уже підтверджені компанії для спільних знань. Без шапки — це з банківських квитанцій, їх не віддаємо.
    var confirmed: [Shop] { locked { state.shops.filter { !$0.header.isEmpty } } }

    // MARK: Призначення

    func purpose(kind: String, keys: [String], shop: Shop?) -> String {
        locked {
            let all = state.wordings ?? []
            let here = all.filter { w in w.key.map { k in keys.contains { Self.sameKey($0, k) } } ?? false }
            if let w = here.last(where: { $0.kind == kind }) { return w.text } // той самий магазин і така сама покупка
            let mine = shop.map { s in state.shops.contains { $0.name == s.name && $0.keys == s.keys } } ?? false
            if mine, let p = shop?.purpose, kind.isEmpty || here.isEmpty { return p }
            // В інших магазинах — лише якщо ти стабільно називаєш таке по-своєму.
            let recent = all.filter { $0.kind == kind && !kind.isEmpty && !$0.text.isEmpty }.suffix(5).map(\.text)
            if let t = recent.last, recent.count >= 3, recent.filter({ $0 == t }).count * 2 > recent.count { return t }
            return kind.isEmpty ? shop?.purpose ?? "" : kind
        }
    }

    func learnPurpose(kind: String, keys: [String], text: String, edited: Bool) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard edited || !text.isEmpty, !(kind.isEmpty && keys.isEmpty) else { return }
        locked { state.wordings = Array(((state.wordings ?? []) + [Wording(kind: kind, key: keys.first, text: text)]).suffix(1000)); save() }
    }

    /// Твої призначення, найчастіші спершу.
    var purposes: [String] {
        locked {
            var n: [String: Int] = [:]
            for t in (state.wordings ?? []).map(\.text) + state.shops.compactMap(\.purpose) where !t.isEmpty { n[t, default: 0] += 1 }
            return n.sorted { ($1.value, $0.key) < ($0.value, $1.key) }.prefix(12).map(\.key)
        }
    }

    /// Одна чи дві хибно прочитані цифри в 12-значному номері не заважають впізнати магазин.
    static func sameKey(_ a: String, _ b: String) -> Bool {
        if a == b { return true }
        guard a.allSatisfy(\.isNumber), b.allSatisfy(\.isNumber) else { return false }
        // Код ЄДРПОУ (8 цифр) і податковий номер (12) однієї фірми мають спільні перші 7 цифр.
        if min(a.count, b.count) == 8, max(a.count, b.count) == 12 { return a.prefix(7) == b.prefix(7) }
        return a.count == 12 && b.count == 12 && zip(a, b).filter { $0 != $1 }.count <= 2
    }
    private static func grams(_ rows: [String]) -> Set<String> {
        var out = Set<String>()
        for r in rows {
            let c = Array(r.uppercased().filter { $0.isLetter || $0.isNumber })
            if c.count >= 3 { for i in 0...(c.count - 3) { out.insert(String(c[i..<(i + 3)])) } }
        }
        return out
    }
}
