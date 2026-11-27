import AppKit
import CoreGraphics
import Foundation

let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

func color(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
}

func render(_ pixels: Int) -> Data {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8,
                        bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let scale = CGFloat(pixels) / 1024
    ctx.scaleBy(x: scale, y: scale)

    let tile = CGPath(roundedRect: CGRect(x: 106, y: 106, width: 812, height: 812),
                      cornerWidth: 194, cornerHeight: 194, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -17), blur: 37, color: color(0.12, 0.10, 0.32, 0.38))
    ctx.setFillColor(color(0.29, 0.26, 0.66))
    ctx.addPath(tile)
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(tile)
    ctx.clip()
    let gradient = CGGradient(colorsSpace: space, colors: [
        color(0.43, 0.40, 0.87), color(0.32, 0.29, 0.75), color(0.19, 0.17, 0.48)
    ] as CFArray, locations: [0, 0.55, 1])!
    ctx.drawLinearGradient(gradient, start: CGPoint(x: 270, y: 918), end: CGPoint(x: 755, y: 106),
                           options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    ctx.addPath(tile)
    ctx.setStrokeColor(color(0.86, 0.87, 1, 0.32))
    ctx.setLineWidth(12)
    ctx.strokePath()
    ctx.restoreGState()

    ctx.translateBy(x: 512, y: 512)
    ctx.rotate(by: .pi / 4)
    ctx.setStrokeColor(color(0.96, 0.96, 1))
    ctx.setLineWidth(51)
    ctx.setLineCap(.round)
    for side: CGFloat in [-1, 1] {
        ctx.move(to: CGPoint(x: side * 70, y: 92))
        ctx.addLine(to: CGPoint(x: side * 156, y: 92))
        ctx.addCurve(to: CGPoint(x: side * 156, y: -92),
                     control1: CGPoint(x: side * 279, y: 92), control2: CGPoint(x: side * 279, y: -92))
        ctx.addLine(to: CGPoint(x: side * 70, y: -92))
    }
    ctx.move(to: CGPoint(x: -130, y: 0))
    ctx.addLine(to: CGPoint(x: 130, y: 0))
    ctx.strokePath()

    return NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!
}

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
