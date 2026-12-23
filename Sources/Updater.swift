import AppKit
import CryptoKit

struct UpdateError: LocalizedError { let errorDescription: String?; init(_ s: String) { errorDescription = s } }

/// Оновлення з GitHub Releases: перевірка, завантаження, звірка підпису, заміна програми.
/// З Mac нічого не надсилається, лише запит «яка остання версія».
struct Updater {
    struct Release { var version: String; var zip: URL; var signature: URL }

    var latest: URL
    var publicKey: String
    var bundle: URL
    var current: String

    /// Файл latest.json лежить у самому релізі: API GitHub має ліміт 60 запитів на годину з однієї IP-адреси.
    /// nil, якщо збірка без адреси репозиторію.
    static var main: Updater? {
        let info = Bundle.main.infoDictionary ?? [:]
        guard let repo = info["ChekyRepo"] as? String, !repo.isEmpty, let key = info["ChekyUpdateKey"] as? String,
              let v = info["CFBundleShortVersionString"] as? String,
              let u = URL(string: "https://github.com/\(repo)/releases/latest/download/latest.json") else { return nil }
        return Updater(latest: u, publicKey: key, bundle: Bundle.main.bundleURL, current: v)
    }

    static func isNewer(_ a: String, than b: String) -> Bool { a.compare(b, options: .numeric) == .orderedDescending }

    private func fetch(_ url: URL) async throws -> Data {
        let (data, response) = try await URLSession.shared.data(for: URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 60))
        if let h = response as? HTTPURLResponse, h.statusCode != 200 { throw UpdateError("GitHub відповів: \(h.statusCode)") }
        return data
    }

    func check() async throws -> Release? {
        struct Asset: Decodable { var name: String; var browser_download_url: URL }
        struct Answer: Decodable { var tag_name: String; var assets: [Asset] }
        let a = try JSONDecoder().decode(Answer.self, from: try await fetch(latest))
        let v = a.tag_name.trimmingCharacters(in: CharacterSet(charactersIn: "v"))
        guard Self.isNewer(v, than: current),
              let zip = a.assets.first(where: { $0.name == "Cheky.zip" }), let sig = a.assets.first(where: { $0.name == "Cheky.zip.sig" }) else { return nil }
        return Release(version: v, zip: zip.browser_download_url, signature: sig.browser_download_url)
    }

    func install(_ r: Release) async throws {
        let fm = FileManager.default
        guard !bundle.path.contains("/AppTranslocation/"), !bundle.path.hasPrefix("/Volumes/"), fm.isWritableFile(atPath: bundle.deletingLastPathComponent().path)
        else { throw UpdateError("Спершу перетягніть «Чеки» в папку «Програми» і відкрийте звідти.") }

        let data = try await fetch(r.zip), sig = try await fetch(r.signature)
        guard let keyData = Data(base64Encoded: publicKey), let key = try? Curve25519.Signing.PublicKey(rawRepresentation: keyData),
              let raw = Data(base64Encoded: String(decoding: sig, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)),
              key.isValidSignature(raw, for: data) else { throw UpdateError("Оновлення не пройшло перевірку підпису, тож його не встановлено.") }

        // Поруч із програмою, на тому самому диску: заміна тоді миттєва.
        let tmp = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: bundle, create: true)
        defer { try? fm.removeItem(at: tmp) }
        let zip = tmp.appendingPathComponent("Cheky.zip")
        try data.write(to: zip)
        try run("/usr/bin/ditto", ["-x", "-k", zip.path, tmp.path])
        guard let app = try fm.contentsOfDirectory(at: tmp, includingPropertiesForKeys: nil).first(where: { $0.pathExtension == "app" }),
              let info = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist")),
              info["CFBundleIdentifier"] as? String == "local.cheky.app", info["CFBundleShortVersionString"] as? String == r.version
        else { throw UpdateError("Файл оновлення пошкоджений.") }
        try run("/usr/bin/codesign", ["--verify", "--strict", app.path])
        _ = try fm.replaceItemAt(bundle, withItemAt: app)
    }

    private func run(_ tool: String, _ args: [String]) throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        p.standardError = FileHandle.nullDevice
        try p.run()
        p.waitUntilExit()
        if p.terminationStatus != 0 { throw UpdateError("Файл оновлення пошкоджений.") }
    }

    /// Закриває програму і відкриває нову версію.
    @MainActor func relaunch() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "while kill -0 \"$0\" 2>/dev/null; do sleep 0.2; done; open \"$1\"", "\(ProcessInfo.processInfo.processIdentifier)", bundle.path]
        try? p.run()
        NSApp.terminate(nil)
    }
}

@MainActor
final class Updates: ObservableObject {
    enum State: Equatable { case none, available(String), installing, failed(String) }
    static let shared = Updates()
    @Published var state = State.none
    private var release: Updater.Release?

    /// quiet — перевірка при запуску: без інтернету просто мовчимо.
    func check(quiet: Bool) {
        guard let u = Updater.main, state != .installing else {
            if !quiet && Updater.main == nil { say("Оновлення ще не налаштовані", "Ця збірка не прив'язана до GitHub.") }
            return
        }
        Task {
            do {
                if let r = try await u.check() { release = r; state = .available(r.version) }
                else if !quiet { say("У вас остання версія", "Чеки \(u.current)") }
            } catch { if !quiet { say("Не вдалося перевірити оновлення", error.localizedDescription) } }
        }
    }

    func install() {
        guard let u = Updater.main, let r = release else { return }
        if !Store.shared.unsaved.isEmpty || Store.shared.pending > 0 {
            let a = NSAlert()
            a.messageText = "Є незбережені чеки"
            a.informativeText = "Після оновлення програма перезапуститься, і список доведеться додати знову."
            a.addButton(withTitle: "Скасувати")
            a.addButton(withTitle: "Усе одно оновити")
            guard a.runModal() == .alertSecondButtonReturn else { return }
        }
        state = .installing
        Task {
            do { try await u.install(r); u.relaunch() }
            catch { state = .failed(error.localizedDescription) }
        }
    }

    private func say(_ t: String, _ i: String) {
        let a = NSAlert(); a.messageText = t; a.informativeText = i; a.runModal()
    }
}
