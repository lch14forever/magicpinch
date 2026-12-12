import AppKit

/// Both icons are drawn in code: a Magic Mouse seen from above with a
/// magnifier over its lower-right corner.
enum Icons {

    // MARK: Menu bar (18pt template image)

    static func menuBar() -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            drawMenuGlyph(ctx)
            return true
        }
        image.isTemplate = true
        return image
    }

    /// Draws in an 18x18 space, y up, in black; alpha is all that matters.
    static func drawMenuGlyph(_ ctx: CGContext) {
        ctx.setStrokeColor(.black)
        ctx.setFillColor(.black)
        ctx.setLineCap(.round)

        // Mouse body.
        let body = CGRect(x: 2.4, y: 1.6, width: 9.2, height: 15)
        ctx.addPath(CGPath(roundedRect: body, cornerWidth: 4.6, cornerHeight: 4.6, transform: nil))
        ctx.setLineWidth(1.3)
        ctx.strokePath()

        // Short centre line: reads as "mouse" at menu-bar size. (Two fingertip
        // dots here made the glyph look like a ghost's face.)
        ctx.setLineWidth(1.2)
        ctx.move(to: CGPoint(x: 7, y: 13.9))
        ctx.addLine(to: CGPoint(x: 7, y: 10.9))
        ctx.strokePath()

        // Punch a gap so the lens reads clearly where it crosses the body.
        let lens = CGPoint(x: 11.6, y: 6.6)
        ctx.setBlendMode(.clear)
        ctx.fillEllipse(in: CGRect(x: lens.x - 4.7, y: lens.y - 4.7, width: 9.4, height: 9.4))
        ctx.setBlendMode(.normal)

        // Magnifier.
        ctx.setLineWidth(1.4)
        ctx.strokeEllipse(in: CGRect(x: lens.x - 3.2, y: lens.y - 3.2, width: 6.4, height: 6.4))
        ctx.setLineWidth(1.9)
        ctx.move(to: CGPoint(x: lens.x + 2.6, y: lens.y - 2.6))
        ctx.addLine(to: CGPoint(x: lens.x + 5.0, y: lens.y - 5.0))
        ctx.strokePath()
    }

    // MARK: App icon (1024x1024 canvas, y up)

    static func drawAppIcon(_ ctx: CGContext) {
        let space = CGColorSpaceCreateDeviceRGB()
        func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
            CGColor(colorSpace: space, components: [r, g, b, a])!
        }
        func gradient(_ top: CGColor, _ bottom: CGColor, from y1: CGFloat, to y0: CGFloat) {
            let g = CGGradient(colorsSpace: space, colors: [top, bottom] as CFArray, locations: [0, 1])!
            ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: y1), end: CGPoint(x: 0, y: y0), options: [])
        }
        let navy = rgb(0.09, 0.13, 0.30)

        // Background tile.
        let tile = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824),
                          cornerWidth: 185, cornerHeight: 185, transform: nil)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: rgb(0, 0, 0, 0.35))
        ctx.addPath(tile)
        ctx.setFillColor(rgb(0.2, 0.4, 0.9))
        ctx.fillPath()
        ctx.restoreGState()
        ctx.saveGState()
        ctx.addPath(tile)
        ctx.clip()
        gradient(rgb(0.36, 0.76, 1.0), rgb(0.19, 0.30, 0.88), from: 924, to: 100)
        ctx.restoreGState()

        // Magic Mouse, tilted slightly.
        ctx.saveGState()
        ctx.translateBy(x: 425, y: 580)
        ctx.rotate(by: 12 * .pi / 180)
        let bodyRect = CGRect(x: -150, y: -255, width: 300, height: 510)
        let body = CGPath(roundedRect: bodyRect, cornerWidth: 150, cornerHeight: 150, transform: nil)

        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -16), blur: 36, color: rgb(0, 0, 0, 0.40))
        ctx.addPath(body)
        ctx.setFillColor(rgb(1, 1, 1))
        ctx.fillPath()
        ctx.restoreGState()

        ctx.saveGState()
        ctx.addPath(body)
        ctx.clip()
        gradient(rgb(1, 1, 1), rgb(0.84, 0.87, 0.93), from: 255, to: -255)
        ctx.restoreGState()

        // Two fingertips spreading apart.
        let touch = rgb(0.20, 0.45, 0.95)
        ctx.setFillColor(touch)
        ctx.setStrokeColor(touch)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.setLineWidth(16)
        for side: CGFloat in [-1, 1] {
            ctx.fillEllipse(in: CGRect(x: side * 34 - 24, y: 106, width: 48, height: 48))
            let tip = side * 112
            ctx.move(to: CGPoint(x: side * 34, y: 130))
            ctx.addLine(to: CGPoint(x: tip, y: 130))
            ctx.move(to: CGPoint(x: tip - side * 24, y: 154))
            ctx.addLine(to: CGPoint(x: tip, y: 130))
            ctx.addLine(to: CGPoint(x: tip - side * 24, y: 106))
            ctx.strokePath()
        }
        ctx.restoreGState()

        // Magnifier.
        let c = CGPoint(x: 615, y: 425)
        let r: CGFloat = 150
        let d: CGFloat = 0.7071
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: rgb(0, 0, 0, 0.40))
        ctx.beginTransparencyLayer(auxiliaryInfo: nil)

        ctx.setStrokeColor(navy)
        ctx.setLineCap(.round)
        ctx.setLineWidth(62)
        ctx.move(to: CGPoint(x: c.x + (r + 30) * d, y: c.y - (r + 30) * d))
        ctx.addLine(to: CGPoint(x: c.x + (r + 165) * d, y: c.y - (r + 165) * d))
        ctx.strokePath()

        let glass = CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)
        ctx.saveGState()
        ctx.addEllipse(in: glass)
        ctx.clip()
        gradient(rgb(0.93, 0.98, 1.0, 0.92), rgb(0.70, 0.88, 1.0, 0.92), from: c.y + r, to: c.y - r)
        ctx.restoreGState()

        ctx.setLineWidth(44)
        ctx.strokeEllipse(in: glass)

        ctx.setLineWidth(34)
        ctx.move(to: CGPoint(x: c.x - 68, y: c.y)); ctx.addLine(to: CGPoint(x: c.x + 68, y: c.y))
        ctx.move(to: CGPoint(x: c.x, y: c.y - 68)); ctx.addLine(to: CGPoint(x: c.x, y: c.y + 68))
        ctx.strokePath()

        ctx.endTransparencyLayer()
        ctx.restoreGState()
    }

    // MARK: Rendering to files (used by build.sh)

    private static func png(pixels: Int, draw: (CGContext) -> Void) -> Data? {
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let gc = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        draw(gc.cgContext)
        gc.flushGraphics()
        return rep.representation(using: .png, properties: [:])
    }

    /// Writes AppIcon-1024.png and an enlarged MenuIcon-preview.png.
    static func render(to directory: String) -> Bool {
        let dir = URL(fileURLWithPath: directory)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        guard let appIcon = png(pixels: 1024, draw: drawAppIcon),
              let menu = png(pixels: 360, draw: { ctx in
                  ctx.setFillColor(.white)
                  ctx.fill(CGRect(x: 0, y: 0, width: 360, height: 360))
                  ctx.scaleBy(x: 20, y: 20)
                  ctx.beginTransparencyLayer(auxiliaryInfo: nil)
                  drawMenuGlyph(ctx)
                  ctx.endTransparencyLayer()
              }) else { return false }
        do {
            try appIcon.write(to: dir.appendingPathComponent("AppIcon-1024.png"))
            try menu.write(to: dir.appendingPathComponent("MenuIcon-preview.png"))
            return true
        } catch {
            return false
        }
    }
}
