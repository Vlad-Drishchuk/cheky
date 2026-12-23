import CryptoKit
import Foundation
// Оновлення від початку до кінця на копії програми: аргументи — папка для роботи, нова програма.
@main struct T {
    static func sh(_ c: String) { let p = Process(); p.executableURL = URL(fileURLWithPath: "/bin/sh"); p.arguments = ["-ec", c]; try! p.run(); p.waitUntilExit(); precondition(p.terminationStatus == 0, c) }
    static func main() async throws {
        let dir = URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent(UUID().uuidString), new = CommandLine.arguments[2]
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let d = dir.path, old = dir.appendingPathComponent("Installed/Чеки.app")
        sh("mkdir '\(d)/Installed'; ditto '\(new)' '\(old.path)'; /usr/libexec/PlistBuddy -c 'Set CFBundleShortVersionString 1.0' '\(old.path)/Contents/Info.plist'; codesign --force -s - '\(old.path)' 2>/dev/null; ditto -c -k --keepParent '\(new)' '\(d)/Cheky.zip'")
        func version(_ a: URL) -> String { NSDictionary(contentsOf: a.appendingPathComponent("Contents/Info.plist"))!["CFBundleShortVersionString"] as! String }
        let v = version(URL(fileURLWithPath: new)), key = Curve25519.Signing.PrivateKey()
        let sig = dir.appendingPathComponent("Cheky.zip.sig"), zip = dir.appendingPathComponent("Cheky.zip"), json = dir.appendingPathComponent("latest.json")
        try key.signature(for: Data(contentsOf: zip)).base64EncodedString().write(to: sig, atomically: true, encoding: .utf8)
        try JSONSerialization.data(withJSONObject: ["tag_name": "v\(v)", "assets": [zip, sig].map { ["name": $0.lastPathComponent, "browser_download_url": $0.absoluteString] }]).write(to: json)
        func check(_ n: String, _ ok: Bool) { print(ok ? "ok  " : "FAIL", n); if !ok { exit(1) } }
        check("1.10 > 1.9", Updater.isNewer("1.10", than: "1.9") && !Updater.isNewer("1.1", than: "1.1"))
        var u = Updater(latest: json, publicKey: Curve25519.Signing.PrivateKey().publicKey.rawRepresentation.base64EncodedString(), bundle: old, current: "1.0")
        let r = try await u.check()!
        do { try await u.install(r); check("rejects wrong signature", false) } catch { check("rejects wrong signature", version(old) == "1.0") }
        u.publicKey = key.publicKey.rawRepresentation.base64EncodedString()
        try await u.install(r)
        check("installs new version", version(old) == v)
        sh("codesign --verify --strict '\(old.path)'"); check("still signed", true)
        u.current = v
        let none = try await u.check()
        check("no update when current", none == nil)
        print("ALL OK")
    }
}
