import AppKit
// Як програма читає теку чеків, лише локально: ./look.sh <тека> <куди покласти обрізані чеки>
@main struct Look {
    static func main() throws {
        let a = CommandLine.arguments, out = URL(fileURLWithPath: a[2])
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let learner = Learner(url: nil, seed: URL(fileURLWithPath: "Sources/seed.json"))
        let files = try FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: a[1]), includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
            .filter { ["jpg", "jpeg", "png", "heic", "pdf"].contains($0.pathExtension.lowercased()) }.sorted { $0.lastPathComponent < $1.lastPathComponent }
        for f in files {
            autoreleasepool {
                do {
                    let list = try Imaging.receipts(in: f, learner: learner)
                    for (n, parts) in list.enumerated() {
                        let r = Imaging.read(parts.compactMap(\.scan), learner: learner)
                        print("### \(f.lastPathComponent) [\(n + 1)/\(list.count)] сторінок \(parts.count) | \(r.supplier) | \(r.date.map(Naming.screen.string) ?? "-") | \(r.amount) | \(r.verdict.map { "\($0.level): \($0.title)" } ?? "-") | \(r.keys)")
                        for (p, s) in parts.compactMap(\.scan).enumerated() {
                            try? s.jpeg.write(to: out.appendingPathComponent("\(f.deletingPathExtension().lastPathComponent)-\(n + 1)-\(p + 1).jpg"))
                            print(s.rows.joined(separator: "\n")); print("QR:", s.codes)
                        }
                    }
                } catch { print("### \(f.lastPathComponent) помилка: \(error.localizedDescription)") }
            }
        }
    }
}
