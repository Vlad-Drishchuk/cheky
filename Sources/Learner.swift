import Foundation
import CoreGraphics

/// Локальне навчання. Усе лежить в одному JSON на цьому Mac; самі фото не зберігаються.
///  • обрізка  — модель, що обирає найкращу рамку серед знайдених, + звичний відступ від краю;
///  • дата     — модель, що обирає правильну дату, якщо на чеку їх кілька;
///  • постачальник — пам'ять: податковий номер / шапка чека → назва, яку ти підтвердив.
final class Learner {
    struct Example: Codable { var x: [[Double]]; var best: Int }
    struct Shop: Codable { var keys: [String]; var header: [String]; var name: String; var dayFirst: Bool? }
    struct State: Codable {
        var cropW = Learner.cropStart
        var dateW = Learner.dateStart
        var cropExamples: [Example] = []
        var dateExamples: [Example] = []
        var margins: [[Double]] = []
        var shops: [Shop] = []
        var confirmed = 0
    }
    // Ознаки рамки: [сегментація, прямокутник, рамка по тексту, впевненість, частка тексту всередині, відносна площа]
    static let cropStart: [Double] = [1.6, 1.0, -1.0, 1.0, 4.0, 1.0]
    // Ознаки дати: [повний рік, поруч час, слово «дата», стороннє слово, низ чека, з QR]
    static let dateStart: [Double] = [1, 3, 3, -5, 0.2, 10]

    private var state = State()
    private let url: URL?
    private let lock = NSLock()

    init(url: URL?, seed: URL? = nil) {
        self.url = url
        if let url, let d = try? Data(contentsOf: url), let s = try? JSONDecoder().decode(State.self, from: d) { state = s }
        else if let seed, let d = try? Data(contentsOf: seed), let s = try? JSONDecoder().decode([Shop].self, from: d) { state.shops = s }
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
    private static func pick(_ x: [[Double]], _ w: [Double]) -> Int {
        x.indices.max { dot(x[$0], w) < dot(x[$1], w) } ?? 0
    }
    private static func fit(_ start: [Double], _ data: [Example]) -> [Double] {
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
            let m = state.margins, start = [0.004, 0.004, 0.005, 0.008]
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
            state.cropW = Self.fit(Self.cropStart, state.cropExamples)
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
            state.dateW = Self.fit(Self.dateStart, state.dateExamples)
            save()
        }
    }

    // MARK: Постачальник

    func recall(keys: [String], header: [String]) -> Shop? {
        locked {
            if let s = state.shops.last(where: { s in s.keys.contains { k in keys.contains { Self.sameKey(k, $0) } } }) { return s }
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

    func learnShop(keys: [String], header: [String], name: String, dayFirst: Bool?) {
        guard !name.isEmpty, !(keys.isEmpty && header.isEmpty) else { return }
        locked {
            var shop = Shop(keys: keys, header: header, name: name, dayFirst: dayFirst)
            state.shops.removeAll { s in
                guard s.keys.contains(where: { k in keys.contains { Self.sameKey(k, $0) } }) else { return false }
                if s.name == name { shop.keys = Array(Set(shop.keys + s.keys)).sorted(); shop.dayFirst = dayFirst ?? s.dayFirst }
                return true
            }
            state.shops = Array((state.shops + [shop]).suffix(2000))
            save()
        }
    }

    /// Одна хибно прочитана цифра в 12-значному номері не заважає впізнати магазин.
    static func sameKey(_ a: String, _ b: String) -> Bool {
        a == b || (a.count == 12 && b.count == 12 && zip(a, b).filter { $0 != $1 }.count == 1)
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
