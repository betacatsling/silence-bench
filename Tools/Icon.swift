import AppKit

let source = URL(fileURLWithPath: "Resources/AppIcon.png")
guard let artwork = NSBitmapImageRep(data: try Data(contentsOf: source))?.cgImage else {
  fatalError("Cannot decode \(source.path)")
}

let dir = URL(fileURLWithPath: ".build/Folio.iconset")
try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
// Keep the book spine centered and the long tip clear of the top-right corner.
let imageRect = tile.insetBy(dx: 24, dy: 24).offsetBy(dx: 0, dy: -40)

for size in [16, 32, 128, 256, 512] {
  for scale in [1, 2] {
    let n = size * scale
    let ctx = CGContext(
      data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: 0,
      space: CGColorSpace(name: CGColorSpace.sRGB)!,
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.scaleBy(x: CGFloat(n) / 1024, y: CGFloat(n) / 1024)
    ctx.addPath(CGPath(roundedRect: tile, cornerWidth: 187, cornerHeight: 187, transform: nil))
    ctx.clip()
    ctx.setFillColor(CGColor(gray: 0, alpha: 1))
    ctx.fill(tile)
    ctx.interpolationQuality = .high
    ctx.draw(artwork, in: imageRect)

    let bmp = NSBitmapImageRep(cgImage: ctx.makeImage()!)
    let name = "icon_\(size)x\(size)\(scale == 1 ? "" : "@2x").png"
    try bmp.representation(using: .png, properties: [:])!.write(to: dir.appendingPathComponent(name))
  }
}
