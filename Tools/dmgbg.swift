import AppKit
// Фон вікна .dmg, 640×440: підказка і стрілка від програми до папки «Програми».
let out = CommandLine.arguments[1]
func col(_ v: UInt32) -> NSColor { NSColor(srgbRed: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1) }
let W: CGFloat = 640, H: CGFloat = 440
var reps: [NSBitmapImageRep] = []
for s in [1, 2] {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(W) * s, pixelsHigh: Int(H) * s, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: W, height: H)
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    col(0xCFD8DE).setFill(); NSRect(x: 0, y: 0, width: W, height: H).fill()
    func text(_ t: String, _ size: CGFloat, _ w: NSFont.Weight, _ c: UInt32, top: CGFloat, condensed: Bool = false) {
        let p = NSMutableParagraphStyle(); p.alignment = .center
        let f = condensed ? NSFont.systemFont(ofSize: size, weight: w, width: .condensed) : NSFont.systemFont(ofSize: size, weight: w)
        (t as NSString).draw(in: NSRect(x: 20, y: H - top - size * 1.4, width: W - 40, height: size * 1.4), withAttributes: [.font: f, .foregroundColor: col(c), .paragraphStyle: p])
    }
    text("Перетягніть «Чеки» в папку «Програми»", 30, .heavy, 0x1C2733, top: 28, condensed: true)
    // Стрілка між іконками (центри x=160 та x=480, 190 від верху)
    let y = H - 190
    let a = NSBezierPath(); a.lineWidth = 9; a.lineCapStyle = .round; a.lineJoinStyle = .round
    a.move(to: NSPoint(x: 252, y: y)); a.line(to: NSPoint(x: 384, y: y))
    a.move(to: NSPoint(x: 356, y: y + 27)); a.line(to: NSPoint(x: 386, y: y)); a.line(to: NSPoint(x: 356, y: y - 27))
    col(0x4038B8).setStroke(); a.stroke()
    reps.append(rep)
}
let img = NSImage(size: NSSize(width: W, height: H)); reps.forEach(img.addRepresentation)
try! img.tiffRepresentation!.write(to: URL(fileURLWithPath: out))
