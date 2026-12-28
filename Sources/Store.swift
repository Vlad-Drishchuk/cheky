import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct Item: Identifiable {
    enum Phase: Equatable { case waiting, ready, failed(String) }
    let id = UUID()
    var parts: [Part]
    var at = 0 // яку сторінку видно
    var phase: Phase = .waiting
    var reading = Reading()
    var supplier = ""
    var supplierEdited = false
    var dateText = ""
    var dateEdited = false
    var amount = ""
    var amountEdited = false
    var purpose = ""
    var purposeEdited = false
    var savedURL: URL? { didSet { if let savedURL { lastURL = savedURL } } }
    private(set) var lastURL: URL? // попередній файл цього чека, якщо його вже зберігали

    init(url: URL) { parts = [Part(url: url)] }
    init(parts: [Part]) { self.parts = parts }

    var part: Part { parts[at] }
    var url: URL { parts[0].url }
    var scans: [Scan] { parts.compactMap(\.scan) }
    var date: Date? { Naming.parse(dateText) }
    var needsDate: Bool { phase == .ready && date == nil }
    var checkAmount: Bool { !amountEdited && !amount.isEmpty && reading.amountIsUncertain }
    var reportRow: String? { date.map { Report.row($0, supplier, purpose) } }
    var stub: Stub { Stub(date: date.map(Naming.screen.string) ?? "", supplier: supplier, amount: amount, stamp: reading.stamp) }
    var checkDate: Bool { !dateEdited && date != nil && reading.dateIsUncertain }
}

@MainActor
final class Store: ObservableObject {
    static let shared = Store()

    @Published var items: [Item] = [] { didSet { twins = nil; keepSoon() } }
    @Published var selection: UUID?
    @Published var editingCrop = false
    @Published var copied: String? // що саме щойно скопійовано
    var pasteboard = NSPasteboard.general
    @Published var notice: String?
    @Published var warmingUp = true
    @Published var learned: (receipts: Int, crops: Int, shops: Int)
    @Published var folder: URL? {
        didSet { UserDefaults.standard.set(folder?.path, forKey: "folder"); findSaved() }
    }
    /// Увімкнено — програма сама кладе PDF у папку місяця. Інакше — у підпапку `sub` або просто в папку.
    @Published private(set) var byMonth = UserDefaults.standard.object(forKey: "byMonth") as? Bool ?? true {
        didSet { UserDefaults.standard.set(byMonth, forKey: "byMonth") }
    }
    @Published private(set) var sub: String? = UserDefaults.standard.string(forKey: "sub") {
        didSet { UserDefaults.standard.set(sub, forKey: "sub") }
    }
    @Published private(set) var subs: [String] = []
    var place: URL? { folder.map(Months.base) }
    func target(_ d: Date) -> URL? {
        guard let place else { return nil }
        return byMonth ? Months.folder(for: d, chosen: place) : sub.map { place.appendingPathComponent($0) } ?? place
    }
    /// «Зберегти всі» спершу показує, куди: клік по папці одразу зберігає.
    @Published var choosing = false
    func askWhere() {
        guard !unsaved.isEmpty else { return }
        if place == nil { save(unsaved) } else { findSubs(); choosing = true }
    }
    func saveByMonth() { byMonth = true; sub = nil }
    func save(into name: String?) { byMonth = false; sub = name }
    /// Папку місяця вибрали навмисно — туди й зберігаємо.
    func pick(_ u: URL) {
        if Months.base(u) != u { folder = Months.base(u); save(into: u.lastPathComponent) }
        else { folder = u; if !byMonth { sub = nil } }
    }
    func findSubs() {
        subs = place.map(Months.subfolders) ?? []
        if let s = sub, let place, !FileManager.default.fileExists(atPath: place.appendingPathComponent(s).path) {
            sub = nil
            notice = "Папки «\(s)» вже немає. PDF підуть просто в «\(place.lastPathComponent)»"
        }
    }
    @discardableResult
    func newSub() -> Bool {
        let a = NSAlert(), field = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        a.messageText = "Нова підпапка"
        a.informativeText = "З'явиться в «\(place?.lastPathComponent ?? "")»."
        a.accessoryView = field
        a.addButton(withTitle: "Створити"); a.addButton(withTitle: "Скасувати")
        a.window.initialFirstResponder = field
        return a.runModal() == .alertFirstButtonReturn && makeSub(field.stringValue)
    }
    @discardableResult
    func makeSub(_ typed: String) -> Bool {
        // «/» у назві на диску пишеться як «:», а крапка на початку сховала б папку.
        let name = String(typed.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "/", with: ":").drop { $0 == "." })
        guard let place, !name.isEmpty else { return false }
        do {
            try FileManager.default.createDirectory(at: place.appendingPathComponent(name), withIntermediateDirectories: true)
            save(into: name); findSubs()
            return true
        } catch { notice = "Папку не створено: \(error.localizedDescription)"; return false }
    }

    private(set) var learner = Learner(url: Learner.defaultURL, seed: Bundle.main.url(forResource: "seed", withExtension: "json"))
    let session = Session(dir: Learner.defaultURL.deletingLastPathComponent().appendingPathComponent("Session"))
    @Published private(set) var saved: [URL: Stub] = [:] { didSet { twins = nil } } // чеки у збережених PDF, щоб помітити повтор
    private let queue = DispatchQueue(label: "receipts", qos: .userInitiated)

    init() {
        learned = learner.summary
        if let p = UserDefaults.standard.string(forKey: "folder"), FileManager.default.fileExists(atPath: p) { folder = URL(fileURLWithPath: p) }
        loadShared()
        Share.shared.watch()
        restore()
        findSaved()
        // Перший запуск: macOS готує модель розпізнавання близько хвилини, тож починаємо одразу.
        queue.async {
            if let c = CGContext(data: nil, width: 900, height: 900, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                 bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue), let img = c.makeImage() { _ = try? OCR.read(img) }
            DispatchQueue.main.async { self.warmingUp = false }
        }
    }

    // MARK: Список, що не губиться

    private func restore() {
        let old = session.load(learner)
        session.clean(old)
        items = old.filter { $0.phase == .ready }
        for it in old where it.phase == .waiting { enqueue(it) }
        selection = items.first?.id
        if !old.isEmpty { notice = "Повернуто незбережених чеків: \(old.count)" }
    }
    private var keeping = false
    /// Правок буває багато поспіль, тож пишемо на диск раз на секунду.
    private func keepSoon() {
        guard !keeping else { return }
        keeping = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.keeping = false; self.session.save(self.items) }
    }
    func quitting() { session.save(items, wait: true); session.clean(items) }

    private func loadShared() {
        Share.load(into: { self.learner }) { self.objectWillChange.send() }
    }

    var learnedSize: String { ByteCountFormatter.string(fromByteCount: Int64(learner.bytes), countStyle: .file) }
    var builtIn: (shops: Int, examples: Int) { learner.builtIn }
    var selected: Item? { items.first { $0.id == selection } }
    var unsaved: [Item] { items.filter { $0.phase == .ready && $0.savedURL == nil } }
    enum Twin { case item(Item), file(URL) }
    private var twins: [UUID: Twin]?
    /// Такий самий чек, доданий раніше: у списку вище або вже збережений.
    func twin(_ it: Item) -> Twin? {
        if let twins { return twins[it.id] }
        var found: [UUID: Twin] = [:]
        let list = items.filter { $0.phase == .ready && !$0.scans.isEmpty }, stubs = list.map(\.stub)
        let mine = Set(items.compactMap { ($0.savedURL ?? $0.lastURL)?.standardizedFileURL }) // PDF зі списку вже перевірені вище
        let others = saved.filter { !mine.contains($0.key) }.sorted { $0.key.path < $1.key.path }
        for (i, s) in stubs.enumerated() {
            if let j = stubs[..<i].firstIndex(where: { $0.same(s) }) { found[list[i].id] = .item(list[j]) }
            else if let f = others.first(where: { $0.value.same(s) }) { found[list[i].id] = .file(f.key) }
        }
        twins = found
        return found[it.id]
    }
    var pending: Int { items.filter { $0.phase == .waiting }.count }

    func update(_ id: UUID, _ change: (inout Item) -> Void) {
        if let i = items.firstIndex(where: { $0.id == id }) { change(&items[i]) }
    }

    // MARK: Додавання

    /// Перед першими фото питаємо про спільну базу; самі фото чекають на відповідь.
    @Published var asking = false
    private var afterAnswer: [() -> Void] = []
    private func ask(then go: @escaping () -> Void) { afterAnswer.append(go); asking = true }
    func answered() {
        Share.shared.asked = true
        for s in learner.confirmed { Share.shared.offer(keys: s.keys, name: Latin.name(s.name), purpose: s.purpose ?? "") }
        Task { await Share.shared.count() }
        let go = afterAnswer
        afterAnswer = []
        go.forEach { $0() }
    }

    func openPanel() {
        guard !asking else { return }
        guard Share.shared.asked else { return ask { self.openPanel() } }
        let p = NSOpenPanel()
        p.allowedContentTypes = [.image, .pdf]
        p.allowsMultipleSelection = true
        p.canChooseDirectories = true
        p.prompt = "Додати"
        if p.runModal() == .OK { add(p.urls) }
    }

    func add(_ urls: [URL]) {
        guard Share.shared.asked, !asking else { return ask { self.add(urls) } }
        var files: [URL] = []
        for u in urls {
            if (try? u.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
                files += ((try? FileManager.default.contentsOfDirectory(at: u, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? [])
                    .filter { f in UTType(filenameExtension: f.pathExtension).map { $0.conforms(to: .image) || $0.conforms(to: .pdf) } ?? false }
                    .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
            } else { files.append(u) }
        }
        notice = nil
        for f in files { enqueue(Item(url: f)) }
    }

    private func enqueue(_ item: Item) {
        items.append(item)
        if selection == nil { selection = item.id }
        let learner = learner, session = session
        // Копіюємо поза чергою розпізнавання, щоб уже за мить усі додані фото були в безпеці.
        copying.async {
            let url = session.keep(item.url)
            DispatchQueue.main.async { self.update(item.id) { if $0.phase == .waiting { $0.parts[0].url = url } }; self.read(item.id, url, learner) }
        }
    }
    private let copying = DispatchQueue(label: "copying", qos: .userInitiated)
    private func read(_ id: UUID, _ url: URL, _ learner: Learner) {
        queue.async {
            let result = Result { try autoreleasepool { try Imaging.receipts(in: url, learner: learner) } }
            DispatchQueue.main.async { self.finish(id, result) }
        }
    }

    private func finish(_ id: UUID, _ result: Result<[[Part]], Error>) {
        guard let at = items.firstIndex(where: { $0.id == id }) else { return }
        switch result {
        case .failure(let e): items[at].phase = .failed(e.localizedDescription)
        case .success(let list):
            for (n, parts) in list.enumerated() {
                if n == 0 { items[at].parts = parts; refresh(&items[at]) }
                else { var it = Item(parts: parts); refresh(&it); items.insert(it, at: at + n) }
            }
        }
    }

    /// Перечитує дату й постачальника з усіх сторінок, не чіпаючи виправлене вручну.
    private func refresh(_ it: inout Item) {
        it.phase = .ready
        it.savedURL = nil
        it.at = min(it.at, it.parts.count - 1)
        guard !it.scans.isEmpty else { return }
        it.reading = Imaging.read(it.scans, learner: learner)
        if !it.supplierEdited { it.supplier = it.reading.supplier }
        if !it.amountEdited { it.amount = it.reading.amount }
        if !it.purposeEdited { it.purpose = it.reading.purpose }
        if !it.dateEdited { it.dateText = it.reading.date.map(Naming.screen.string) ?? "" }
    }

    // MARK: Правки

    func applyCrop(_ id: UUID, _ quad: Quad) {
        editingCrop = false
        guard let it = items.first(where: { $0.id == id }), quad != it.part.quad || it.part.scan == nil else { return }
        learner.learnCrop(it.part.candidates, truth: quad)
        learned = learner.summary
        update(id) { $0.parts[$0.at].quad = quad; $0.parts[$0.at].cropEdited = true }
        rescan(id, turns: nil)
    }

    func rotate(_ id: UUID) {
        guard let t = items.first(where: { $0.id == id })?.part.scan?.turns else { return }
        rescan(id, turns: t + 1)
    }

    private func rescan(_ id: UUID, turns: Int?) {
        guard let part = items.first(where: { $0.id == id })?.part else { return }
        update(id) { $0.phase = .waiting }
        let learner = learner
        queue.async {
            let r = Result { () throws -> Scan in
                try autoreleasepool { try Imaging.scan(Imaging.load(part.url, page: part.page), quad: part.quad, turns: turns, learner: learner) }
            }
            DispatchQueue.main.async {
                self.update(id) { it in
                    switch r {
                    case .success(let s):
                        if let i = it.parts.firstIndex(where: { $0.id == part.id }) { it.parts[i].scan = s }
                        self.refresh(&it)
                    case .failure(let e): it.phase = .failed(e.localizedDescription)
                    }
                }
            }
        }
    }

    /// Якщо програма не помітила ще один чек на тому самому фото.
    func addAnother(from id: UUID) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        var it = Item(parts: [Part(url: items[i].part.url, page: items[i].part.page, quad: .inset)])
        it.phase = .ready
        items.insert(it, at: i + 1)
        selection = it.id
        editingCrop = true
    }

    /// Кожна сторінка стає окремим чеком.
    func split(_ id: UUID) {
        guard let i = items.firstIndex(where: { $0.id == id }), items[i].parts.count > 1, items[i].phase == .ready else { return }
        let new = items[i].parts.map { p -> Item in var it = Item(parts: [p]); refresh(&it); return it }
        editingCrop = false
        items.replaceSubrange(i...i, with: new)
        selection = new[0].id
    }

    func canJoin(_ id: UUID) -> Bool {
        guard let i = items.firstIndex(where: { $0.id == id }), i > 0 else { return false }
        return items[i].phase == .ready && items[i - 1].phase == .ready && !items[i].scans.isEmpty && !items[i - 1].scans.isEmpty
    }

    /// Довгий чек, знятий частинами: приєднати до попереднього в списку.
    func join(_ id: UUID) {
        guard canJoin(id), let i = items.firstIndex(where: { $0.id == id }) else { return }
        editingCrop = false
        items[i - 1].parts += items[i].parts
        refresh(&items[i - 1])
        items.remove(at: i)
        selection = items[i - 1].id
    }

    func remove(_ id: UUID) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        items.remove(at: i)
        editingCrop = false
        if selection == id { selection = items.isEmpty ? nil : items[min(i, items.count - 1)].id }
    }

    /// Незбережене зникне разом із правками, тож про нього перепитуємо.
    func askClear() {
        let lost = items.filter { $0.savedURL == nil }.count
        if lost > 0 {
            let a = NSAlert()
            a.messageText = "Очистити весь список?"
            a.informativeText = "Не збережено чеків: \(lost). Вони зникнуть зі списку разом із правками. Твої фото й збережені PDF залишаться."
            a.addButton(withTitle: "Скасувати")
            a.addButton(withTitle: "Очистити").hasDestructiveAction = true
            guard a.runModal() == .alertSecondButtonReturn else { return }
        }
        clear()
    }
    func clear() { editingCrop = false; selection = nil; items = []; notice = nil }

    func clearSaved() {
        items.removeAll { $0.savedURL != nil }
        if selected == nil { selection = items.first?.id }
        notice = nil
    }

    func copy(_ text: String, as what: String) {
        guard !text.isEmpty else { return }
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        copied = what
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { if self.copied == what { self.copied = nil } }
    }

    /// Готові чеки за датою, як вони підуть у звіт.
    var reportItems: [Item] { items.filter { $0.phase == .ready && $0.date != nil }.sorted { $0.date! < $1.date! } }
    func copyReport(_ list: [Item], as what: String) { copy(list.compactMap(\.reportRow).joined(separator: "\n"), as: what) }

    // MARK: Збереження

    @discardableResult
    func chooseFolder() -> Bool {
        let p = NSOpenPanel()
        p.canChooseDirectories = true
        p.canChooseFiles = false
        p.canCreateDirectories = true
        p.prompt = "Вибрати"
        p.message = "Де зберігати PDF?"
        p.directoryURL = place
        guard p.runModal() == .OK, let u = p.url else { return false }
        pick(u)
        return true
    }

    func save(_ list: [Item]) {
        let ready = list.filter { $0.phase == .ready && !$0.scans.isEmpty }
        // Коли зберігають усе разом, повтори лишаємо в списку. Якщо це справді різні чеки, їх зберігають окремо.
        let twins = list.count > 1 ? ready.filter { twin($0) != nil } : []
        let dated = ready.filter { r in r.date != nil && !twins.contains { $0.id == r.id } }
        if dated.isEmpty {
            if let first = twins.first { selection = first.id; notice = "Ці чеки вже є. Якщо вони різні, збережіть кожен окремо" }
            else if let first = ready.first { selection = first.id; notice = "Впишіть дату, щоб зберегти чек" }
            return
        }
        // Папку могли видалити або від'єднати диск — питаємо, куди тепер.
        guard place.map({ FileManager.default.fileExists(atPath: $0.path) }) ?? false || chooseFolder() else { return }
        findSubs()
        var done = 0
        for it in dated {
            guard let date = it.date else { continue }
            do {
                let month = target(date)!
                try FileManager.default.createDirectory(at: month, withIntermediateDirectories: true)
                let card = Card(date: date, supplier: it.supplier, purpose: it.purpose, amount: it.amount, verdict: it.reading.verdict, check: it.checkAmount, stamp: it.stub.stamp)
                let data = try Imaging.pdf(it.scans, title: it.supplier, keywords: card.keywords)
                // Виправили вже збережений чек: старий файл — у Смітник, щоб не лишався дублікат.
                // Новий PDF спершу пишемо окремо: якщо місця нема, старий лишиться на місці.
                let ready = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".pdf")
                try data.write(to: ready)
                defer { try? FileManager.default.removeItem(at: ready) }
                if let old = it.lastURL, FileManager.default.fileExists(atPath: old.path) { try FileManager.default.trashItem(at: old, resultingItemURL: nil) }
                let url = Naming.freeURL(for: date, it.supplier, in: month)
                try FileManager.default.moveItem(at: ready, to: url)
                update(it.id) { $0.savedURL = url }
                teach(it, date)
                done += 1
            } catch {
                selection = it.id
                notice = "Не збережено: \(error.localizedDescription)"
                return
            }
        }
        learned = learner.summary
        findSaved()
        let missing = ready.filter { $0.date == nil }.count, wrong = dated.filter { $0.reading.verdict?.level == .bad }.count
        notice = missing == 0 ? "Збережено PDF: \(done)" : "Збережено PDF: \(done). Без дати лишилося: \(missing)"
        if wrong > 0 { notice! += ". Не годиться для звіту: \(wrong)" }
        if !twins.isEmpty { notice! += ". Схоже на повтор, не збережено: \(twins.count)"; selection = twins[0].id }
        if missing > 0 { selection = ready.first { $0.date == nil }?.id }
    }

    /// Чеки, які вже лежать у папці, щоб помітити повтор.
    func findSaved() {
        findSubs()
        guard let folder else { return saved = [:] }
        DispatchQueue.global(qos: .utility).async {
            var found: [URL: Stub] = [:]
            for f in Months.files(folder).map(\.standardizedFileURL) { if let s = Card(pdf: f)?.stub { found[f] = s } }
            DispatchQueue.main.async { if self.folder == folder { self.saved = found } }
        }
    }

    /// Збережений чек — підтверджений приклад для навчання.
    private func teach(_ it: Item, _ date: Date) {
        let r = it.reading
        let c = Parser.calendar.dateComponents([.day, .month], from: date)
        let hit = r.dateHits.first { Parser.calendar.isDate($0.date, inSameDayAs: date) }
        // Користувач поміняв місяць і день місцями — запам'ятовуємо порядок для цього магазину.
        let swapped = r.dateHits.first {
            let h = Parser.calendar.dateComponents([.day, .month], from: $0.date)
            return hit == nil && h.day == c.month && h.month == c.day && $0.dayFirst != nil
        }
        learner.learnShop(keys: r.keys, header: r.header, name: it.supplier, dayFirst: swapped.map { !$0.dayFirst! } ?? hit?.dayFirst, purpose: it.purpose)
        learner.learnPurpose(kind: r.kind, keys: r.keys, text: it.purpose, edited: it.purposeEdited)
        let word = it.purpose.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !Share.isBank(it.scans.flatMap(\.rows)) {
            Share.shared.offer(keys: r.keys, name: it.supplier, purpose: word)
            Share.shared.teach(.date, Learner.dateExample(r.dateHits, truth: date))
            for p in it.parts { Share.shared.teach(.crop, Learner.cropExample(p.candidates, truth: p.quad)) }
        }
        learner.learnDate(r.dateHits, truth: date)
        for p in it.parts where !p.cropEdited { learner.learnCrop(p.candidates, truth: p.quad) }
        learner.noteConfirmed()
    }

    func forget() {
        let a = NSAlert()
        a.messageText = "Забути все навчене?"
        a.informativeText = "Програма забуде твої виправлення обрізки, дат і назв. Збережені PDF залишаться."
        a.addButton(withTitle: "Скасувати")
        a.addButton(withTitle: "Забути").hasDestructiveAction = true
        guard a.runModal() == .alertSecondButtonReturn else { return }
        try? FileManager.default.removeItem(at: Learner.defaultURL)
        learner = Learner(url: Learner.defaultURL, seed: Bundle.main.url(forResource: "seed", withExtension: "json"))
        learned = learner.summary
        loadShared()
    }
}
