import AppKit
// Іконка: чек, що виїжджає зі щілини, на синьо-фіолетовому тлі.
let dir = CommandLine.arguments[1]
try! FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
for (pt, scale) in [(16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2), (256, 1), (256, 2), (512, 1), (512, 2)] {
    let px = pt * scale
    let c = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.scaleBy(x: CGFloat(px) / 1024, y: CGFloat(px) / 1024)
    func col(_ v: UInt32) -> CGColor { CGColor(srgbRed: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1) }
    c.addPath(CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 185, cornerHeight: 185, transform: nil)); c.setFillColor(col(0x4038B8)); c.fillPath()
    c.addPath(CGPath(roundedRect: CGRect(x: 232, y: 728, width: 560, height: 52), cornerWidth: 26, cornerHeight: 26, transform: nil)); c.setFillColor(col(0x1D1866)); c.fillPath()
    c.move(to: CGPoint(x: 292, y: 754)); c.addLine(to: CGPoint(x: 732, y: 754)); c.addLine(to: CGPoint(x: 732, y: 270))
    for i in 0..<5 { let x = 732 - CGFloat(i) * 88; c.addLine(to: CGPoint(x: x - 44, y: 222)); c.addLine(to: CGPoint(x: x - 88, y: 270)) }
    c.closePath(); c.setFillColor(col(0xF6F8F9)); c.fillPath()
    c.setFillColor(col(0x1C2733)); c.fill(CGRect(x: 352, y: 610, width: 320, height: 56))
    c.setFillColor(col(0x9FACB8)); for y in [520, 450] { c.fill(CGRect(x: 352, y: y, width: 190, height: 30)); c.fill(CGRect(x: 592, y: y, width: 80, height: 30)) }
    c.setFillColor(col(0x4038B8)); c.fill(CGRect(x: 352, y: 340, width: 320, height: 52))
    let rep = NSBitmapImageRep(cgImage: c.makeImage()!)
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(dir)/icon_\(pt)x\(pt)\(scale == 2 ? "@2x" : "").png"))
}
