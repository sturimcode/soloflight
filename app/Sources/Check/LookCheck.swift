import AppKit
import Stage

/// Draws the orb in every mood and palette, large and at its real size, into one picture.
@MainActor func drawLook(_ path: String) {
    let moods: [(String, OrbMood)] = [
        ("Mic off", OrbMood(awake: 0)), ("Waiting", OrbMood(awake: 0.4)), ("Hears you", OrbMood(awake: 0.9, level: 0.3)),
        ("Louder", OrbMood(awake: 1, level: 0.9)), ("Pressing something", OrbMood(awake: 0.9, level: 0.1, work: 1, home: 0)),
    ]
    let cell = 340, small = 190, gap = 60, palettes = [Palette.ember, .meadow, .dusk]
    let width = cell * moods.count, block = cell + small, height = (block + gap) * palettes.count
    let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.setFillColor(CGColor(gray: 1, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    func write(_ text: String, _ x: Int, _ y: Int, _ size: CGFloat, _ color: NSColor, bold: Bool = false) {
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: size, weight: bold ? .semibold : .regular), .foregroundColor: color]).draw(at: NSPoint(x: x, y: y))
        NSGraphicsContext.restoreGraphicsState()
    }
    for (row, palette) in palettes.enumerated() {
        let top = height - (block + gap) * row
        write(palette.name, 24, top - 44, 24, .black, bold: true)
        context.setFillColor(CGColor(red: 0.945, green: 0.945, blue: 0.955, alpha: 1))
        context.fill(CGRect(x: 0, y: top - gap - cell, width: width, height: cell))
        context.setFillColor(CGColor(red: 0.09, green: 0.10, blue: 0.12, alpha: 1))
        context.fill(CGRect(x: 0, y: top - gap - block, width: width, height: small))
        for (column, mood) in moods.enumerated() {
            let time = 11.3 + Double(column) * 2.7
            if let image = OrbPictures.make(mood.1, time: time, palette: palette, side: cell, radius: 98) { context.draw(image, in: CGRect(x: column * cell, y: top - gap - cell + 12, width: cell, height: cell)) }
            write(mood.0, column * cell + 20, top - gap - cell + 12, 17, .darkGray)
            // 56 points on a Retina screen.
            if let image = OrbPictures.make(mood.1, time: time, palette: palette, side: small, radius: 56) { context.draw(image, in: CGRect(x: column * cell + (cell - small) / 2, y: top - gap - block, width: small, height: small)) }
        }
    }
    let bitmap = NSBitmapImageRep(cgImage: context.makeImage()!)
    try! bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}
