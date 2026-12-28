import CryptoKit
import Foundation
import Network

/// Спільне навчання. Вимкнене, доки людина сама не поставить галочку.
/// Дві окремі галочки: «загальна база» надсилає код ЄДРПОУ компанії, її назву і загальне призначення зі списку Purpose.shareable;
/// «модель» — лише числові ознаки дат і рамок. ФОП, імена, суми, самі дати, текст, банківські квитанції і самі чеки — ніколи.
final class Share: ObservableObject {
    struct Entry: Codable, Equatable { var code: String; var name: String; var purpose: String? }

    static let shared = Share(defaults: .standard)
    static let database = "projects/cheky-receipts/databases/(default)/documents"

    private let defaults: UserDefaults
    var post: (URLRequest) async throws -> Int = { r in
        let (_, answer) = try await URLSession.shared.data(for: r)
        return (answer as? HTTPURLResponse)?.statusCode ?? 0
    }
    init(defaults: UserDefaults) { self.defaults = defaults; isOn = defaults.bool(forKey: "share"); isTeaching = defaults.bool(forKey: "shareLearn"); isCounted = defaults.object(forKey: "counted") as? Bool ?? true }

    @Published var isOn: Bool {
        didSet { defaults.set(isOn, forKey: "share"); if !isOn { waiting = [] } }
    }
    /// Допомагати вчити модель. Окрема згода, бо числа беруться з власних чеків людини.
    @Published var isTeaching: Bool {
        didSet { defaults.set(isTeaching, forKey: "shareLearn"); if !isTeaching { lessons = [] } }
    }
    /// Лічильник користувачів: раз на день випадковий номер цього місяця і версія програми. До відповіді у вікні нічого не йде.
    @Published var isCounted: Bool { didSet { defaults.set(isCounted, forKey: "counted") } }
    /// Чи людина вже відповіла про спільну базу. Питаємо один раз, перед першими фото.
    var asked: Bool {
        // «3»: з 1.11 є окрема галочка про модель, тож тих, хто вже відповів, питаємо ще раз. Їхні галочки лишаються, як були.
        get { defaults.bool(forKey: "shareAsked3") }
        set { defaults.set(newValue, forKey: "shareAsked3") }
    }
    /// Ще не надіслане. Лежить на диску, тож переживає і відсутність інтернету, і закриття програми.
    private(set) var waiting: [Entry] {
        get { defaults.data(forKey: "shareWaiting").flatMap { try? JSONDecoder().decode([Entry].self, from: $0) } ?? [] }
        set { objectWillChange.send(); defaults.set(try? JSONEncoder().encode(newValue), forKey: "shareWaiting") }
    }

    /// Приклад для моделі: по шість чисел на кожну знайдену дату чи рамку і номер правильної.
    struct Lesson: Codable, Equatable { var id: String; var x: String; var best: String }
    private(set) var lessons: [Lesson] {
        get { defaults.data(forKey: "lessonsWaiting").flatMap { try? JSONDecoder().decode([Lesson].self, from: $0) } ?? [] }
        set { objectWillChange.send(); defaults.set(try? JSONEncoder().encode(newValue), forKey: "lessonsWaiting") }
    }

    // MARK: Що можна надсилати

    /// Контрольна цифра коду ЄДРПОУ за першими сімома.
    static func control(_ seven: String) -> Int? {
        let d = seven.compactMap(\.wholeNumberValue)
        guard d.count == 7, let n = Int(seven) else { return nil }
        let w = (3_000_000...6_000_000).contains(n) ? [7, 1, 2, 3, 4, 5, 6] : [1, 2, 3, 4, 5, 6, 7]
        var s = zip(d, w).reduce(0) { $0 + $1.0 * $1.1 } % 11
        if s == 10 { s = zip(d, w).reduce(0) { $0 + $1.0 * ($1.1 + 2) } % 11 }
        return s % 10
    }
    /// Код юридичної особи з номерів чека. 10 цифр — це людина або каса, їх не беремо.
    static func code(_ keys: [String]) -> String? {
        for k in keys where k.allSatisfy(\.isNumber) && (k.count == 8 || k.count == 12) {
            let seven = String(k.prefix(7))
            guard let c = control(seven) else { continue }
            if k.count == 8 { if k == seven + "\(c)" { return k }; continue }
            // Податковий номер платника ПДВ: остання цифра теж контрольна, тож випадкове число не пройде.
            let sum = zip(k.compactMap(\.wholeNumberValue), [11, 13, 17, 19, 23, 29, 31, 37, 41, 43, 47]).reduce(0) { $0 + $1.0 * $1.1 }
            if sum % 11 % 10 == k.last?.wholeNumberValue { return seven + "\(c)" }
        }
        return nil
    }
    /// Те саме правило стоїть і в базі (firestore.rules).
    static func entry(keys: [String], name: String, purpose: String = "") -> Entry? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard name.count <= 80, name.range(of: #"^(TOV|AT|PRAT|PAT|DP|PII|KP) [A-Za-z0-9 "&.,+()/-]{2,}$"#, options: .regularExpression) != nil,
              let code = code(keys) else { return nil }
        return Entry(code: code, name: name, purpose: Purpose.shareable.contains(purpose) ? purpose : nil)
    }

    /// Квитанції й перекази не надсилаємо зовсім, навіть коли отримувач — фірма.
    static func isBank(_ rows: [String]) -> Bool {
        rows.contains { $0.range(of: #"^\s*(отримувач|одержувач|платник|відправник)|квитанці|платіжн\p{L}* (інструкц|доручен)|призначення платежу|UA\d{2} ?\d{4}"#, options: [.regularExpression, .caseInsensitive]) != nil }
    }

    /// «1,0,0.25,…;0,1,…»: лише числа від 0 до 1.99, заокруглені до сотих. Те саме правило стоїть у firestore.rules.
    static func numbers(_ x: [[Double]]) -> String? {
        guard (2...12).contains(x.count), x.allSatisfy({ $0.count == 6 && $0.allSatisfy(\.isFinite) }) else { return nil }
        return x.map { row in
            row.map { v -> String in
                let n = Int((max(0, min(1.99, v)) * 100).rounded())
                return n % 100 == 0 ? "\(n / 100)" : "\(n / 100)." + (n % 100 < 10 ? "0" : "") + "\(n % 100)"
            }.joined(separator: ",")
        }.joined(separator: ";")
    }

    // MARK: Надсилання

    enum Kind: String { case date, crop }
    /// Не більше 50 прикладів кожного виду з одного комп'ютера за місяць: далі новий замінює найстаріший.
    static let slots = 50
    func teach(_ kind: Kind, _ e: Learner.Example?, now: Date = Date()) {
        guard isTeaching, asked, let e, e.x.indices.contains(e.best), let x = Self.numbers(e.x) else { return }
        let month = String(Self.day(now).prefix(7)), key = "lessonNumber-" + kind.rawValue, n = defaults.integer(forKey: key)
        defaults.set((n + 1) % Self.slots, forKey: key)
        let id = "\(kind.rawValue)_\(month)_\(voter("learn" + month))_\(n)"
        lessons = Array((lessons.filter { $0.id != id } + [Lesson(id: id, x: x, best: "\(e.best)")]).suffix(2 * Self.slots))
        Task { await flush() }
    }
    private static func day(_ d: Date) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.calendar = Calendar(identifier: .gregorian); f.dateFormat = "yyyy-MM-dd"
        return f.string(from: d)
    }

    func offer(keys: [String], name: String, purpose: String = "") {
        guard isOn, asked, let e = Self.entry(keys: keys, name: name, purpose: purpose) else { return }
        // Те саме з кожним чеком не повторюємо.
        guard !sent.contains(Self.mark(e)) else { return }
        waiting = waiting.filter { $0.code != e.code } + [e]
        Task { await flush() }
    }
    private static func mark(_ e: Entry) -> String { [e.code, e.name, e.purpose ?? ""].joined(separator: "|") }
    private var sent: [String] {
        get { defaults.stringArray(forKey: "shareSent") ?? [] }
        set { defaults.set(Array(newValue.suffix(3000)), forKey: "shareSent") }
    }

    /// Один комп'ютер — один голос за компанію. Різні компанії між собою не пов'язані.
    private func voter(_ code: String) -> String {
        let secret = defaults.string(forKey: "shareSecret") ?? UUID().uuidString
        defaults.set(secret, forKey: "shareSecret")
        return SHA256.hash(data: Data((secret + code).utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
    }

    func request(_ e: Entry) -> URLRequest {
        commit("names/\(e.code)_\(voter(e.code))", ["code": e.code, "name": e.name].merging(e.purpose.map { ["purpose": $0] } ?? [:]) { a, _ in a })
    }
    private func commit(_ path: String, _ fields: [String: String]) -> URLRequest {
        var r = URLRequest(url: URL(string: "https://firestore.googleapis.com/v1/\(Self.database):commit")!, timeoutInterval: 30)
        r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.httpBody = try? JSONSerialization.data(withJSONObject: ["writes": [[
            "update": ["name": "\(Self.database)/\(path)", "fields": fields.mapValues { ["stringValue": $0] }],
            "updateTransforms": [["fieldPath": "at", "setToServerValue": "REQUEST_TIME"]],
        ] as [String: Any]]])
        return r
    }

    /// Щомісяця номер інший, тож місяці між собою не пов'язати. Рахує людей, а не те, що вони роблять.
    @MainActor func count(now: Date = Date()) async {
        let day = Self.day(now), month = String(day.prefix(7))
        guard asked, isCounted, defaults.string(forKey: "countedDay") != day else { return }
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
        if (try? await post(commit("seen/\(month)_\(voter(month))", ["month": month, "version": version]))) == 200 { defaults.set(day, forKey: "countedDay") }
    }

    private var monitor: NWPathMonitor?, timer: Timer?
    /// Надсилає відкладене, щойно з'явиться інтернет, і ще раз кожні 5 хвилин, якщо мережа є, а сервер не відповів.
    @MainActor func watch() {
        guard monitor == nil else { return }
        let m = NWPathMonitor()
        m.pathUpdateHandler = { p in if p.status == .satisfied { Task { await self.flush(); await self.count() } } }
        m.start(queue: .main)
        monitor = m
        timer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { _ in Task { await self.flush(); await self.count() } }
    }

    private var flushing = false
    /// Одночасно працює лише одне надсилання: інакше кожен збережений чек надсилав би всю чергу заново.
    @MainActor func flush() async {
        guard !flushing else { return again = true }
        flushing = true; defer { flushing = false }
        repeat { again = false; await send() } while again
    }
    private var again = false
    @MainActor private func send() async {
        for e in waiting where isOn && asked {
            guard let status = try? await post(request(e)) else { return }
            // 4xx — база не прийняла, повторювати нема сенсу; решту спробуємо наступного разу.
            if status == 200 || (400..<500).contains(status) && status != 429 {
                waiting = waiting.filter { $0 != e }
                if status == 200 { sent = sent.filter { !$0.hasPrefix(e.code + "|") } + [Self.mark(e)] }
            }
        }
        for l in lessons where isTeaching && asked {
            guard let status = try? await post(commit("lessons/\(l.id)", ["x": l.x, "best": l.best])) else { return }
            if status == 200 || (400..<500).contains(status) && status != 429 { lessons = lessons.filter { $0 != l } }
        }
    }

    // MARK: Спільна база з GitHub

    /// Файл підписаний тим самим ключем, що й оновлення.
    static func open(_ file: Data, publicKey: String) -> [Entry]? {
        payload(file, publicKey: publicKey).flatMap { try? JSONDecoder().decode([Entry].self, from: $0) }
    }
    static func openModel(_ file: Data, publicKey: String) -> Learner.Model? {
        guard let m = payload(file, publicKey: publicKey).flatMap({ try? JSONDecoder().decode(Learner.Model.self, from: $0) }), m.isSane else { return nil }
        return m
    }
    private static func payload(_ file: Data, publicKey: String) -> Data? {
        struct Signed: Decodable { var payload: Data; var sig: Data }
        guard let s = try? JSONDecoder().decode(Signed.self, from: file), let raw = Data(base64Encoded: publicKey),
              let key = try? Curve25519.Signing.PublicKey(rawRepresentation: raw), key.isValidSignature(s.sig, for: s.payload) else { return nil }
        return s.payload
    }

    /// Спершу збережена копія, потім свіжа. Без інтернету лишається копія.
    @MainActor static func load(into learner: @escaping () -> Learner, done: @escaping () -> Void) {
        let info = Bundle.main.infoDictionary ?? [:]
        guard let repo = info["ChekyRepo"] as? String, !repo.isEmpty, let key = info["ChekyUpdateKey"] as? String,
              let root = URL(string: "https://raw.githubusercontent.com/\(repo)/main/Shared/") else { return }
        let dir = Learner.defaultURL.deletingLastPathComponent()
        // Кожен файл: з GitHub → копія на диску → що з ним зробити. Файл без правильного підпису пропускаємо.
        let files: [(remote: String, copy: String, use: (Data) -> Bool)] = [
            ("base.json", "shared.json", { d in open(d, publicKey: key).map { learner().setShared($0) } != nil }),
            ("model.json", "model.json", { d in openModel(d, publicKey: key).map { learner().setModel($0) } != nil }),
        ]
        for f in files {
            let copy = dir.appendingPathComponent(f.copy), url = root.appendingPathComponent(f.remote)
            if let d = try? Data(contentsOf: copy), f.use(d) { done() }
            Task { @MainActor in
                guard let (d, _) = try? await URLSession.shared.data(for: URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)),
                      f.use(d) else { return }
                try? d.write(to: copy, options: .atomic)
                done()
            }
        }
    }
}
