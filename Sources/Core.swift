import AppKit
import CoreImage
import CoreImage.CIFilterBuiltins
import CoreText
import CryptoKit
import ImageIO
import PDFKit
import UniformTypeIdentifiers
import Vision

/// Чотири кути чека на фото. Координати 0...1, початок — лівий нижній кут (як у Vision).
struct Quad: Equatable, Codable {
    var tl: CGPoint, tr: CGPoint, br: CGPoint, bl: CGPoint

    static let full = Quad(tl: .init(x: 0, y: 1), tr: .init(x: 1, y: 1), br: .init(x: 1, y: 0), bl: .init(x: 0, y: 0))
    init(tl: CGPoint, tr: CGPoint, br: CGPoint, bl: CGPoint) { self.tl = tl; self.tr = tr; self.br = br; self.bl = bl }
    init(rect r: CGRect) {
        self.init(tl: .init(x: r.minX, y: r.maxY), tr: .init(x: r.maxX, y: r.maxY), br: .init(x: r.maxX, y: r.minY), bl: .init(x: r.minX, y: r.minY))
    }
    static let inset = Quad(tl: .init(x: 0.2, y: 0.9), tr: .init(x: 0.8, y: 0.9), br: .init(x: 0.8, y: 0.1), bl: .init(x: 0.2, y: 0.1))

    var points: [CGPoint] {
        get { [tl, tr, br, bl] }
        set { tl = newValue[0]; tr = newValue[1]; br = newValue[2]; bl = newValue[3] }
    }
    var area: CGFloat {
        let p = points
        return abs((0..<4).reduce(0) { $0 + p[$1].x * p[($1 + 1) % 4].y - p[($1 + 1) % 4].x * p[$1].y }) / 2
    }
    func contains(_ c: CGPoint) -> Bool {
        let p = points
        var inside = false
        var j = 3
        for i in 0..<4 {
            if (p[i].y > c.y) != (p[j].y > c.y),
               c.x < (p[j].x - p[i].x) * (c.y - p[i].y) / (p[j].y - p[i].y) + p[i].x { inside.toggle() }
            j = i
        }
        return inside
    }
    var center: CGPoint { CGPoint(x: points.map(\.x).reduce(0, +) / 4, y: points.map(\.y).reduce(0, +) / 4) }

    /// Частка спільної площі (0...1).
    func overlap(_ o: Quad) -> Double {
        var both = 0, any = 0
        for i in 0..<70 { for j in 0..<70 {
            let p = CGPoint(x: (CGFloat(i) + 0.5) / 70, y: (CGFloat(j) + 0.5) / 70)
            let a = contains(p), b = o.contains(p)
            if a && b { both += 1 }
            if a || b { any += 1 }
        } }
        return any == 0 ? 0 : Double(both) / Double(any)
    }
    /// Осі чека: вправо і вгору.
    private var axes: (x: CGVector, y: CGVector) {
        (CGVector(dx: (tr.x - tl.x + br.x - bl.x) / 2, dy: (tr.y - tl.y + br.y - bl.y) / 2),
         CGVector(dx: (tl.x - bl.x + tr.x - br.x) / 2, dy: (tl.y - bl.y + tr.y - br.y) / 2))
    }
    /// На скільки (в частках розміру) truth ширший: [ліворуч, праворуч, вгорі, внизу].
    func margins(to t: Quad) -> [Double] {
        let a = axes
        func along(_ from: CGPoint, _ to: CGPoint, _ v: CGVector) -> Double {
            Double(((to.x - from.x) * v.dx + (to.y - from.y) * v.dy) / max(v.dx * v.dx + v.dy * v.dy, 1e-9))
        }
        return [-(along(tl, t.tl, a.x) + along(bl, t.bl, a.x)) / 2, (along(tr, t.tr, a.x) + along(br, t.br, a.x)) / 2,
                (along(tl, t.tl, a.y) + along(tr, t.tr, a.y)) / 2, -(along(bl, t.bl, a.y) + along(br, t.br, a.y)) / 2]
    }
    func expanded(_ m: [Double]) -> Quad {
        let a = axes
        func move(_ p: CGPoint, _ dx: Double, _ dy: Double) -> CGPoint {
            CGPoint(x: min(1, max(0, p.x + a.x.dx * dx + a.y.dx * dy)), y: min(1, max(0, p.y + a.x.dy * dx + a.y.dy * dy)))
        }
        return Quad(tl: move(tl, -m[0], m[2]), tr: move(tr, m[1], m[2]), br: move(br, m[1], -m[3]), bl: move(bl, -m[0], -m[3]))
    }
}

/// Одна з можливих рамок чека; яку взяти, вирішує Learner.
struct Candidate: Codable { var quad: Quad; var features: [Double] }
struct Found { var quad: Quad; var candidates: [Candidate]; var whole = false }
struct Word: Codable { var text: String; var box: CGRect; var slope: CGFloat = 0; var height: CGFloat = 0 }
struct DateHit { var date: Date; var uncertain: Bool; var dayFirst: Bool?; var features: [Double] }

struct Reading {
    var supplier = ""
    var candidates: [String] = []
    var date: Date?
    var dateIsUncertain = false
    var dateHits: [DateHit] = []
    var keys: [String] = []
    var header: [String] = []
    var supplierIsLearned = false
    var amount = "" // «3869.57»
    var amountIsUncertain = false
    var purpose = ""
    var stamp: String? // каса й номер чека з QR
    var kind = "" // здогад за товарами, до виправлень
    var verdict: Verdict?
}

/// Чи годиться документ для звіту. Це підказка за написами на чеку, а не рішення податкової.
struct Verdict: Equatable {
    enum Level { case good, check, bad }
    var level: Level
    var title: String
    var why: String
    var link: URL? // той самий чек у кабінеті податкової
}

struct Scan {
    var jpeg: Data
    var preview: NSImage
    var turns: Int
    var words: [Word]
    var rows: [String]
    var codes: [String]
    var reading: Reading
}

/// Одна сторінка чека: звідки взята і як обрізана.
struct Part: Identifiable {
    let id = UUID()
    var url: URL
    var page: Int?
    var quad = Quad.full
    var candidates: [Candidate] = []
    var cropEdited = false
    var scan: Scan?
}

enum ReceiptError: LocalizedError {
    case unreadable, pdf, locked
    var errorDescription: String? {
        switch self {
        case .unreadable: return "Не вдалося відкрити файл. Підходять JPG, HEIC, PNG, TIFF і PDF."
        case .locked: return "PDF захищений паролем. Збережіть його без пароля і додайте знову."
        case .pdf: return "Не вдалося створити PDF."
        }
    }
}

enum Imaging {
    private static let gate = NSLock()
    private static var awake = Set<String>() // рамки, написи й коди macOS готує окремо

    /// Після встановлення чи оновлення macOS готує розпізнавання до кількох хвилин і весь цей час відмовляє.
    /// Чекаємо, бо інакше чек виглядав би порожнім. Далі — лише кілька коротких повторів.
    static func look(at image: CGImage, _ requests: [VNRequest]) throws {
        let start = Date(), kinds = requests.map { String(describing: type(of: $0)) }
        var tries = 0
        while true {
            do {
                try VNImageRequestHandler(cgImage: image).perform(requests)
                gate.withLock { awake.formUnion(kinds) }
                return
            } catch {
                tries += 1
                let ready = gate.withLock { awake.isSuperset(of: kinds) }
                if ready ? tries >= 5 : Date().timeIntervalSince(start) > 600 { throw error }
                Thread.sleep(forTimeInterval: 1.5)
            }
        }
    }

    static let ci = CIContext()

    static func pageCount(_ url: URL) -> Int? {
        url.pathExtension.lowercased() == "pdf" ? (PDFDocument(url: url)?.pageCount ?? 0) : nil
    }

    static func load(_ url: URL, page: Int? = nil, maxPixel: Int = 6000) throws -> CGImage {
        if let page {
            guard let doc = PDFDocument(url: url), let p = doc.page(at: page) else { throw ReceiptError.unreadable }
            let b = p.bounds(for: .cropBox), turned = p.rotation % 180 != 0
            let size = turned ? CGSize(width: b.height, height: b.width) : b.size
            let k = min(300 / 72, CGFloat(maxPixel) / max(size.width, size.height))
            guard let c = CGContext(data: nil, width: max(1, Int(size.width * k)), height: max(1, Int(size.height * k)), bitsPerComponent: 8, bytesPerRow: 0,
                                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { throw ReceiptError.unreadable }
            c.setFillColor(CGColor(gray: 1, alpha: 1))
            c.fill(CGRect(x: 0, y: 0, width: c.width, height: c.height))
            c.scaleBy(x: k, y: k)
            withExtendedLifetime(doc) { p.draw(with: .cropBox, to: c) }
            guard let img = c.makeImage() else { throw ReceiptError.unreadable }
            return img
        }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ]
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let img = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary)
        else { throw ReceiptError.unreadable }
        return img
    }

    /// Усі чеки на фото. Рамки пропонують два детектори, а яку взяти — вирішує навчена модель.
    static func findReceipts(_ image: CGImage, learner: Learner) -> [Found] {
        let scale = min(1, 1600 / CGFloat(max(image.width, image.height)))
        let work = CIImage(cgImage: image).transformed(by: .init(scaleX: scale, y: scale))
        let extent = work.extent.integral
        guard let small = ci.createCGImage(work, from: extent) else { return [Found(quad: .full, candidates: [])] }
        let found = detect(small, learner: learner, depth: 0)
        // Чек займає малу частину кадру: наближаємось і шукаємо ще раз, бо здалеку рамка схоплює лише шматок.
        let p = found.flatMap(\.quad.points), x = p.map(\.x), y = p.map(\.y)
        let box = CGRect(x: x.min()!, y: y.min()!, width: x.max()! - x.min()!, height: y.max()! - y.min()!)
        let near = box.insetBy(dx: -0.12 * max(box.width, 0.25), dy: -0.12 * max(box.height, 0.25)).intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
        guard max(near.width, near.height) < 0.8 else { return found }
        let w = CGFloat(image.width), h = CGFloat(image.height)
        let part = CGRect(x: near.minX * w, y: (1 - near.maxY) * h, width: near.width * w, height: near.height * h).integral
        guard let cut = image.cropping(to: part) else { return found }
        let k = min(1, 1600 / CGFloat(max(cut.width, cut.height))), close = CIImage(cgImage: cut).transformed(by: .init(scaleX: k, y: k))
        guard let closer = ci.createCGImage(close, from: close.extent.integral) else { return found }
        let again = detect(closer, learner: learner, depth: 0)
        if again.contains(where: { $0.quad.area > 0.97 }) { return found }
        func back(_ q: Quad) -> Quad { var q = q; q.points = q.points.map { CGPoint(x: near.minX + $0.x * near.width, y: near.minY + $0.y * near.height) }; return q }
        return again.map { f in
            // Кілька чеків поруч: здалеку низ чека інколи видно краще.
            if again.count > 1, again.count == found.count, let wide = found.first(where: { $0.quad.contains(back(f.quad).center) }), wide.quad.area > back(f.quad).area,
               !again.contains(where: { $0.quad != f.quad && overlap(back($0.quad), wide.quad) }) { return wide }
            return Found(quad: back(f.quad), candidates: f.candidates.map { Candidate(quad: back($0.quad), features: $0.features) }, whole: f.whole)
        }
    }

    /// Рамка навколо написів, нахилена так само, як вони.
    private static func hull(_ text: [VNRecognizedTextObservation], pad: CGFloat, width w: CGFloat, height h: CGFloat) -> Quad {
        var turns: [(a: CGFloat, n: CGFloat)] = text.map { o in
            let x = (o.topRight.x - o.topLeft.x) * w, y = (o.topRight.y - o.topLeft.y) * h
            var a = atan2(y, x) // напрям рядка, зведений до ±45°
            while a > .pi / 4 { a -= .pi / 2 }
            while a <= -.pi / 4 { a += .pi / 2 }
            return (a, hypot(x, y))
        }
        turns.sort { $0.a < $1.a }
        let half = turns.reduce(0) { $0 + $1.n } / 2
        var sum: CGFloat = 0, angle: CGFloat = 0
        for t in turns { sum += t.n; if sum >= half { angle = t.a; break } }
        if abs(angle) < .pi / 60 { angle = 0 }
        let u = CGVector(dx: cos(angle), dy: sin(angle)), v = CGVector(dx: -u.dy, dy: u.dx), m = pad * max(w, h)
        let p = text.flatMap { [$0.topLeft, $0.topRight, $0.bottomRight, $0.bottomLeft] }.map { CGPoint(x: $0.x * w, y: $0.y * h) }
        let a = p.map { $0.x * u.dx + $0.y * u.dy }, b = p.map { $0.x * v.dx + $0.y * v.dy }
        let (a0, a1, b0, b1) = (a.min()! - m, a.max()! + m, b.min()! - m, b.max()! + m)
        func at(_ a: CGFloat, _ b: CGFloat) -> CGPoint { CGPoint(x: min(1, max(0, (a * u.dx + b * v.dx) / w)), y: min(1, max(0, (a * u.dy + b * v.dy) / h))) }
        return Quad(tl: at(a0, b1), tr: at(a1, b1), br: at(a1, b0), bl: at(a0, b0))
    }
    /// Чи перекриваються рамки: тоді це шматки одного чека.
    private static func overlap(_ a: Quad, _ b: Quad) -> Bool {
        let (small, big) = a.area < b.area ? (a, b) : (b, a), p = small.points
        var inside = 0
        for i in 0..<10 { for j in 0..<10 {
            let s = (CGFloat(i) + 0.5) / 10, t = (CGFloat(j) + 0.5) / 10
            let x = (1 - t) * ((1 - s) * p[0].x + s * p[1].x) + t * ((1 - s) * p[3].x + s * p[2].x)
            let y = (1 - t) * ((1 - s) * p[0].y + s * p[1].y) + t * ((1 - s) * p[3].y + s * p[2].y)
            if big.contains(CGPoint(x: x, y: y)) { inside += 1 }
        } }
        return inside >= 15
    }

    private static func detect(_ small: CGImage, learner: Learner, depth: Int) -> [Found] {
        var work = CIImage(cgImage: small)
        let extent = work.extent
        let textReq = VNRecognizeTextRequest() // читає і повернутий текст, на відміну від простого детектора
        textReq.recognitionLanguages = ["uk-UA", "en-US"]
        textReq.usesLanguageCorrection = false
        let rectReq = VNDetectRectanglesRequest()
        rectReq.maximumObservations = 16
        rectReq.minimumAspectRatio = 0.08
        rectReq.maximumAspectRatio = 1
        rectReq.minimumSize = 0.1
        rectReq.minimumConfidence = 0.5
        rectReq.quadratureTolerance = 25
        let codeReq = VNDetectBarcodesRequest()
        codeReq.symbologies = [.qr]
        try? Imaging.look(at: small, [textReq, rectReq, codeReq])
        let codes = (codeReq.results ?? []).map(\.boundingBox)
        // Два чеки поруч: кожен шукаємо окремо, зафарбувавши сусіда.
        if depth < 3, let halves = divide(textReq.results ?? [], codes: codes, width: extent.width, height: extent.height) {
            return halves.flatMap { half -> [Found] in
                let found = detect(cover(half.cover, in: small), learner: learner, depth: depth + 1).map { f -> Found in
                    // Рамка залізла на сусідній чек: беремо межі свого тексту.
                    let c = half.cover, n = CGVector(dx: c[2].x - c[1].x, dy: c[2].y - c[1].y), size = hypot(n.dx, n.dy)
                    let deep = f.quad.points.map { (($0.x * extent.width - c[0].x) * n.dx + ($0.y * extent.height - c[0].y) * n.dy) / size }.max()!
                    return deep > max(extent.width, extent.height) * 0.02 ? Found(quad: Quad(rect: half.text), candidates: []) : f
                }
                if found.count < 2 || found.contains(where: \.whole) { return found.map { var f = $0; f.whole = true; return f } }
                // У цій половині лише один чек, тож шматки — це він сам.
                let p = found.flatMap(\.quad.points), x = p.map(\.x), y = p.map(\.y)
                return [Found(quad: Quad(rect: CGRect(x: x.min()!, y: y.min()!, width: x.max()! - x.min()!, height: y.max()! - y.min()!)), candidates: [], whole: true)]
            }
        }
        let text = textReq.results ?? []
        func inside(_ q: Quad, _ o: VNRecognizedTextObservation) -> Bool { q.contains(CGPoint(x: o.boundingBox.midX, y: o.boundingBox.midY)) }
        func lines(_ q: Quad) -> Int { text.filter { inside(q, $0) }.count }

        var raw: [(q: Quad, kind: Int, conf: Double)] = (rectReq.results ?? []).map {
            (Quad(tl: $0.topLeft, tr: $0.topRight, br: $0.bottomRight, bl: $0.bottomLeft), 1, Double($0.confidence))
        }
        // Сегментація бачить лише один чек: зафарбовуємо його і шукаємо наступний.
        var segmented: [Quad] = []
        for _ in 0..<6 {
            guard let cg = ci.createCGImage(work, from: extent) else { break }
            let req = VNDetectDocumentSegmentationRequest()
            try? Imaging.look(at: cg, [req])
            guard let r = req.results?.first, r.confidence > (segmented.isEmpty ? 0.3 : 0.8) else { break }
            let q = Quad(tl: r.topLeft, tr: r.topRight, br: r.bottomRight, bl: r.bottomLeft)
            if segmented.contains(where: { $0.contains(q.center) || q.contains($0.center) }) { break }
            segmented.append(q)
            raw.append((q, 0, Double(r.confidence)))
            work = paint(over: q, in: work, extent: extent)
        }
        // Папір не буває вдвічі ширшим з одного краю: така рамка схопила тінь чи стіл.
        func even(_ q: Quad) -> Bool {
            let p = q.points, d = (0..<4).map { hypot((p[$0].x - p[($0 + 1) % 4].x) * extent.width, (p[$0].y - p[($0 + 1) % 4].y) * extent.height) }
            return max(d[0], d[2]) < min(d[0], d[2]) * 1.7 && max(d[1], d[3]) < min(d[1], d[3]) * 1.7
        }
        // Написів здалеку не видно зовсім: довіряємо впевненій рамці паперу.
        if text.count < 3, let paper = raw.first(where: { $0.kind == 0 && $0.conf > 0.9 && $0.q.area < 0.7 }), even(paper.q) { return [Found(quad: paper.q, candidates: [])] }
        raw = raw.filter { r in even(r.q) && r.q.area > 0.01 && (lines(r.q) >= 3 || codes.contains { r.q.contains(CGPoint(x: $0.midX, y: $0.midY)) }) }

        // Рамки, що накладаються, — це варіанти одного чека.
        raw.sort { $0.q.area > $1.q.area }
        var groups: [[(q: Quad, kind: Int, conf: Double)]] = []
        for r in raw {
            if let i = groups.firstIndex(where: { $0[0].q.contains(r.q.center) || r.q.contains($0[0].q.center) }) {
                if r.q.area > groups[i][0].q.area * 0.4 { groups[i].append(r) }
            } else { groups.append([r]) }
        }

        // Текст, що лишився поза рамками, — або ще один чек, або знак, що рамка схопила лише шматок.
        func loose(_ t: [VNRecognizedTextObservation]) -> Found {
            let q = hull(t, pad: 0.03, width: extent.width, height: extent.height)
            return Found(quad: q.area > 0.6 ? .full : q, candidates: [])
        }
        let left = text.filter { b in !groups.contains { $0.contains { inside($0.q, b) } } }
        var extra: [Found] = []
        if left.count >= max(4, text.count / 4) {
            let rest = hull(left, pad: 0, width: extent.width, height: extent.height)
            if groups.contains(where: { rest.contains($0[0].q.center) || overlap(rest, $0[0].q) }) { return [loose(text)] }
            extra = [loose(left)]
        }
        if groups.isEmpty { return extra.isEmpty ? [Found(quad: .full, candidates: [])] : extra }

        return (extra + groups.map { g -> Found in
            var g = g
            let area = g[0].q.area
            let own = text.filter { inside(g[0].q, $0) }
            if !own.isEmpty { g.append((hull(own, pad: 0.02, width: extent.width, height: extent.height), 2, 0.5)) }
            let most = Double(max(1, g.map { lines($0.q) }.max()!))
            let c = g.map { x in
                Candidate(quad: x.q, features: [x.kind == 0 ? 1 : 0, x.kind == 1 ? 1 : 0, x.kind == 2 ? 1 : 0,
                                                x.conf, Double(lines(x.q)) / most, Double(min(1.2, x.q.area / area))])
            }
            return Found(quad: learner.adjust(c[learner.pickCrop(c)].quad), candidates: c)
        }).sorted { $0.quad.center.x < $1.quad.center.x }
    }

    /// Шукає чисту смугу між двома чеками. Повертає дві ділянки (многокутники), які треба зафарбувати, щоб лишився один чек.
    private static func divide(_ found: [VNRecognizedTextObservation], codes: [CGRect], width w: CGFloat, height h: CGFloat) -> [(cover: [CGPoint], text: CGRect)]? {
        struct Line { var text: String; var corners: [CGPoint] }
        let lines = found.compactMap { o in o.topCandidates(1).first.map { c in
            Line(text: c.string, corners: [o.topLeft, o.topRight, o.bottomRight, o.bottomLeft].map { CGPoint(x: $0.x * w, y: $0.y * h) }) } }
        guard lines.count >= 12 else { return nil }
        // Куди біжить текст: вздовж x чи вздовж y (фото лежить на боці).
        var dx: CGFloat = 0, dy: CGFloat = 0
        for l in lines { let a = l.corners[1].x - l.corners[0].x, b = l.corners[1].y - l.corners[0].y; if abs(a) > abs(b) { dx += abs(a) } else { dy += abs(b) } }
        let base: CGFloat = dx >= dy ? 0 : .pi / 2
        let heights = lines.map { hypot($0.corners[0].x - $0.corners[3].x, $0.corners[0].y - $0.corners[3].y) }.sorted()
        let line = heights[heights.count / 2]

        var best: (gap: CGFloat, n: CGVector, at: CGFloat, low: [Line], high: [Line])?
        for stacked in [false, true] {
            for step in -8...8 {
                let t = base + CGFloat(step) * .pi / 60 + (stacked ? .pi / 2 : 0), n = CGVector(dx: cos(t), dy: sin(t))
                let spans = lines.map { l -> (lo: CGFloat, hi: CGFloat, l: Line) in
                    let p = l.corners.map { $0.x * n.dx + $0.y * n.dy }
                    return (p.min()!, p.max()!, l)
                }.sorted { $0.lo < $1.lo }
                var reach = spans[0].hi
                for i in 1..<spans.count {
                    let gap = spans[i].lo - reach
                    if gap > line * (stacked ? 1.5 : 0.6), i >= 6, spans.count - i >= 6, gap > (best?.gap ?? 0) {
                        let a = spans[..<i].map(\.l.text), b = spans[i...].map(\.l.text)
                        if stacked ? (whole(a) && whole(b)) : (receiptLike(a) && receiptLike(b)) { best = (gap, n, (spans[i].lo + reach) / 2, spans[..<i].map(\.l), spans[i...].map(\.l)) }
                    }
                    reach = max(reach, spans[i].hi)
                }
            }
        }
        guard let best else { return nil }
        let far = (w + h) * 2, c = CGPoint(x: best.n.dx * best.at, y: best.n.dy * best.at), along = CGVector(dx: -best.n.dy, dy: best.n.dx)
        func half(_ sign: CGFloat) -> [CGPoint] {
            let a = CGPoint(x: c.x + along.dx * far, y: c.y + along.dy * far), b = CGPoint(x: c.x - along.dx * far, y: c.y - along.dy * far)
            return [a, b, CGPoint(x: b.x + best.n.dx * far * sign, y: b.y + best.n.dy * far * sign), CGPoint(x: a.x + best.n.dx * far * sign, y: a.y + best.n.dy * far * sign)]
        }
        // Низ чека — це QR і ФН під ним, а здалеку той напис не видно.
        func side(_ c: CGRect) -> Bool { c.midX * w * best.n.dx + c.midY * h * best.n.dy < best.at }
        func frame(_ l: [Line], _ low: Bool) -> CGRect {
            let p = l.flatMap(\.corners), x = p.map(\.x), y = p.map(\.y), m = min(best.gap / 2, line)
            return CGRect(x: (x.min()! - m) / w, y: (y.min()! - line * 1.5) / h, width: (x.max()! - x.min()! + m * 2) / w, height: (y.max()! - y.min()! + line * 3) / h)
                .union(codes.filter { side($0) == low }.map { $0.insetBy(dx: -$0.width * 0.2, dy: -$0.height * 0.7) }.reduce(CGRect.null) { $0.union($1) })
                .intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        return [(half(1), frame(best.low, true)), (half(-1), frame(best.high, false))]
    }
    /// Чи схоже це на окремий чек, а не на колонку цін чи напис на упаковці.
    private static func receiptLike(_ t: [String]) -> Bool {
        let all = t.joined(separator: "\n").lowercased()
        let signs = ["сум", "чек", "сплат", "готів", "картк", "касир", "накладн", "разом", "total", "пдв", "тов ", "фоп ", "ід ", "пн ", "фн "].filter(all.contains).count
        return t.filter { $0.filter(\.isLetter).count >= 5 }.count >= 4 && signs >= 3 && Parser.groups(#"\d[.,]\d{2}(?!\d)"#, all).count >= 2
    }
    /// Один над одним: в обох частинах мають бути і свій номер продавця, і свій кінець чека, бо проміжки є й усередині чека.
    private static func whole(_ t: [String]) -> Bool {
        let all = t.joined(separator: "\n").uppercased()
        return receiptLike(t) && !all.contains("ПЕРЕКАЗ") && all.range(of: #"(ПН|ІД|ID|IД|ІПН)\W{0,3}\d{8,12}"#, options: .regularExpression) != nil
            && all.range(of: #"(ФН|OH|ПРРО)\D{0,4}\d{10}|СКАЛЬНИЙ"#, options: .regularExpression) != nil
    }
    private static func cover(_ p: [CGPoint], in image: CGImage) -> CGImage {
        let w = image.width, h = image.height
        guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return image }
        c.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        c.setFillColor(CGColor(gray: 0.3, alpha: 1))
        c.addLines(between: p); c.closePath(); c.fillPath()
        return c.makeImage() ?? image
    }

    private static func paint(over q: Quad, in image: CIImage, extent: CGRect) -> CIImage {
        // Середній колір фото, трохи темніший, щоб зафарбоване не скидалося на папір.
        let avg = CIFilter.areaAverage()
        avg.inputImage = image
        avg.extent = extent
        var px = [UInt8](repeating: 0, count: 4)
        ci.render(avg.outputImage!, toBitmap: &px, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
                  format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
        let w = Int(extent.width), h = Int(extent.height)
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let base = ci.createCGImage(image, from: extent) else { return image }
        ctx.draw(base, in: CGRect(x: 0, y: 0, width: w, height: h))
        let color = CGColor(srgbRed: CGFloat(px[0]) / 400, green: CGFloat(px[1]) / 400, blue: CGFloat(px[2]) / 400, alpha: 1)
        ctx.setFillColor(color)
        ctx.setStrokeColor(color)
        ctx.setLineWidth(CGFloat(max(w, h)) * 0.012)
        ctx.addLines(between: q.points.map { CGPoint(x: $0.x * CGFloat(w), y: $0.y * CGFloat(h)) })
        ctx.closePath()
        ctx.drawPath(using: .fillStroke)
        return ctx.makeImage().map { CIImage(cgImage: $0) } ?? image
    }

    static func crop(_ image: CGImage, to q: Quad) -> CGImage {
        let w = CGFloat(image.width), h = CGFloat(image.height)
        func p(_ c: CGPoint) -> CGPoint { CGPoint(x: c.x * w, y: c.y * h) }
        let f = CIFilter.perspectiveCorrection()
        f.inputImage = CIImage(cgImage: image)
        f.topLeft = p(q.tl); f.topRight = p(q.tr); f.bottomRight = p(q.br); f.bottomLeft = p(q.bl)
        guard let out = f.outputImage, !out.extent.isInfinite, out.extent.width >= 1, out.extent.height >= 1,
              let cg = ci.createCGImage(out, from: out.extent.integral) else { return image }
        return cg
    }

    /// Поворот за годинниковою стрілкою на turns × 90°.
    static func rotate(_ image: CGImage, turns: Int) -> CGImage {
        let o: CGImagePropertyOrientation = [.up, .right, .down, .left][((turns % 4) + 4) % 4]
        if o == .up { return image }
        let out = CIImage(cgImage: image).oriented(o)
        return ci.createCGImage(out, from: out.extent) ?? image
    }

    static func jpeg(_ image: CGImage) throws -> Data {
        let data = NSMutableData()
        guard let d = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { throw ReceiptError.pdf }
        CGImageDestinationAddImage(d, image, [kCGImageDestinationLossyCompressionQuality: 0.82] as CFDictionary)
        guard CGImageDestinationFinalize(d) else { throw ReceiptError.pdf }
        return data as Data
    }

    static func scan(_ image: CGImage, quad: Quad, turns: Int? = nil, learner: Learner) throws -> Scan {
        let cropped = crop(image, to: quad)
        // Довга стрічка набоку: спершу ставимо її сторч, бо дрібний друк читається лише частинами.
        var t = turns ?? (cropped.width > cropped.height * 5 / 2 ? 1 : 0)
        var upright = rotate(cropped, turns: t)
        var text = try OCR.read(upright)
        if turns == nil, text.turnsNeeded != 0 {
            t = (t + text.turnsNeeded) % 4
            upright = rotate(cropped, turns: t)
            text = try OCR.read(upright)
        }
        let codes = OCR.codes(upright)
        return Scan(jpeg: try jpeg(upright),
                    preview: NSImage(cgImage: upright, size: .init(width: upright.width, height: upright.height)),
                    turns: t, words: text.words, rows: text.rows, codes: codes,
                    reading: Parser.parse(text.rows, qr: codes, learner: learner))
    }

    /// Усі чеки з файлу. Кілька сторінок одного чека лишаються разом.
    static func receipts(in url: URL, learner: Learner) throws -> [[Part]] {
        guard let pages = pageCount(url) else { return try parts(url, nil, learner).map { [$0] } }
        if PDFDocument(url: url)?.isLocked == true { throw ReceiptError.locked }
        guard pages > 0 else { throw ReceiptError.unreadable }
        var out: [[Part]] = []
        for p in 0..<pages {
            let found = try autoreleasepool { try parts(url, p, learner) }
            // Порожня сторінка в кінці чека нічого не додає.
            if pages > 1, found.count == 1, found[0].scan!.rows.isEmpty, found[0].scan!.codes.isEmpty { continue }
            if found.count == 1, let last = out.last, continues(found[0].scan!, after: last.map { $0.scan! }, learner: learner) {
                out[out.count - 1].append(found[0])
            } else { out += found.map { [$0] } }
        }
        if out.isEmpty { throw ReceiptError.unreadable }
        return out
    }

    private static func parts(_ url: URL, _ page: Int?, _ learner: Learner) throws -> [Part] {
        let img = try load(url, page: page)
        let found = page != nil ? (printed(img).map { [Found(quad: $0, candidates: [])] } ?? findReceipts(img, learner: learner))
                                : findReceipts(img, learner: learner)
        let parts = try found.map { Part(url: url, page: page, quad: $0.quad, candidates: $0.candidates, scan: try scan(img, quad: $0.quad, learner: learner)) }
        // Поруч із чеком інколи лежить клаптик без написів, а сам QR — це ще не окремий чек.
        func written(_ p: Part) -> Bool { p.scan!.rows.joined().filter(\.isLetter).count >= 12 }
        let read = Set(parts.filter(written).flatMap { $0.scan!.codes })
        let real = parts.filter { written($0) || !Set($0.scan!.codes).isSubset(of: read) }
        return real.isEmpty ? Array(parts.prefix(1)) : real
    }

    /// Чи ця сторінка — продовження попереднього чека, а не новий чек.
    static func continues(_ next: Scan, after previous: [Scan], learner: Learner) -> Bool {
        if Parser.startsReceipt(next.rows) || Parser.isFinished(previous.flatMap(\.rows)) { return false }
        // Та сама шапка — це ще один такий чек, а не продовження.
        let top = Parser.letters(previous[0].rows), again = Parser.letters(next.rows)
        if !top.isEmpty, top == again { return false }
        let before = read(previous, learner: learner), now = next.reading
        guard let a = before.date, let b = now.date else { return true }
        if !Parser.calendar.isDate(a, inSameDayAs: b) { return false }
        return now.keys.isEmpty || before.keys.isEmpty || !Set(now.keys).isDisjoint(with: before.keys)
    }

    /// Дата й постачальник з усіх сторінок чека разом.
    static func read(_ scans: [Scan], learner: Learner) -> Reading {
        scans.count == 1 ? scans[0].reading : Parser.parse(scans.flatMap(\.rows), qr: scans.flatMap(\.codes), learner: learner)
    }

    /// Електронна сторінка (чорне на чисто білому): рамка точно по вмісту. Для сканів і фото — nil.
    static func printed(_ image: CGImage) -> Quad? {
        let w = 500, h = max(1, image.height * 500 / max(1, image.width))
        guard h < 20000, let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(),
                                           bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        c.interpolationQuality = .medium
        c.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let px = c.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        func white(_ xs: ClosedRange<Int>, _ ys: ClosedRange<Int>) -> Double {
            var n = 0
            for y in ys { for x in xs where px[y * w + x] >= 250 { n += 1 } }
            return Double(n) / Double(xs.count * ys.count)
        }
        guard white(0...(w - 1), 0...(h - 1)) > 0.6 else { return nil }
        var (x0, x1, y0, y1) = (w, -1, h, -1)
        for y in 2..<max(3, h - 2) { for x in 2..<(w - 2) where px[y * w + x] < 225 { x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, y); y1 = max(y1, y) } }
        guard x1 > x0, y1 > y0, white(x0...x1, y0...y1) > 0.45 else { return nil }
        let m = 8.0
        let r = CGRect(x: (Double(x0) - m) / Double(w), y: 1 - (Double(y1) + 1 + m) / Double(h),
                       width: (Double(x1 - x0) + 1 + 2 * m) / Double(w), height: (Double(y1 - y0) + 1 + 2 * m) / Double(h))
        return Quad(rect: r.intersection(CGRect(x: 0, y: 0, width: 1, height: 1)))
    }

    /// Кожна сторінка за розміром обрізаного чека, під зображенням — невидимий текст для пошуку й копіювання.
    static func pdf(_ scans: [Scan], title: String, keywords: String = "") throws -> Data {
        let data = NSMutableData()
        guard let consumer = CGDataConsumer(data: data),
              let ctx = CGContext(consumer: consumer, mediaBox: nil, [kCGPDFContextTitle: title, kCGPDFContextKeywords: keywords] as CFDictionary)
        else { throw ReceiptError.pdf }
        for s in scans { try draw(s, in: ctx) }
        ctx.closePDF()
        guard PDFDocument(data: data as Data)?.pageCount == scans.count else { throw ReceiptError.pdf }
        return data as Data
    }

    private static func draw(_ scan: Scan, in ctx: CGContext) throws {
        guard let src = CGImageSourceCreateWithData(scan.jpeg as CFData, nil),
              let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else { throw ReceiptError.pdf }
        let k: CGFloat = 72.0 / 200.0
        var box = CGRect(x: 0, y: 0, width: CGFloat(img.width) * k, height: CGFloat(img.height) * k)
        ctx.beginPDFPage([kCGPDFContextMediaBox: Data(bytes: &box, count: MemoryLayout<CGRect>.size)] as CFDictionary)
        ctx.draw(img, in: box)
        ctx.setTextDrawingMode(.invisible)
        for w in scan.words {
            let r = CGRect(x: w.box.minX * box.width, y: w.box.minY * box.height, width: w.box.width * box.width, height: w.box.height * box.height)
            let font = CTFontCreateWithName("Helvetica" as CFString, max(1, r.height * 0.8), nil)
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: w.text, attributes: [.font: font]))
            let width = CTLineGetTypographicBounds(line, nil, nil, nil)
            guard width > 0 else { continue }
            ctx.textMatrix = CGAffineTransform(scaleX: r.width / width, y: 1)
            ctx.textPosition = CGPoint(x: r.minX, y: r.minY + r.height * 0.2)
            CTLineDraw(line, ctx)
        }
        ctx.endPDFPage()
    }
}

enum OCR {
    struct Output { var rows: [String]; var words: [Word]; var turnsNeeded: Int; var clear = 0.0, sure = 1.0 }

    /// Темне чи бліде фото читаємо ще раз із вирівняним світлом і беремо те, що вийшло чіткіше.
    static func read(_ image: CGImage) throws -> Output {
        let first = try pass(image)
        guard first.sure < 0.62, let even = Imaging.ci.createCGImage(flat(CIImage(cgImage: image), radius: Double(min(image.width, image.height)) / 25), from: CGRect(x: 0, y: 0, width: image.width, height: image.height)) else { return first }
        let second = try pass(even)
        return second.clear > first.clear * 1.05 ? second : first
    }

    private static func pass(_ image: CGImage) throws -> Output {
        // Дрібний друк читається краще, якщо зображення збільшити.
        var input = image
        let short = CGFloat(min(image.width, image.height))
        if short < 800 {
            let f = CIFilter.lanczosScaleTransform()
            f.inputImage = CIImage(cgImage: image)
            f.scale = Float(min(3, 800 / short))
            if let o = f.outputImage, let c = Imaging.ci.createCGImage(o, from: o.extent.integral) { input = c }
        }
        // Довгий чек читаємо частинами: на цілому дрібний друк губиться.
        let w = CGFloat(input.width), h = CGFloat(input.height)
        var parts: [Word] = []
        var votes = [0, 0, 0, 0], clear = 0.0, all = 0.0
        let step = w * 1.9, count = h > w * 2.6 ? Int((h / step).rounded(.up)) : 1, part = h / CGFloat(count), lap = count > 1 ? w * 0.22 : 0
        for i in 0..<count {
            let from = max(0, CGFloat(i) * part - lap), to = min(h, CGFloat(i + 1) * part + lap)
            guard let tile = count == 1 ? input : input.cropping(to: CGRect(x: 0, y: from, width: w, height: to - from).integral) else { continue }
            let req = VNRecognizeTextRequest()
            req.recognitionLevel = .accurate
            req.recognitionLanguages = ["uk-UA", "en-US"]
            req.usesLanguageCorrection = true
            try Imaging.look(at: tile, [req])
            let k = (to - from) / h, low = 1 - to / h // частина → увесь чек
            for o in req.results ?? [] {
                guard let c = o.topCandidates(1).first else { continue }
                let b = CGRect(x: o.boundingBox.minX, y: low + o.boundingBox.minY * k, width: o.boundingBox.width, height: o.boundingBox.height * k)
                // Рядок із місця, де частини перекриваються, беремо лише раз.
                let depth = (1 - b.midY) * h
                if count > 1, depth < CGFloat(i) * part || depth >= CGFloat(i + 1) * part { continue }
                clear += Double(c.confidence) * Double(c.string.count); all += Double(c.string.count)
                let run = o.topRight.x - o.topLeft.x, rise = (o.topRight.y - o.topLeft.y) * k
                parts.append(Word(text: c.string, box: b, slope: run > 0.05 ? rise / run : 0, height: max(0.0001, abs(o.topLeft.y - o.bottomLeft.y) * k)))
                // Куди «біжить» текст — туди й повернуте фото.
                let dx = run * w, dy = rise * h
                if c.string.count >= 3 { votes[abs(dx) >= abs(dy) ? (dx >= 0 ? 0 : 2) : (dy > 0 ? 1 : 3)] += c.string.count }
            }
        }
        // Папір буває нахилений чи зігнутий: рядок рівняємо за нахилом сусідніх написів, інакше сума потрапляє в чужий рядок.
        func level(_ p: Word) -> CGFloat {
            var sum: CGFloat = 0, weight: CGFloat = 0
            for q in parts where q.box.width > 0.2 && abs(q.slope) < 0.3 {
                let near = q.box.width / (0.02 + abs(q.box.midY - p.box.midY))
                sum += q.slope * near; weight += near
            }
            return p.box.midY - (weight > 0 ? sum / weight : 0) * (p.box.midX - 0.5)
        }
        let lined = parts.map { (w: $0, y: level($0)) }.sorted { $0.y > $1.y }
        parts = lined.map(\.w)
        // Шматки на одній висоті — це один рядок чека.
        var rows: [[Word]] = [], at: CGFloat = 0
        for p in lined {
            if let ref = rows.last?.first, abs(at - p.y) < min(ref.height, p.w.height) * 0.5 {
                rows[rows.count - 1].append(p.w)
            } else { rows.append([p.w]); at = p.y }
        }
        return Output(rows: rows.map { $0.sorted { $0.box.minX < $1.box.minX }.map(\.text).joined(separator: " ") },
                      words: parts, turnsNeeded: votes.indices.max { votes[$0] < votes[$1] }!, clear: clear, sure: clear / max(1, all))
    }

    static func codes(_ image: CGImage) -> [String] {
        func read(_ i: CGImage) -> [String] {
            let req = VNDetectBarcodesRequest()
            req.symbologies = [.qr]
            try? Imaging.look(at: i, [req])
            return (req.results ?? []).compactMap(\.payloadStringValue)
        }
        var out = read(image)
        // Дрібний, блідий чи зім'ятий код: зменшуємо, згладжуємо і відділяємо чорне від білого за сусідніми точками.
        let base = CIImage(cgImage: image)
        for (width, blur, split) in [(700.0, 0.0, true), (700, 0.7, true), (1200, 1.2, false), (900, 0.7, true), (500, 0, true)] {
            if out.contains(where: { $0.contains("fn=") || $0.contains("tax.gov.ua") }) { break }
            let k = width / Double(image.width)
            if k > 1.6 { continue }
            var i = base.applyingFilter("CILanczosScaleTransform", parameters: [kCIInputScaleKey: k])
            let e = i.extent.integral
            if blur > 0 { i = i.clampedToExtent().applyingGaussianBlur(sigma: blur).cropped(to: e) }
            if split { i = flat(i, radius: width / 30).applyingFilter("CIColorThreshold", parameters: ["inputThreshold": 0.85]) }
            if let c = Imaging.ci.createCGImage(i, from: e) { out += read(c).filter { !out.contains($0) } }
        }
        return out
    }

    /// Прибирає тіні й тьмяне світло: кожну точку ділимо на середню яскравість довкола неї.
    private static func flat(_ i: CIImage, radius: Double) -> CIImage {
        let gray = i.applyingFilter("CIPhotoEffectMono"), e = i.extent.integral
        return gray.clampedToExtent().applyingGaussianBlur(sigma: radius).cropped(to: e).applyingFilter("CIDivideBlendMode", parameters: [kCIInputBackgroundImageKey: gray]).cropped(to: e)
    }
}

enum Parser {
    static func parse(_ rows: [String], qr: [String] = [], learner: Learner, now: Date = Date()) -> Reading {
        var r = Reading()
        r.keys = keys(rows, qr: qr)
        r.header = payment(rows) == nil ? Array(rows.prefix(6)) : [] // у банку шапка всім однакова
        let known = learner.recall(keys: r.keys, header: r.header) ?? (payment(rows) == nil ? learner.recall(near: blurred(rows)) : nil)
        let isPayment = payment(rows) != nil
        let named = qr.contains { $0.contains("novapay.ua") } ? ["ТОВ \"Нова пошта\""] : suppliers(rows) // чек NovaPay — це оплата Новій пошті
        r.candidates = named.map { Latin.name($0, isPayment: isPayment) }.reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
        if let known {
            let name = Latin.name(known.name, isPayment: isPayment)
            r.candidates.removeAll { $0 == name }
            r.candidates.insert(name, at: 0)
            r.supplierIsLearned = true
        }
        r.supplier = r.candidates.first ?? ""
        r.kind = Purpose.guess(rows)
        r.purpose = learner.purpose(kind: r.kind, keys: r.keys, shop: known)
        r.verdict = verdict(rows, qr: qr)
        r.stamp = stamp(qr)
        if let t = total(rows, qr: qr) { r.amount = t.amount; r.amountIsUncertain = t.uncertain }
        r.dateHits = dates(rows, qr: qr, dayFirst: known?.dayFirst, now: now)
        if !r.dateHits.isEmpty {
            let hit = r.dateHits[learner.pickDate(r.dateHits.map(\.features))]
            r.date = hit.date
            r.dateIsUncertain = hit.uncertain || hit.features[3] > 0
        }
        return r
    }

    /// Каса й номер чека з податкового QR: у різних чеків вони різні завжди.
    static func stamp(_ codes: [String]) -> String? {
        for q in codes {
            func part(_ k: String) -> String? { groups("[?&]\(k)=([^&\\s]+)", q).first?[1] }
            if let fn = part("fn"), let id = part("id") { return fn + "/" + id }
        }
        return nil
    }

    // MARK: Чи годиться для звіту

    static func verdict(_ rows: [String], qr: [String] = []) -> Verdict? {
        guard rows.joined().filter(\.isLetter).count >= 8 else { return nil }
        let lines = rows.map(folded), all = lines.joined(separator: "\n"), top = lines.prefix(10).joined(separator: "\n")
        func has(_ p: String, _ t: String) -> Bool { t.range(of: p, options: .regularExpression) != nil }
        let link = qr.compactMap(URL.init(string:)).first { $0.scheme == "https" && $0.host == "cabinet.tax.gov.ua" && $0.path.contains("check") }
        func v(_ l: Verdict.Level, _ t: String, _ w: String) -> Verdict { Verdict(level: l, title: t, why: w, link: link) }

        if let p = payment(rows), Latin.name(p.name) == "State Tax Service of Ukraine" { // саме отримувач: «Сайт ДПС» пишуть і на інших чеках
            return v(.good, "Сплата податку", "Квитанція банку підтверджує сплату податку чи збору.")
        }
        if payment(rows) != nil || has("ЧЕК ПЕРЕКАЗУ|ПЕРЕКАЗ КОШТІВ", all) {
            return v(.check, "Лише підтвердження оплати", "Додайте до нього фіскальний чек, накладну або акт від продавця.")
        }
        // На одній стрічці після фіскального чека буває ще й нефіскальний (бонуси), тож спершу прибираємо саме цей напис.
        let without = all.replacingOccurrences(of: #"НЕ\s?ФІСКАЛЬН\p{L}*(\s+ЧЕК)?"#, with: "", options: .regularExpression)
        let phrase = has(#"СКАЛЬНИЙ\s*Ч|ФІСК\p{L}{3,7}\s*ЧЕ"#, without)
        let number = has(#"(?<!\p{L})(ФН|ОН|@Н|ПРРО)[^\d\n]{0,6}\d{9,10}(?!\d)"#, all) || qr.contains { has(#"[?&]fn=\d{10}"#, $0) } || link != nil
        if lines.contains(where: { has(#"^\W*КО[ПНТ]\p{L}{0,2}[ІИ]Я\W*$"#, $0) }) || has(#"СЛУЖБОВ\p{L}{2}\s*ЧЕК"#, all) {
            return number ? v(.good, "Копія фіскального чека", "Є фіскальний номер.") : v(.check, "Копія без фіскального номера", "Номер ФН не прочитався. Перевірте його на папері.")
        }
        if number { return v(.good, "Фіскальний чек", "Є фіскальний номер" + (phrase ? " і напис «Фіскальний чек»." : ".")) }
        if phrase { return v(.check, "Звірте фіскальний номер", "Напис «Фіскальний чек» є, а номер ФН не прочитався. Перевірте його на папері.") }

        let taxCode = has(#"(ЄДРПОУ|ІПН|РНОКПП|КОД|ПН|ІД)[^\d\n]{0,14}\d{8,12}(?!\d)"#, all)
        if has("ГОСТ[ЬЕ]?ОВИЙ РАХ|ПРЕЧЕК|ПЕРЕДЧЕК|ПОПЕРЕДНІЙ ЧЕК|СПЛАТИТИ ЦЕЙ РАХУНОК", all) {
            return v(.bad, "Рахунок із закладу", "Це ще не чек. Попросіть фіскальний чек із номером ФН.")
        }
        if has(#"ТТН|ЕКСПРЕС.?НАКЛАДНА|ТОВАРНО.?ТРАНСПОРТНА"#, top) {
            return v(.bad, "Транспортна накладна", "Вона підтверджує доставку, а не покупку. Потрібна видаткова накладна або фіскальний чек.")
        }
        if lines.prefix(14).contains(where: { has(#"^\W*((ВИДАТКОВА|ТОВАРНА)\s+НАКЛ|НАКЛАДНА(?!\p{L}))"#, $0) }) {
            return taxCode ? v(.good, "Накладна", "Перевірте, чи є підпис або печатка: їх програма не бачить.")
                : v(.check, "Накладна без коду продавця", "Потрібні код ЄДРПОУ чи ІПН продавця, його підпис або печатка.")
        }
        if has(#"НАРЯД.?ЗАМОВЛЕННЯ"#, top) {
            return v(.check, "Наряд-замовлення", "Це замовлення робіт. Попросіть акт виконаних робіт і фіскальний чек.")
        }
        if has("КВИТАНЦІЯ", top), has("IBAN|ПРИЗНАЧЕННЯ ПЛАТЕЖУ", all) {
            return v(.check, "Лише підтвердження оплати", "Додайте до неї рахунок або акт від постачальника послуг.")
        }
        if lines.prefix(10).contains(where: { has(#"^\W*АКТ\s+(№|N|ЗДА|ПРИЙ|НАДАН|ВИКОН|ПРО )"#, $0) }) {
            return v(.good, "Акт", "Перевірте підписи обох сторін: їх програма не бачить.")
        }
        if has(#"РАХУНОК\s*([-–]\s*ФАКТУРА|НА ОПЛАТУ|№|N)|INVOICE"#, top) {
            return v(.bad, "Рахунок на оплату", "Він лише просить заплатити. Потрібна видаткова накладна, акт або фіскальний чек.")
        }
        if has(#"ТОВАРНИЙ\s*ЧЕК"#, all) {
            return v(.check, "Товарний чек", "Годиться лише від продавця, якому не потрібна каса, і з усіма його даними та підписом. Краще попросіть фіскальний.")
        }
        if has("ПРОЇЗДУ|ПОСАДОЧН|КВИТОК", top) { return v(.check, "Квиток", "Підтверджує поїздку. Збережіть і чек про оплату.") }
        if has(#"CONTACTLESS|МЕРЧАНТ|КВИТАНЦІЯ\W*КАСИРА|ПІДПИС ВЛАСНИКА|AID\W"#, all) {
            return v(.bad, "Чек термінала", "Він підтверджує лише оплату карткою. Потрібен фіскальний чек.")
        }
        if taxCode || has(#"MAC\W|(?<!\p{L})ЗН\W"#, all) || (startsReceipt(rows) && has("[ПЛ]ДВ", all)), has(#"СУМА|СПЛАТИ|РАЗОМ|ПДВ|ЧЕК\s*[№NРP#]"#, all) {
            return v(.check, "Не видно фіскального номера", "Можливо, низ чека обрізаний, закритий або нечіткий. Сфотографуйте чек повністю.")
        }
        return v(.bad, "Не фіскальний чек", "Не видно ні фіскального номера (ФН), ні напису «Фіскальний чек».")
    }

    /// Чек уже закінчився: далі може бути лише новий.
    static func isFinished(_ rows: [String]) -> Bool {
        rows.suffix(12).contains { folded($0).range(of: #"^\W*ФІСКАЛЬНИЙ\s*ЧЕК"#, options: .regularExpression) != nil }
    }
    static func letters(_ rows: [String]) -> String { rows.lazy.map { $0.filter(\.isLetter).uppercased() }.first { $0.count >= 5 } ?? "" }

    /// Шапка чека: юридична назва або податковий номер угорі сторінки.
    static func startsReceipt(_ rows: [String]) -> Bool {
        rows.prefix(10).enumerated().contains { i, row in
            let f = folded(row)
            if f.range(of: #"(?<!\p{L})(ПН|ІД|ІПН|ЄДРПОУ)\s*:?\s*\d{8,12}(?!\d)"#, options: .regularExpression) != nil { return true }
            if i < 6, f.range(of: #"^\W*((ВИДАТКОВА|ТОВАРНА)\s+)?НАКЛАДНА(?!\p{L})|^\W*РАХУНОК|^\W*ЧЕК ПЕРЕКАЗУ|ГОСТЬОВИЙ РАХУНОК"#, options: .regularExpression) != nil { return true }
            return i < 6 && !row.lowercased().contains("банк") && f.range(of: legal, options: .regularExpression) != nil
        }
    }

    /// Скільки заплачено. Суму на чеку друкують кілька разів, тож рядки «голосують» за своє число.
    static func total(_ rows: [String], qr: [String] = []) -> (amount: String, uncertain: Bool)? {
        // У QR фіскального чека сума записана точно.
        for q in qr where q.contains("tax.gov.ua") {
            if let g = groups(#"[?&]sm=(\d+)(?:[.,](\d{1,2}))?(?!\d)"#, q).first, let n = Int(g[1]), n > 0 { return ("\(n).\((g[2] + "00").prefix(2))", false) }
        }
        // «3.109,50», «6,164.00» і «2'139.70» → «3 109,50»
        let rows = rows.map {
            $0.replacingOccurrences(of: #"(?<![\d.,])(\d{1,3})(?:\.(\d{3}),|,(\d{3})\.)(\d{2})(?![\d.,]*\d)"#, with: "$1 $2$3.$4", options: .regularExpression)
                .replacingOccurrences(of: #"(?<=\d)['’ʼ`‘](?=\d{3}[.,]\d{2})"#, with: " ", options: .regularExpression)
        }
        let number = #"(?<![\d.,/*-])(\d{1,3}(?: \d{3})+|\d{1,7})[.,] ?(\d{2})(?![\d.,]*\d)"#
        func numbers(_ r: String) -> [Int] {
            // «З 000.00»: літера З замість трійки
            let t = r.replacingOccurrences(of: #"(?<![\p{L}\d])[Зз](?= ?\d{3}[.,]\d{2})"#, with: "3", options: .regularExpression)
            return groups(number, t).compactMap { Int(($0[1] + $0[2]).replacingOccurrences(of: " ", with: "")) }
        }
        func alone(_ r: String) -> Int? {
            r.range(of: #"^[^\d]{0,3}[\d ]+[.,] ?\d{2}\s*(грн|uah|₴)?\.?$"#, options: [.regularExpression, .caseInsensitive]) != nil ? numbers(r).first : nil
        }
        let labels: [(String, Int)] = [
            (#"сума разом|загальна сума|загалом сплачено|варт="#, 4), (#"до (с|о)плати|до смати|^\W*сума(?!\p{L})|^\W*total"#, 3),
            (#"разом|всього|усього|на суму|безготівков|готівк|картк|плат\. карта"#, 2)]
        let skip = #"без пдв|сума пдв|комісі|зни[жчк]|балів|решта|всього за (робот|товар|послуги)|кешбек|літерами|залишок|на рахунок|скарбнич|копілк|заокруг|закругл|отримано|гривень|гривн"#
        var votes: [Int: Int] = [:], order: [Int] = []
        for (i, row) in rows.enumerated() {
            let low = row.lowercased()
            guard let w = labels.first(where: { low.range(of: $0.0, options: .regularExpression) != nil })?.1 else { continue }
            let vatIncluded = low.contains("з пдв") || low.hasPrefix("варт=")
            if low.range(of: skip, options: .regularExpression) != nil || (low.contains("пдв") && !vatIncluded) { continue }
            // Число або в цьому ж рядку, або окремо поруч: спершу нижче, потім вище.
            let near = [i + 1, i + 2].first { j in j < rows.count && alone(rows[j]) != nil && !rows[(i + 1)...j].contains { $0.lowercased().contains("пдв") } }.flatMap { alone(rows[$0]) }
                ?? [i - 1, i - 2].filter { $0 >= 0 }.compactMap { alone(rows[$0]) }.max()
            guard let n = numbers(row).first ?? near, n > 0 else { continue }
            if votes[n] == nil { order.append(n) }
            votes[n, default: 0] += w
        }
        let all = rows.flatMap(numbers), often = Dictionary(all.map { ($0, 1) }, uniquingKeysWith: +)
        guard let top = votes.values.max() else {
            // Слово «СУМА» не прочиталося: беремо найбільше число з «грн», яке надруковане хоч двічі.
            let paid = rows.filter { $0.range(of: #"\d\s*(грн|uah|₴)\W*$"#, options: [.regularExpression, .caseInsensitive]) != nil }.flatMap(numbers).filter { often[$0]! > 1 }.max()
            return paid.map { (String(format: "%d.%02d", $0 / 100, $0 % 100), true) }
        }
        var best = order.filter { votes[$0] == top }.last!
        // ПДВ друкують поруч із сумою. Якщо на чеку є число рівно в шість разів більше, то це й є сума, а знайдене — податок 20%.
        if rows.contains(where: { $0.range(of: "[пn][дd][вb]|лдв", options: [.regularExpression, .caseInsensitive]) != nil }) {
            let near = all.filter { abs($0 - best * 6) <= 3 }
            if let whole = near.first { best = whole; return (String(format: "%d.%02d", best / 100, best % 100), near.count < 2) }
        }
        if let whole = often.first(where: { abs($0.key - best * 6) <= 3 && $0.value > 1 })?.key { return (String(format: "%d.%02d", whole / 100, whole % 100), true) }
        return (String(format: "%d.%02d", best / 100, best % 100), votes.contains { $0.key != best && $0.value * 2 > top })
    }

    struct Payee { var name: String; var keys: [String] }

    /// Банківська квитанція: важливий отримувач, а не банк. nil — звичайний чек.
    static func payment(_ rows: [String]) -> Payee? {
        func starts(_ r: String, _ w: [String]) -> Bool { let l = r.lowercased(); return w.contains { l.hasPrefix($0) } }
        guard let at = rows.firstIndex(where: { starts($0, ["отримувач", "одержувач"]) }),
              rows.prefix(at).contains(where: { starts($0, ["відправник", "платник"]) }) else { return nil }
        var block = Array(rows[at...].prefix(9))
        if let end = block.firstIndex(where: { starts($0, ["деталі", "сума", "призначення"]) }) { block = Array(block[..<end]) }
        let label = #"^\s*(отримувач|одержувач)?[\s:]*((імʼя|ім'я|ім’я|ім`я|назва|найменування)(\s*/\s*піб)?)?[\s:]*"#
        var name = ""
        for (i, r) in block.prefix(3).enumerated() where name.isEmpty {
            let named = !groups(#"^\s*(імʼя|ім'я|ім’я|ім`я|назва|найменування)"#, r).isEmpty
            if i > 0, !named { continue }
            var t = clean(r.replacingOccurrences(of: label, with: "", options: [.regularExpression, .caseInsensitive]))
            if !groups(#"\d{9}|банк одерж"#, t).isEmpty { t = "" }
            // «Найменування/ПІБ:» окремо, а сама назва — на наступних рядках.
            var next = i + 1
            func more() -> String? {
                guard next < block.count, groups(#"номер|податков|рахун|надавач|призначен|платіжн|\d{8}|^\s*(банк|код)"#, block[next]).isEmpty else { return nil }
                next += 1
                return block[next - 1]
            }
            if named, t.filter(\.isLetter).count < 3, let m = more() { t = clean(m) }
            if named, !groups(#"^фізична особа"#, t).isEmpty, t.split(separator: " ").count < 6, let m = more() { t = clean(t + " " + m) }
            if named, folded(t).hasPrefix("ТОВАРИСТВО"), isUnfinished(t), let m = more() { t = clean(t + " " + m) }
            if t.lowercased().contains("нова пошта") { t = "ТОВ \"Нова пошта\"" }
            if t.filter(\.isLetter).count >= 3 { name = shorten(t) }
        }
        var keys: [String] = []
        for r in block {
            let digits = r.replacingOccurrences(of: #"(?<=\d) (?=\d)"#, with: "", options: .regularExpression)
            for g in groups(#"(?<!\d)(\d{27})(?!\d)"#, digits) { keys.append(mark(g[1])) }
            // Банк друкує картку то повністю, то із зірочками, тому беремо лише видимі в обох випадках цифри.
            for g in groups(#"(?<!\d)(\d{6})(?:\d{6}|[*xXхХ•]{4,8})(\d{4})(?!\d)"#, digits) { keys.append(mark(g[1] + g[2])) }
        }
        if !name.isEmpty { keys.append("імʼя " + name.lowercased()) }
        return Payee(name: name, keys: keys)
    }

    /// Номер картки чи рахунку в пам'ять не пишемо: лише короткий відбиток, з якого номер не відновити.
    private static func mark(_ number: String) -> String {
        "рахунок " + SHA256.hash(data: Data(number.utf8)).prefix(4).map { String(format: "%02x", $0) }.joined()
    }

    /// Номери, що належать магазину: спершу податкові (ПН, ІД, ЄДРПОУ), потім каса (ФН, ЗН).
    /// Беремо лише підписані: інакше сплутаємо з кодом товару, банку чи телефоном.
    static func keys(_ rows: [String], qr: [String]) -> [String] {
        if let p = payment(rows) { return p.keys }
        var tax: [String] = [], till: [String] = []
        for (i, row) in rows.enumerated() {
            let f = folded(row)
            if i < 14 {
                // «МФО 336677, ЄДРПОУ …» — це код банку, а не продавця.
                let f = f.replacingOccurrences(of: #"МФО\D{0,3}\d{6}\W+ЄДРПОУ\W*\d{8}"#, with: "", options: .regularExpression)
                for g in groups(#"(?<!\p{L})(?:ПН|ТН|ІД|ТД|ІD|ІПН|ЄДРПОУ|РНОКПП)[\s:№.]{0,3}(\d{12}|\d{10}|\d{8})(?!\d)"#, f) { tax.append(g[1]) }
                // Без підпису — лише якщо в рядку майже немає слів, інакше це код товару.
                if row.filter(\.isLetter).count <= 6 { for g in groups(#"(?<![\d*Xx+])(?!380)(\d{12})(?!\d)"#, row) { tax.append(g[1]) } }
            }
            for g in groups(#"(?<!\p{L})(?:ФН|ПРРО)[\s:]{0,3}(\d{10})(?!\d)"#, f) { till.append(g[1]) }
        }
        for q in qr { for g in groups(#"[?&]fn=(\d{10})"#, q) { till.append(g[1]) } }
        return (tax + till).reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    }

    /// Номери з шапки, у яких папір чи світло могли з'їсти цифру: «ПН 228/3582610 4», «324.355115247».
    static func blurred(_ rows: [String]) -> [String] {
        rows.prefix(14).flatMap { groups(#"\d[\d ./]{9,14}\d"#, $0) }.map { $0[0].filter(\.isNumber) }.filter { (11...13).contains($0.count) }
    }

    // MARK: Дата

    static let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = .current
        return c
    }()

    private static let months: [(String, Int)] = [
        ("січ", 1), ("лют", 2), ("берез", 3), ("квіт", 4), ("трав", 5), ("черв", 6), ("лип", 7), ("серп", 8),
        ("верес", 9), ("жовт", 10), ("листоп", 11), ("груд", 12),
        ("jan", 1), ("feb", 2), ("mar", 3), ("apr", 4), ("may", 5), ("jun", 6), ("jul", 7), ("aug", 8),
        ("sep", 9), ("oct", 10), ("nov", 11), ("dec", 12),
    ]

    /// «груд.», «вер», «cepn» (латинські літери замість українських), «Sep».
    private static func month(_ word: String) -> Int? {
        func find(_ w: String) -> Int? { w.count < 3 ? nil : months.first { w.hasPrefix($0.0) || $0.0.hasPrefix(w) }?.1 }
        let twins: [Character: Character] = ["a": "а", "b": "в", "c": "с", "e": "е", "i": "і", "k": "к", "m": "м", "n": "п", "o": "о", "p": "р", "t": "т", "x": "х", "y": "у"]
        return find(word) ?? find(String(word.map { twins[$0] ?? $0 }))
    }

    static func dates(_ rows: [String], qr: [String] = [], dayFirst known: Bool? = nil, now: Date = Date()) -> [DateHit] {
        let letters = rows.joined(separator: " ").unicodeScalars.filter { CharacterSet.letters.contains($0) }
        let cyr = letters.filter { (0x400...0x52F).contains($0.value) }.count
        let ukrainian = Double(cyr) > Double(letters.count) * 0.3

        var hits: [DateHit] = []
        func add(_ y: Int, _ m: Int, _ d: Int, _ uncertain: Bool, _ i: Int, fullYear: Bool, dayFirst: Bool? = nil, fromQR: Bool = false) {
            guard (1...12).contains(m), (1...31).contains(d),
                  let date = calendar.date(from: DateComponents(year: y < 100 ? 2000 + y : y, month: m, day: d, hour: 12)),
                  calendar.component(.day, from: date) == d,
                  date < now.addingTimeInterval(86400 * 1.5), date > now.addingTimeInterval(-86400 * 3653) else { return }
            let low = fromQR ? "" : rows[i].lowercased()
            let time = !groups(#"(?<![\d.\-/])([01]?\d|2[0-3])[:\-]\s?[0-5]\d([:\-][0-5]\d)?(?![\d.\-/])"#, low).isEmpty
            // Дата самої накладної, а не договору чи рахунку, на які вона посилається.
            let word = ["дата", "date", "час", "надруков", "накладна"].contains(where: low.contains) || low.hasPrefix("від ")
            let other = ["договір", "договор", "підстава", "довірен", "замовлення №"].contains(where: low.contains)
            let bad = ["термін", "дійсн", "придатн", "народж", "версі", "ліценз", "відпр", "приб", "діє", " до ", "планов", "expir", "valid", "return", "best before"].contains(where: low.contains)
            // «04.09.2025 - 17.09.2025» — строк акції, а не покупка
            let period = !groups(#"(\d{2}[./]\d{2}[./]\d{2,4})\s?[-–—]\s?\d{2}[./]\d{2}[./]\d{2,4}"#, low).isEmpty
            hits.append(DateHit(date: date, uncertain: uncertain, dayFirst: dayFirst, features: [
                fullYear ? 1 : 0, time ? 1 : 0, word ? 1 : 0, bad || period || other ? 1 : 0, Double(i) / Double(max(1, rows.count)), fromQR ? 1 : 0]))
        }

        // У QR фіскального чека дата записана точно.
        for q in qr {
            for g in groups(#"[?&]date=(20\d{2})-?(\d{2})-?(\d{2})"#, q) { add(Int(g[1])!, Int(g[2])!, Int(g[3])!, false, 0, fullYear: true, fromQR: true) }
        }
        for (i, row) in rows.enumerated() {
            let before = hits.count
            for g in groups(#"(?<![\d.\-/])(\d{4})\s?[.\-/]\s?(\d{1,2})\s?[.\-/]\s?(\d{1,2})(?!\d)"#, row) {
                add(Int(g[1])!, Int(g[2])!, Int(g[3])!, false, i, fullYear: true)
            }
            for g in groups(#"(?<![\d.\-/])(\d{1,2})\s?([.,\-/])\s?(\d{1,2})\s?[.,\-/]\s?(20\d{2}(?=\d{2}[:\-])|\d{4}(?!\d|[.\-/]\d)|\d{2}(?!\d|[.\-/]\d))"#, row) {
                let a = Int(g[1])!, b = Int(g[3])!, y = Int(g[4])!
                let first = a > 12 ? true : b > 12 ? false : (known ?? (ukrainian || g[2] == "."))
                let twoWays = a <= 12 && b <= 12 && a != b
                add(y, first ? b : a, first ? a : b, twoWays && !ukrainian && known == nil, i, fullYear: g[4].count == 4, dayFirst: twoWays || a != b ? first : nil)
            }
            // Стерті крапки: «18 12 2026 18:34:10».
            if hits.count == before {
                for g in groups(#"(?<!\d)(\d{2})[\s.,:\-/]{1,2}(\d{2})[\s.,:\-/]{1,2}(20\d{2})\s+(?:час\s*)?\d{2}[:.\-]\d{2}"#, row) {
                    add(Int(g[3])!, Int(g[2])!, Int(g[1])!, false, i, fullYear: true)
                }
                // «13 12 26 18-00-34» і «10 12-2026»
                for g in groups(#"(?<!\d)(\d{2})[\s.](\d{2})[\s.](2\d)\s+\d{2}[:\-]\d{1,2}[:\-]\d{2}(?!\d)|(?<!\d)(\d{2})\s(\d{2})[.\-](20\d{2})(?!\d)"#, row) {
                    let d = g[1].isEmpty ? Array(g[4...6]) : Array(g[1...3])
                    add(Int(d[2])!, Int(d[1])!, Int(d[0])!, true, i, fullYear: d[2].count == 4)
                }
            }
            let low = row.lowercased()
            // «від 16 липня 2026 р.», «"16" липня 2026», «16 липня 20 26 р.»
            for g in groups(#"(?<!\d)(\d{1,2})[\s.\-"'«»“”„_]*(\p{L}{3,})[\s.,\-_]*(\d{4}|20[\s_]{1,3}\d{2}(?!\d))"#, low) {
                if let m = month(g[2]) { add(Int(g[3].filter(\.isNumber))!, m, Int(g[1])!, false, i, fullYear: true) }
            }
            for g in groups(#"(?<!\d)(\d{1,2})-(\p{L}{3,})-(\d{2})(?!\d)"#, low) {
                if let m = month(g[2]) { add(Int(g[3])!, m, Int(g[1])!, false, i, fullYear: false) }
            }
            for g in groups(#"(\p{L}{3,})[\s.]*(\d{1,2})(?:st|nd|rd|th)?[\s,.]+(\d{4})"#, low) {
                if let m = month(g[1]) { add(Int(g[3])!, m, Int(g[2])!, false, i, fullYear: true) }
            }
        }
        // Поруч із покупкою бувають старі дати ліцензій і сертифікатів.
        if let last = hits.map(\.date).max() { for i in hits.indices where last.timeIntervalSince(hits[i].date) > 86400 * 300 { hits[i].features[3] = 1 } }
        return hits
    }

    static func groups(_ pattern: String, _ s: String) -> [[String]] {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return [] }
        let ns = s as NSString
        return re.matches(in: s, range: NSRange(location: 0, length: ns.length)).map { m in
            (0..<m.numberOfRanges).map { m.range(at: $0).location == NSNotFound ? "" : ns.substring(with: m.range(at: $0)) }
        }
    }

    // MARK: Постачальник

    /// Латинські двійники → кирилиця: розпізнавання часто читає «ТОВ» як «TOB».
    private static let twins: [Character: Character] = [
        "A": "А", "B": "В", "C": "С", "E": "Е", "H": "Н", "I": "І", "K": "К", "M": "М", "O": "О", "P": "Р", "T": "Т", "X": "Х", "Y": "У",
    ]
    static func folded(_ s: String) -> String { String(s.uppercased().map { twins[$0] ?? $0 }) }

    private static let longLLC = #"ТОВАРИСТВО\s+З\s+\p{L}{7,11}\s+ВІДПО\p{L}+"#
    private static let legal = #"(?<!\p{L})(ТОВАРИСТВО|ПРИВАТНЕ\s+ПІДПРИЄМСТВО|ТЗОВ|ТОВ|ФОП|ПІІ|ПРАТ|ПАТ|АТ|ПП|ДП|КП|ФІЗИЧНА\s+ОСОБА)(?!\p{L})"#
    private static let english = #"(?<!\p{L})(LLC|L\.L\.C|INC|LTD|CORP|GMBH|LLP)(?!\p{L})"#
    private static let noise = ["чек", "адрес", "вул", "просп", "м.", "місто", "обл", "каса", "касир", "тел", "єдрпоу", "ід ", "іпн", "пн ", "зн ", "фн ",
                                "пр-т", "пр.", "буд", "район", "р-н", "київ", "київ:", "трц", "трк", "село", "артикул", "арт.",
                                "дата", "ласкаво", "дякуємо", "вітаємо", "сума", "receipt", "invoice", "welcome", "thank", "phone", "tel", "www", "http",
                                "street", " ave", " blvd", "store #", "cashier", "квитанц", "накладна", "підсумок", "попередня", "піб", "покупець", "відомість", "e-mail", "email", "рахунок", "замовлення", "наряд", "переказ", "відправник", "виконавець", "розрахунку", "registration", "date", "оператор", "ідентиф", "магазин №"]

    static func suppliers(_ rows: [String]) -> [String] {
        if let p = payment(rows), !p.name.isEmpty { return [p.name] }
        // Чек NovaPay — це оплата Новій пошті: як і в банку, постачальник — отримувач.
        if case let top = rows.prefix(14).joined(separator: " ").lowercased(), top.contains("переказ"), top.range(of: #"нова\W|овапей|novapay"#, options: .regularExpression) != nil { return ["ТОВ \"Нова пошта\""] }
        if payment(rows) != nil { return [] }
        let rows = rows.map { row in
            row.replacingOccurrences(of: #"(?<=\p{Ll})"(?=\p{Ll})"#, with: "’", options: .regularExpression) // Сем"янів
                .replacingOccurrences(of: #"(?<!\p{L})ФО\s?[-–]\s?П(?!\p{L})"#, with: "ФОП", options: .regularExpression)
        }
        let head = Array(rows.prefix(max(8, rows.count / 2)))
        var out: [String] = []
        func add(_ s: String) {
            let t = clean(s.replacingOccurrences(of: #"^\s*[ПP][ІIi][БB][:/\s]*"#, with: "", options: .regularExpression))
            // «ТОВ БУТ 147,00» — це товар або уламок рядка з ціною.
            if t.range(of: #"\d[.,]\d{2}(?!\d)"#, options: .regularExpression) != nil { return }
            if t.filter(\.isLetter).count >= 3, !out.contains(where: { $0.caseInsensitiveCompare(t) == .orderedSame }) { out.append(t) }
        }

        for (i, row) in head.enumerated() {
            let f = folded(row)
            guard f.count == row.count, let r = f.range(of: legal, options: .regularExpression) else { continue }
            if row.range(of: #"банк|авал[ьй]|aval"#, options: [.regularExpression, .caseInsensitive]) != nil { continue } // еквайр, а не продавець
            let start = f.distance(from: f.startIndex, to: r.lowerBound)
            var name = String(row.dropFirst(start))
            var next = i + 1
            // Назва могла перенестися на наступні рядки.
            while next < min(head.count, i + 4), isUnfinished(name), !(next == i + 1 && isAddress(head[next])) { name += " " + head[next].replacingOccurrences(of: #"^Постачальник:?\s*"#, with: "", options: .regularExpression); next += 1 }
            add(shorten(name))
        }
        for i in head.indices.dropLast() where i < 14 && head[i].range(of: #"^\W*Продавець\s*:\s*$"#, options: [.regularExpression, .caseInsensitive]) != nil { add(head[i + 1]) }
        for row in head.prefix(4) { for g in groups(#"^\W*магазин\s+['"«“](.{3,40}?)['"»”*]"#, row) { add(g[1]) } }
        for row in head where row.range(of: english, options: [.regularExpression, .caseInsensitive]) != nil { add(row) }
        // Без юридичної назви дивимось лише на шапку: далі йдуть товари й оплата.
        let end = head.firstIndex { $0.range(of: #"^\W*(сума|картка|безготівк|готівк|до сплати|чек\b|каса\b|касир)"#, options: [.regularExpression, .caseInsensitive]) != nil } ?? head.count
        for (i, row) in head.prefix(min(8, end)).enumerated() {
            // Під «Покупець:» стоїть твоє імʼя, а не магазин.
            if i > 0, ["покупець", "платник", "bill to", "billed to"].contains(where: head[i - 1].lowercased().contains) { continue }
            let low = row.lowercased()
            let letters = row.filter(\.isLetter).count
            if groups(#"банк|пумб|pumb"#, low).isEmpty, letters >= 3, Double(letters) > Double(row.count) * 0.55, !noise.contains(where: low.contains) { add(row) }
        }
        return Array(out.prefix(6))
    }

    private static func isAddress(_ s: String) -> Bool { s.range(of: #"^\W*(АЗ[СК]|магазин|україна|вул|м\.)(?!\p{L})|\p{L}ська обл"#, options: [.regularExpression, .caseInsensitive]) != nil }
    private static func isUnfinished(_ s: String) -> Bool {
        let f = folded(s)
        if f.hasPrefix("ТОВАРИСТВО"), f.range(of: longLLC, options: .regularExpression) == nil { return true }
        let rest = f.replacingOccurrences(of: longLLC, with: "", options: .regularExpression)
            .replacingOccurrences(of: legal, with: "", options: .regularExpression)
            .replacingOccurrences(of: "ПІДПРИЄМЕЦЬ", with: "")
        if rest.filter(\.isLetter).count < 2 { return true }
        if s.contains("«"), !s.contains("»") { return !s.contains("\"") }
        // Остання лапка відкрила слово і не закрилась: «"ТОРГОВИЙ ДІМ "СИСТЕМИ».
        if s.filter({ $0 == "\"" }).count == 2, s.range(of: #"\s"\p{L}[^"]*$"#, options: .regularExpression) != nil { return true }
        return s.filter { $0 == "\"" }.count == 1 && !s.contains("”") && !s.contains("»")
    }

    private static func shorten(_ s: String) -> String {
        let f = folded(s)
        if f.count == s.count, let r = f.range(of: longLLC, options: .regularExpression) {
            return "ТОВ" + String(s.dropFirst(f.distance(from: f.startIndex, to: r.upperBound)))
        }
        // Саму абревіатуру завжди пишемо кирилицею.
        if let r = f.range(of: "^" + legal, options: .regularExpression) {
            let n = f.distance(from: f.startIndex, to: r.upperBound), form = f.prefix(n), rest = String(s.dropFirst(n))
            return (form.hasPrefix("ПРИВАТНЕ") ? "ПП" : String(form)) + (rest.first.map { "\"«“".contains($0) } == true ? " " : "") + rest
        }
        return s
    }

    private static func clean(_ s: String) -> String {
        s.replacingOccurrences(of: #"\s*#.*$"#, with: "", options: .regularExpression)
            // Після назви в накладній ідуть рахунок і адреса.
            .replacingOccurrences(of: #"(?<=\p{L}{3})["»]?[\s,]+([РрPpПп]\s?/\s?[РрPp](?!\p{L})|UA\d{2}).*$"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"(?<=\p{L})\s+(?=["”»]\s*$)"#, with: "", options: .regularExpression) // «АРГОН "»
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: " .,;:*-–—_=|/\\"))
    }
}

enum Naming {
    private static func formatter(_ f: String) -> DateFormatter {
        let d = DateFormatter()
        d.locale = Locale(identifier: "en_US_POSIX")
        d.calendar = Parser.calendar
        d.isLenient = false
        d.dateFormat = f
        return d
    }
    static let screen = formatter("MM/dd/yy")
    // На диску замість «/» стоїть «:», а Finder показує «/».
    static func shown(_ url: URL) -> String { url.lastPathComponent.replacingOccurrences(of: ":", with: "/") }

    static func parse(_ s: String) -> Date? {
        guard let g = Parser.groups(#"^\s*(\d{1,2})[/.\-](\d{1,2})[/.\-](\d{4}|\d{2})\s*$"#, s).first else { return nil }
        let y = Int(g[3])!, m = Int(g[1])!, d = Int(g[2])!
        guard (1...12).contains(m), (1...31).contains(d),
              let date = Parser.calendar.date(from: DateComponents(year: y < 100 ? 2000 + y : y, month: m, day: d, hour: 12)),
              Parser.calendar.component(.day, from: date) == d else { return nil }
        return date
    }

    /// Назва файлу, як її покаже Finder: «12/23/26 ТОВ "Сільпо-Фуд"».
    static func title(_ date: Date, _ supplier: String) -> String {
        let name = supplier.replacingOccurrences(of: ":", with: "-")
            .components(separatedBy: .controlCharacters).joined(separator: " ")
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: " ."))
        return (screen.string(from: date) + " " + name.prefix(90)).trimmingCharacters(in: .whitespaces)
    }

    static func freeURL(for date: Date, _ supplier: String = "", in folder: URL) -> URL {
        let base = title(date, supplier).replacingOccurrences(of: "/", with: ":")
        var url = folder.appendingPathComponent(base + ".pdf"), n = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = folder.appendingPathComponent("\(base) \(n).pdf"); n += 1
        }
        return url
    }
}

// MARK: Фінзвіт

enum Report {
    /// Рядок звіту: дата, постачальник, призначення, чек Y. Сума йде окремо, бо її колонка залежить від категорії.
    static func row(_ date: Date, _ supplier: String, _ purpose: String) -> String {
        [Naming.screen.string(from: date), supplier, purpose, "Y"]
            .map { $0.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression) }.joined(separator: "\t")
    }
}

// MARK: Латиниця

/// Назва постачальника англійськими літерами: ФОП КОВАЛЬ ДАРІЯ ВОЛОДИМИРІВНА → PE "KOVAL DARIIa".
/// Літери за українським стандартом (постанова № 55); складені пишуться як «Ia», «Kh» і серед великих.
enum Latin {
    private static let plain: [Character: String] = [
        "а": "a", "б": "b", "в": "v", "г": "h", "ґ": "g", "д": "d", "е": "e", "є": "ie", "ж": "zh", "з": "z", "и": "y",
        "і": "i", "ї": "i", "й": "i", "к": "k", "л": "l", "м": "m", "н": "n", "о": "o", "п": "p", "р": "r", "с": "s",
        "т": "t", "у": "u", "ф": "f", "х": "kh", "ц": "ts", "ч": "ch", "ш": "sh", "щ": "shch", "ь": "", "ю": "iu", "я": "ia",
        "ы": "y", "э": "e", "ё": "io", "ъ": ""]
    private static let first: [Character: String] = ["є": "ye", "ї": "yi", "й": "y", "ю": "yu", "я": "ya"]

    static func letters(_ s: String) -> String {
        guard s.range(of: #"\p{Cyrillic}"#, options: .regularExpression) != nil else { return s }
        let s = s.replacingOccurrences(of: #"(?<=\p{L})['ʼ’`](?=\p{L})"#, with: "", options: .regularExpression)
        var out = "", prev: Character = " "
        for c in s {
            let low = Character(c.lowercased())
            if var t = (prev.isLetter ? nil : first[low]) ?? plain[low] {
                if low == "г", "зЗzZ".contains(prev) { t = "gh" }
                out += c.isUppercase ? t.prefix(1).uppercased() + t.dropFirst() : t
            } else { out.append(c) }
            prev = c
        }
        return out
    }

    /// Уже латинські назви не чіпає.
    static func name(_ s: String, isPayment: Bool = false) -> String {
        guard s.range(of: #"\p{Cyrillic}"#, options: .regularExpression) != nil else { return s }
        func has(_ p: String, _ t: String) -> Range<String.Index>? { t.range(of: p, options: [.regularExpression, .caseInsensitive]) }
        if has(#"^(ГУК|УК|ГУ|ДПС|Головне управління (ДПС|ДКС|Держ))(?!\p{L})"#, s) != nil { return "State Tax Service of Ukraine" }

        if has(#"макдональдз"#, s) != nil { return "McDonalds" }
        var t = s.replacingOccurrences(of: #"[«»“”„]"#, with: "\"", options: .regularExpression)
            .replacingOccurrences(of: #"(?<!\p{L})['’]|['’](?!\p{L})"#, with: "\"", options: .regularExpression)
        let form = has(#"^\s*(ФО[ПЛ]|ФІЗИЧНА ОСОБА\s*[-–—]?\s*ПІДП\p{L}*)(?!\p{L})"#, t)
        let bare = (form.map { String(t[$0.upperBound...]) } ?? t).replacingOccurrences(of: "\"", with: "")
        var words = bare.split(whereSeparator: \.isWhitespace).map(String.init)
        let patronymic = words.count == 3 && has(#"(ович|евич|йович|ілліч|кузьмич|лукич|івна|ївна)$"#, words[2]) != nil
        if patronymic { words.removeLast() }
        if form != nil || (patronymic && !isPayment) { return "PE \"" + letters(words.joined(separator: " ")) + "\"" }
        if patronymic { return letters(words.joined(separator: " ")) }

        t = t.replacingOccurrences(of: #"^\s*ТЗОВ(?!\p{L})"#, with: "ТОВ", options: .regularExpression)
        // «ТОВ "Петрол Контракт", АЗС з магазином…» — адреса після лапок зайва
        if t.filter({ $0 == "\"" }).count >= 2, let q = t.lastIndex(of: "\""), t[..<q].last != " " { t = String(t[...q]) }
        // «"ТОРГОВИЙ ДІМ "СИСТЕМИ"» → «ТОРГОВИЙ ДІМ "СИСТЕМИ"»
        if t.filter({ $0 == "\"" }).count == 3, let q = t.firstIndex(of: "\"") { t.remove(at: q) }
        return letters(t)
    }
}
