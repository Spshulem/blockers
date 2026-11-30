import AppKit

enum BlockerGlyph {
    static func outline(in rect: CGRect, flipped: Bool = false) -> CGPath {
        let lines = CGMutablePath()
        lines.move(to: CGPoint(x: 4, y: 170))
        lines.addLine(to: CGPoint(x: 116, y: 170))
        lines.addQuadCurve(to: CGPoint(x: 170, y: 116), control: CGPoint(x: 170, y: 170))
        lines.addLine(to: CGPoint(x: 170, y: 4))

        lines.move(to: CGPoint(x: -4, y: -170))
        lines.addLine(to: CGPoint(x: -116, y: -170))
        lines.addQuadCurve(to: CGPoint(x: -170, y: -116), control: CGPoint(x: -170, y: -170))
        lines.addLine(to: CGPoint(x: -170, y: -4))

        lines.move(to: CGPoint(x: -74, y: -74))
        lines.addLine(to: CGPoint(x: 74, y: 74))

        let scale = min(rect.width, rect.height) / 400
        var transform = CGAffineTransform(a: scale, b: 0, c: 0, d: flipped ? -scale : scale,
                                          tx: rect.midX, ty: rect.midY)
        let silhouette = lines.copy(strokingWithWidth: 60, lineCap: .round, lineJoin: .round, miterLimit: 0)
        return silhouette.copy(using: &transform) ?? silhouette
    }

    static func menuImage() -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.setFillColor(NSColor.black.cgColor)
            context.addPath(outline(in: rect.insetBy(dx: 1.3, dy: 1.3)))
            context.fillPath()
            return true
        }
        image.isTemplate = true
        return image
    }
}
