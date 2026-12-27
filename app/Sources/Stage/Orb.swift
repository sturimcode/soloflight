import CoreGraphics
import Foundation
import Metal
import simd

/// Colors for the orb. Change the look here.
public struct Palette: Sendable {
    public var name: String
    var light, warm, rich, deep, gray: SIMD4<Float>

    private static func color(_ hex: UInt32) -> SIMD4<Float> {
        [Float(hex >> 16 & 255) / 255, Float(hex >> 8 & 255) / 255, Float(hex & 255) / 255, 1]
    }

    init(_ name: String, light: UInt32, warm: UInt32, rich: UInt32, deep: UInt32, gray: UInt32) {
        self.name = name
        (self.light, self.warm, self.rich, self.deep, self.gray) = (Self.color(light), Self.color(warm), Self.color(rich), Self.color(deep), Self.color(gray))
    }

    public static let ember = Palette("Ember", light: 0xFFD9A0, warm: 0xFF8A4C, rich: 0xFF4F5E, deep: 0xC02A86, gray: 0xBDB6BE)
    public static let meadow = Palette("Meadow", light: 0xEEFFB0, warm: 0x7BE37A, rich: 0x1DB58A, deep: 0x0B6FA8, gray: 0xB4BDBB)
    public static let dusk = Palette("Dusk", light: 0xFFC9E3, warm: 0xE07BE8, rich: 0x7A5CFF, deep: 0x2A7BFF, gray: 0xB8B7C2)
}

/// What the orb is doing, as numbers that can move smoothly from one to the next.
public struct OrbMood: Sendable, Equatable {
    /// 0 has no color, 0.4 waits, 1 hears someone.
    public var awake: Float
    public var level: Float
    public var work: Float
    /// 1 while the drop is inside.
    public var home: Float
    public var drop: SIMD2<Float>

    public init(awake: Float, level: Float = 0, work: Float = 0, home: Float = 1, drop: SIMD2<Float> = .zero) {
        (self.awake, self.level, self.work, self.home, self.drop) = (awake, level, work, home, drop)
    }
}

/// Draws the orb into a texture, for the screen or for a picture.
final class OrbRenderer: @unchecked Sendable {
    private struct Values {
        var size, drop: SIMD2<Float>
        var radius, time, turn, level, awake, home: Float
        var light, warm, rich, deep, gray: SIMD4<Float>
    }

    let device: MTLDevice
    private let queue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState
    static let format = MTLPixelFormat.bgra8Unorm

    static let shared: OrbRenderer? = OrbRenderer()

    private init?() {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { return nil }
        do {
            let library = try device.makeLibrary(source: OrbShader.source, options: nil)
            let settings = MTLRenderPipelineDescriptor()
            settings.vertexFunction = library.makeFunction(name: "orbCorner")
            settings.fragmentFunction = library.makeFunction(name: "orbColor")
            settings.colorAttachments[0].pixelFormat = Self.format
            pipeline = try device.makeRenderPipelineState(descriptor: settings)
        } catch {
            print("The orb can't be drawn: \(error)")
            return nil
        }
        (self.device, self.queue) = (device, queue)
    }

    /// `radius` is in pixels. The texture leaves room around the orb for its light.
    @discardableResult
    func draw(_ mood: OrbMood, time: Double, turn: Double? = nil, palette: Palette, radius: Float, into texture: MTLTexture, then show: MTLDrawable? = nil) -> MTLCommandBuffer? {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
        pass.colorAttachments[0].storeAction = .store
        guard let buffer = queue.makeCommandBuffer(), let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return nil }
        var values = Values(size: [Float(texture.width), Float(texture.height)], drop: mood.drop, radius: radius, time: Float(time.truncatingRemainder(dividingBy: 3600)),
                            turn: Float((turn ?? time * 0.42).truncatingRemainder(dividingBy: 200 * .pi)), level: mood.level, awake: mood.awake, home: mood.home,
                            light: palette.light, warm: palette.warm, rich: palette.rich, deep: palette.deep, gray: palette.gray)
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentBytes(&values, length: MemoryLayout<Values>.stride, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        if let show { buffer.present(show) }
        buffer.commit()
        return buffer
    }

    /// A picture of the orb with a clear background.
    func picture(_ mood: OrbMood, time: Double, palette: Palette, side: Int, radius: Float) -> CGImage? {
        let shape = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: Self.format, width: side, height: side, mipmapped: false)
        shape.usage = [.renderTarget, .shaderRead]
        guard let texture = device.makeTexture(descriptor: shape), let buffer = draw(mood, time: time, palette: palette, radius: radius, into: texture) else { return nil }
        buffer.waitUntilCompleted()
        var bytes = [UInt8](repeating: 0, count: side * side * 4)
        texture.getBytes(&bytes, bytesPerRow: side * 4, from: MTLRegionMake2D(0, 0, side, side), mipmapLevel: 0)
        let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        guard let data = CGDataProvider(data: Data(bytes) as CFData), let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        return CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: side * 4, space: space, bitmapInfo: info, provider: data, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}

/// Pictures of the orb, for the icon and for checking the look.
public enum OrbPictures {
    public static func make(_ mood: OrbMood, time: Double, palette: Palette, side: Int, radius: Float) -> CGImage? {
        OrbRenderer.shared?.picture(mood, time: time, palette: palette, side: side, radius: radius)
    }

    /// The drop by itself, the way it looks when it is out.
    @MainActor public static let drop = Pointer.drawDrop(Look.palette)
}
