import Foundation
// Вчить спільну модель на прикладах із бази.
// Аргументи: seed.json, куди записати ваги, потім сторінки відповіді Firestore.
struct Page: Decodable {
    struct Value: Decodable { var stringValue: String? }
    struct Doc: Decodable { var name: String; var fields: [String: Value] }
    var documents: [Doc]?
}
@main struct Teach { static func main() throws {
    let a = CommandLine.arguments
    let base = try JSONDecoder().decode(Learner.Base.self, from: Data(contentsOf: URL(fileURLWithPath: a[1])))
    var all: [String: [String: [String: [Learner.Example]]]] = [:] // вид → місяць → комп'ютер → приклади
    for f in a.dropFirst(3) {
        for d in try JSONDecoder().decode(Page.self, from: Data(contentsOf: URL(fileURLWithPath: f))).documents ?? [] {
            let id = (d.name as NSString).lastPathComponent.components(separatedBy: "_")
            guard id.count == 4, let x = d.fields["x"]?.stringValue, let best = d.fields["best"]?.stringValue.flatMap({ Int($0) }) else { continue }
            let rows = x.components(separatedBy: ";").map { $0.components(separatedBy: ",").compactMap { Double($0) } }
            guard rows.count > 1, rows.allSatisfy({ $0.count == 6 }), rows.indices.contains(best) else { continue }
            all[id[0], default: [:]][id[1], default: [:]][id[2], default: []].append(.init(x: rows, best: best))
        }
    }
    /// Ваги для програми; nil — прикладів замало або стало гірше, тоді програма лишається при вбудованих.
    func learn(_ title: String, _ kind: String, _ start: [Double], _ own: [Learner.Example]) -> [Double]? {
        // Номер комп'ютера щомісяця інший, тож різних людей видно лише в межах одного місяця. Беремо найповніший.
        func size(_ m: [String: [Learner.Example]]) -> Int { m.values.reduce(0) { $0 + $1.count } }
        let months = (all[kind] ?? [:]).sorted { $0.key > $1.key }
        let enough = months.filter { $0.value.count >= 3 && size($0.value) >= 30 }
        guard let month = (enough.isEmpty ? months : enough).max(by: { ($0.value.count, size($0.value)) < ($1.value.count, size($1.value)) }) else { print("\(title): прикладів ще немає"); return nil }
        let people = month.value.sorted { $0.key < $1.key }.map(\.value), n = size(month.value)
        print("\(title), \(month.key): прикладів \(n), комп'ютерів \(people.count)")
        guard !enough.isEmpty else { print("  замало: треба від 30 прикладів і 3 комп'ютерів за один місяць"); return nil }
        func right(_ e: [Learner.Example], _ w: [Double]) -> Int { e.filter { Learner.pick($0.x, w) == $0.best }.count }
        // Перевіряємо на комп'ютерах, яких модель не бачила під час навчання.
        let plain = Learner.fit(start, own), half = (0...1).map { h in people.enumerated().filter { $0.offset % 2 == h }.flatMap(\.element) }
        let taught = (0...1).map { Learner.fit(Learner.fit(start, half[1 - $0]), own) }
        let was = people.map { right($0, plain) }, now = people.enumerated().map { right($0.element, taught[$0.offset % 2]) }
        let before = was.reduce(0, +), after = now.reduce(0, +)
        // Одна людина з неправильними даними не має вирішувати за всіх.
        let better = zip(was, now).filter { $0 < $1 }.count, worse = zip(was, now).filter { $0 > $1 }.count
        print("  на незнайомих комп'ютерах правильно: було \(before), стало \(after) з \(n)")
        print("  комп'ютерів, де стало краще: \(better), гірше: \(worse)")
        guard after > before, better >= 2, better > worse else { print("  не краще хоча б у двох користувачів, тож не змінюємо"); return nil }
        return Learner.fit(start, half[0] + half[1])
    }
    let model = Learner.Model(crop: learn("Обрізка", "crop", Learner.cropStart, base.cropExamples), date: learn("Дата", "date", Learner.dateStart, base.dateExamples))
    guard model != Learner.Model(), model.isSane else { print("Готової моделі ще немає"); return }
    let j = JSONEncoder(); j.outputFormatting = [.sortedKeys]
    try j.encode(model).write(to: URL(fileURLWithPath: a[2]))
} }
