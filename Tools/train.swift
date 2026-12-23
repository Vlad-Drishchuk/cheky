import Foundation
// Навчає Sources/seed.json вибирати дату на чеках, названих MM_DD_YY.
// Аргументи: seed.json, потім файли з розпізнаними рядками [{file, receipts, codes}].
// У базу йдуть лише числа (де на чеку стоїть дата), без тексту, назв і самих дат.
struct Read: Codable { var file: String; var receipts: [[String]]; var codes: [[String]] }
@main struct Train { static func main() throws {
    let seed = URL(fileURLWithPath: CommandLine.arguments[1])
    var base = try JSONDecoder().decode(Learner.Base.self, from: Data(contentsOf: seed))
    base.dateExamples = []
    func learner(_ b: Learner.Base) throws -> Learner {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try JSONEncoder().encode(b).write(to: u); defer { try? FileManager.default.removeItem(at: u) }
        return Learner(url: nil, seed: u)
    }
    let plain = try learner(base)
    var all: [(e: Learner.Example, right: [Bool])] = [], seen = Set<String>(), missing = 0
    for f in CommandLine.arguments.dropFirst(2) {
        for r in try JSONDecoder().decode([Read].self, from: Data(contentsOf: URL(fileURLWithPath: f))) where r.receipts.count == 1 && seen.insert(r.receipts[0].joined()).inserted {
            let name = (r.file as NSString).lastPathComponent
            guard let g = Parser.groups(#"^\s*(?:\d+\.\s+)?(\d\d?)[_.: \-]+(\d\d?)[_.: \-]+(\d{4}|\d\d)(?!\d)"#, name).first, let truth = Naming.parse("\(g[1])/\(g[2])/\(g[3])") else { continue }
            let x = Parser.parse(r.receipts[0], qr: r.codes[0], learner: plain)
            guard let best = x.dateHits.lastIndex(where: { Parser.calendar.isDate($0.date, inSameDayAs: truth) }) else { missing += 1; continue }
            if x.dateHits.count > 1, x.dateHits.contains(where: { !Parser.calendar.isDate($0.date, inSameDayAs: truth) }) {
                all.append((.init(x: x.dateHits.map { $0.features.map { ($0 * 100).rounded() / 100 } }, best: best), x.dateHits.map { Parser.calendar.isDate($0.date, inSameDayAs: truth) }))
            }
        }
    }
    func score(_ l: Learner, _ e: [(e: Learner.Example, right: [Bool])]) -> Int { e.filter { $0.right[l.pickDate($0.e.x)] }.count }
    let a = all.enumerated().filter { $0.offset % 2 == 0 }.map(\.element), b = all.enumerated().filter { $0.offset % 2 == 1 }.map(\.element)
    var ba = base, bb = base; ba.dateExamples = a.map(\.e); bb.dateExamples = b.map(\.e)
    print("чеків із кількома датами: \(all.count); без правильної дати: \(missing)")
    print("на незнайомих чеках: до \(score(plain, all)), після \(try score(learner(ba), b) + score(learner(bb), a)) з \(all.count)")
    base.dateExamples = all.map(\.e)
    let e = JSONEncoder(); e.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    try e.encode(base).write(to: seed)
} }
