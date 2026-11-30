import AppKit
import CoreGraphics
import Foundation

func color(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
}

func render(_ pixels: Int) -> Data {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8,
                        bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let scale = CGFloat(pixels) / 1024
    ctx.scaleBy(x: scale, y: scale)

    let tile = CGPath(roundedRect: CGRect(x: 102, y: 102, width: 820, height: 820),
                      cornerWidth: 185, cornerHeight: 185, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -15), blur: 36, color: color(0.09, 0.09, 0.29, 0.36))
    ctx.setFillColor(color(0.16, 0.16, 0.45))
    ctx.addPath(tile)
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(tile)
    ctx.clip()
    let tileGradient = CGGradient(colorsSpace: space, colors: [
        color(0.38, 0.46, 0.94), color(0.25, 0.24, 0.70), color(0.115, 0.105, 0.34)
    ] as CFArray, locations: [0, 0.48, 1])!
    ctx.drawLinearGradient(tileGradient, start: CGPoint(x: 247, y: 922), end: CGPoint(x: 782, y: 102),
                           options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    let light = CGGradient(colorsSpace: space, colors: [
        color(0.69, 0.83, 1.0, 0.34), color(0.58, 0.70, 1, 0)
    ] as CFArray, locations: [0, 1])!
    let lightCenter = CGPoint(x: 323, y: 832)
    ctx.drawRadialGradient(light, startCenter: lightCenter, startRadius: 30,
                           endCenter: lightCenter, endRadius: 530, options: [.drawsBeforeStartLocation])
    ctx.addPath(tile)
    ctx.setStrokeColor(color(0.81, 0.87, 1, 0.40))
    ctx.setLineWidth(11)
    ctx.strokePath()
    ctx.restoreGState()

    let mark = BlockerGlyph.outline(in: CGRect(x: 262, y: 262, width: 500, height: 500))
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 24, color: color(0.08, 0.11, 0.38, 0.54))
    ctx.setFillColor(color(0.87, 0.92, 1))
    ctx.addPath(mark)
    ctx.fillPath()
    ctx.restoreGState()

    ctx.addPath(mark)
    ctx.clip()
    let markGradient = CGGradient(colorsSpace: space, colors: [
        color(0.99, 1, 1), color(0.83, 0.91, 1), color(0.52, 0.66, 1)
    ] as CFArray, locations: [0, 0.58, 1])!
    ctx.drawLinearGradient(markGradient, start: CGPoint(x: 470, y: 762), end: CGPoint(x: 560, y: 260),
                           options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    return NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!
}

@main
enum RenderIcon {
    static func main() throws {
        let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        var images: [Int: Data] = [:]
        for size in [16, 32, 128, 256, 512] {
            for density in [1, 2] {
                let pixels = size * density
                let image = images[pixels] ?? render(pixels)
                images[pixels] = image
                let suffix = density == 2 ? "@2x" : ""
                try image.write(to: output.appendingPathComponent("icon_\(size)x\(size)\(suffix).png"))
            }
        }
    }
}
