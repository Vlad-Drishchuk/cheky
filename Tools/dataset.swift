import AppKit
import CryptoKit
// Датасет чеків: add <тека з фото> <датасет> | check <датасет>. Нічого не надсилає.
//  фото/<id>.<тип>     — оригінал; id — відбиток файлу, тож однакове фото двічі не потрапить
//  підписи/<id>.json   — що на фото насправді й що прочитала програма. Окремий файл на фото, щоб кілька людей не заважали одне одному
//  обрізані/<id>-<n>.jpg — як програма обрізала, для перегляду
struct Labels: Codable, Equatable {
    var date: String, supplier: String, amount: String, purpose: String, verdict: String
    var list: [String] { [date, supplier, amount, purpose, verdict] }
}
struct Entry: Codable {
    var photo: String, source: String
    var truth: [Labels]? // чеки на фото, як є насправді; nil — ще не звірено; порожнє поле — на фото не видно
    var read: [Labels]
    var text: [[String]]
    var note: String?
}
@main struct Dataset {
    static let fm = FileManager.default
    static func labels(_ r: Reading) -> Labels {
        Labels(date: r.date.map(Naming.screen.string) ?? "", supplier: r.supplier, amount: r.amount, purpose: r.purpose,
               verdict: r.verdict.map { $0.level == .good ? "good" : $0.level == .check ? "check" : "bad" } ?? "")
    }
    static func write(_ e: Entry, _ url: URL) throws {
        let j = JSONEncoder(); j.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try j.encode(e).write(to: url, options: .atomic)
    }
    static func entries(_ dir: URL) -> [(URL, Entry)] {
        ((try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == "json" }.sorted { $0.path < $1.path }
            .compactMap { u in (try? JSONDecoder().decode(Entry.self, from: Data(contentsOf: u))).map { (u, $0) } }
    }
    static func main() throws {
        let a = CommandLine.arguments, root = URL(fileURLWithPath: a.last!)
        let photos = root.appendingPathComponent("фото"), notes = root.appendingPathComponent("підписи"), crops = root.appendingPathComponent("обрізані")
        let learner = Learner(url: nil, seed: URL(fileURLWithPath: "Sources/seed.json")) // без твого навчання, щоб перевірка була чесна
        // Якщо поруч лежить підготовлена спільна модель, перевіряємо вже з нею.
        if let f = try? Data(contentsOf: URL(fileURLWithPath: "Shared/model.json")), let key = try? String(contentsOfFile: "UPDATE_KEY.pub", encoding: .utf8),
           let m = Share.openModel(f, publicKey: key.trimmingCharacters(in: .whitespacesAndNewlines)) { learner.setModel(m); print("разом зі спільною моделлю") }
        if a[1] == "check" { return check(photos, notes, learner) }
        for d in [photos, notes, crops] { try fm.createDirectory(at: d, withIntermediateDirectories: true) }
        var seen = Set(try fm.contentsOfDirectory(atPath: notes.path).map { String($0.prefix(12)) }), added = 0
        let files = (fm.enumerator(at: URL(fileURLWithPath: a[2]), includingPropertiesForKeys: nil, options: .skipsHiddenFiles)?.allObjects as? [URL] ?? [])
            .filter { ["jpg", "jpeg", "png", "heic", "pdf"].contains($0.pathExtension.lowercased()) }.sorted { $0.path < $1.path }
        for f in files {
            autoreleasepool {
                do {
                    let id = SHA256.hash(data: try Data(contentsOf: f)).map { String(format: "%02x", $0) }.joined().prefix(12).description
                    guard seen.insert(id).inserted else { print("вже є:", f.lastPathComponent); return }
                    let list = try Imaging.receipts(in: f, learner: learner).map { $0.compactMap(\.scan) }, name = id + "." + f.pathExtension.lowercased()
                    for (n, scans) in list.enumerated() { for (p, s) in scans.enumerated() { try s.jpeg.write(to: crops.appendingPathComponent("\(id)-\(n + 1)\(p == 0 ? "" : "-\(p + 1)").jpg")) } }
                    if !fm.fileExists(atPath: photos.appendingPathComponent(name).path) { try fm.copyItem(at: f, to: photos.appendingPathComponent(name)) }
                    let e = Entry(photo: name, source: f.lastPathComponent, read: list.map { labels(Imaging.read($0, learner: learner)) }, text: list.map { $0.flatMap(\.rows) })
                    try write(e, notes.appendingPathComponent(id + ".json")); added += 1
                    print(f.lastPathComponent, "→", id, e.read.map { $0.list.joined(separator: " | ") })
                } catch { print("не прочиталось:", f.lastPathComponent, error.localizedDescription) }
            }
        }
        print("додано фото: \(added), усього: \(entries(notes).count)")
    }
    /// Читає звірені фото нинішньою програмою і порівнює з підписами.
    static func check(_ photos: URL, _ notes: URL, _ learner: Learner) {
        let all = entries(notes), names = ["дата", "постачальник", "сума", "призначення", "для звіту"]
        var right = [0, 0, 0, 0, 0], of = right, split = 0, done = 0
        for (_, e) in all {
            guard let truth = e.truth else { continue }
            autoreleasepool {
                done += 1
                var got = ((try? Imaging.receipts(in: photos.appendingPathComponent(e.photo), learner: learner)) ?? []).map { labels(Imaging.read($0.compactMap(\.scan), learner: learner)).list }
                if got.count == truth.count { split += 1 } else { print("\(e.source): чеків \(got.count), а має бути \(truth.count)") }
                for want in truth.map(\.list) {
                    func same(_ g: [String]) -> [Bool] { names.indices.map { g[$0].lowercased() == want[$0].lowercased() } }
                    let best = got.indices.max { same(got[$0]).filter { $0 }.count < same(got[$1]).filter { $0 }.count }
                    let g = best.map { got.remove(at: $0) } ?? ["", "", "", "", ""], ok = same(g)
                    for i in names.indices where !want[i].isEmpty {
                        of[i] += 1
                        if ok[i] { right[i] += 1 } else { print("\(e.source) \(names[i]): «\(g[i])», а має бути «\(want[i])»") }
                    }
                }
            }
        }
        print("звірено фото \(done) з \(all.count)")
        if done > 0 { print("поділ на чеки: \(split) з \(done)"); for i in names.indices { print("\(names[i]): \(right[i]) з \(of[i])") } }
    }
}
