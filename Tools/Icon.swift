import AppKit

let dir = URL(fileURLWithPath: ".build/Folio.iconset")
try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
  for scale in [1, 2] {
    let n = size * scale
    let bmp = NSBitmapImageRep(
      bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8, samplesPerPixel: 4,
      hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bmp)
    let ctx = NSGraphicsContext.current!.cgContext
    ctx.scaleBy(x: CGFloat(n) / 1024, y: CGFloat(n) / 1024)
    func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> NSBezierPath
    { NSBezierPath(roundedRect: NSRect(x: x, y: y, width: w, height: h), xRadius: r, yRadius: r) }
    func shade(_ x: CGFloat, _ y: CGFloat, _ z: CGFloat) -> NSColor {
      NSColor(srgbRed: x, green: y, blue: z, alpha: 1)
    }
    let base = rect(100, 100, 824, 824, 187)
    NSGradient(starting: shade(0.04, 0.32, 0.43), ending: shade(0.15, 0.79, 0.73))!.draw(
      in: base, angle: 75)
    ctx.saveGState()
    ctx.translateBy(x: 510, y: 515)
    ctx.rotate(by: 0.16)
    ctx.setShadow(
      offset: .init(width: 0, height: -12), blur: 26,
      color: NSColor.black.withAlphaComponent(0.24).cgColor)
    shade(0.65, 0.94, 0.90).setFill()
    rect(-252, -273, 465, 558, 53).fill()
    ctx.rotate(by: -0.24)
    shade(1, 0.99, 0.96).setFill()
    rect(-201, -287, 465, 558, 53).fill()
    ctx.setShadow(offset: .zero, blur: 0, color: nil)
    let bookmark = NSBezierPath()
    bookmark.move(to: NSPoint(x: 90, y: 271))
    bookmark.line(to: .init(x: 90, y: 94))
    bookmark.line(to: .init(x: 143, y: 134))
    bookmark.line(to: .init(x: 196, y: 94))
    bookmark.line(to: .init(x: 196, y: 271))
    bookmark.close()
    shade(1, 0.61, 0.19).setFill()
    bookmark.fill()
    ("A" as NSString).draw(
      at: NSPoint(x: -125, y: -147),
      withAttributes: [
        .font: NSFont(name: "Georgia-Bold", size: 284)!, .foregroundColor: shade(0.04, 0.36, 0.41),
      ])
    shade(0.25, 0.67, 0.66).setFill()
    rect(-115, -195, 280, 24, 12).fill()
    ctx.restoreGState()
    try bmp.representation(using: .png, properties: [:])!.write(
      to: dir.appendingPathComponent("icon_\(size)x\(size)\(scale==1 ? "":"@2x").png"))
  }
}
