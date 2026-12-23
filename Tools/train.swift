import Foundation
// Доповнює Sources/seed.json прикладами дат із папок з чеками, названими MM/DD/YY.
// У файл ідуть лише числа (де на чеку стоїть дата), без тексту, назв і самих дат.
@main struct Train { static func main() throws {
    let seed = URL(fileURLWithPath: CommandLine.arguments[1])
    var base = try JSONDecoder().decode(Learner.Base.self, from: Data(contentsOf: seed))
    base.dateExamples = []
    let l = Learner(url: nil, seed: seed)
    var good = 0, all = 0
    for dir in CommandLine.arguments.dropFirst(2) {
        for u in try FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: dir), includingPropertiesForKeys: nil).sorted(by: { $0.path < $1.path }) where u.pathExtension.lowercased() == "pdf" {
            let name = u.deletingPathExtension().lastPathComponent
            guard let g = Parser.groups(#"^(\d\d)[.:\-](\d\d)[.:\-](\d{4}|\d\d)"#, name).first, let truth = Naming.parse("\(g[1])/\(g[2])/\(g[3])"),
                  let r = try? Imaging.receipts(in: u, learner: l), r.count == 1 else { print("skip", name); continue }
            let x = Imaging.read(r[0].compactMap(\.scan), learner: l)
            let ok = x.date.map { Parser.calendar.isDate($0, inSameDayAs: truth) } ?? false
            all += 1; if ok { good += 1 }
            print(ok ? "ok " : "BAD", name, "|", x.supplier)
            if x.dateHits.count > 1, let best = x.dateHits.firstIndex(where: { Parser.calendar.isDate($0.date, inSameDayAs: truth) }) {
                base.dateExamples.append(.init(x: x.dateHits.map(\.features), best: best))
            }
        }
    }
    let e = JSONEncoder(); e.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    try e.encode(base).write(to: seed)
    print("дати: \(good)/\(all), прикладів: \(base.dateExamples.count)")
} }
