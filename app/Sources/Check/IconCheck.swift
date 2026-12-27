import AppKit
import Stage
import SwiftUI

/// Draws the app's icon: the orb on a pale plate, in all the sizes macOS wants. `iconutil` turns the folder into an icon file.
@MainActor func drawIcon(_ folder: String) {
    try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
    for size in [16, 32, 128, 256, 512] {
        for scale in [1, 2] {
            let side = size * scale, unit = CGFloat(side) / 1024
            let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            let plate = CGRect(x: 100, y: 100, width: 824, height: 824).applying(CGAffineTransform(scaleX: unit, y: unit))
            let shape = RoundedRectangle(cornerRadius: 186 * unit, style: .continuous).path(in: plate).cgPath
            context.setShadow(offset: CGSize(width: 0, height: -10 * unit), blur: 24 * unit, color: CGColor(gray: 0, alpha: 0.28))
            context.addPath(shape)
            context.setFillColor(CGColor(gray: 1, alpha: 1))
            context.fillPath()
            context.setShadow(offset: .zero, blur: 0, color: nil)
            context.addPath(shape)
            context.clip()
            let colors = [CGColor(srgbRed: 0.99, green: 1, blue: 0.99, alpha: 1), CGColor(srgbRed: 0.84, green: 0.93, blue: 0.89, alpha: 1)]
            context.drawLinearGradient(CGGradient(colorsSpace: nil, colors: colors as CFArray, locations: [0, 1])!, start: CGPoint(x: 0, y: plate.maxY), end: CGPoint(x: 0, y: plate.minY), options: [])
            // Small icons get a larger orb, or there would be nothing left of it.
            let radius = (size <= 32 ? 330 : 270) * unit, room = Int((radius * 3.5).rounded())
            if let orb = OrbPictures.make(OrbMood(awake: 0.95, level: 0.25), time: 16.7, palette: .meadow, side: room, radius: Float(radius)) {
                context.interpolationQuality = .high
                context.draw(orb, in: CGRect(x: (CGFloat(side) - CGFloat(room)) / 2, y: (CGFloat(side) - CGFloat(room)) / 2, width: CGFloat(room), height: CGFloat(room)))
            }
            let name = "icon_\(size)x\(size)\(scale == 2 ? "@2x" : "").png"
            try! NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(filePath: folder).appending(path: name))
        }
    }
}
