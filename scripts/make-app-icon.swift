// Generates the Hearts app icon (1024x1024, no alpha) with CoreGraphics.
// Usage: swift scripts/make-app-icon.swift <concept> <variant> <out.png>
//   concept: fan (shipped) | card | heart
//   variant: light | dark | tinted
// Regenerate shipped icons: scripts/make-app-icon.sh
import AppKit
import CoreGraphics

let args = CommandLine.arguments
let concept = args.count > 1 ? args[1] : "fan"
let variant = args.count > 2 ? args[2] : "light"
let outPath = args.count > 3 ? args[3] : "AppIcon.png"

let S: CGFloat = 1024
let space = CGColorSpace(name: CGColorSpace.sRGB)!
// noneSkipLast => no alpha channel in the output PNG.
let ctx = CGContext(data: nil, width: Int(S), height: Int(S), bitsPerComponent: 8, bytesPerRow: 0,
                    space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!

func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: space, components: [r, g, b, a])!
}
func gray(_ w: CGFloat, _ a: CGFloat = 1) -> CGColor { rgb(w, w, w, a) }

// Theme colors (HeartsApp/Design/Theme.swift)
let red = rgb(1.0, 0.23, 0.36)
let berry = rgb(0.75, 0.15, 0.45)
let ink = rgb(0.11, 0.12, 0.23)
let gold = rgb(1.0, 0.78, 0.25)
let tableTop = rgb(0.13, 0.55, 0.45)
let tableBottom = rgb(0.05, 0.30, 0.33)

let dark = variant == "dark"
let tinted = variant == "tinted"

// Coordinates: y-down for convenience.
ctx.translateBy(x: 0, y: S)
ctx.scaleBy(x: 1, y: -1)

func linear(_ colors: [CGColor], from: CGPoint, to: CGPoint) {
    let g = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: nil)!
    ctx.drawLinearGradient(g, start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
}
func radial(_ colors: [CGColor], center: CGPoint, radius: CGFloat) {
    let g = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: nil)!
    ctx.drawRadialGradient(g, startCenter: center, startRadius: 0, endCenter: center, endRadius: radius, options: [])
}

/// Heart centered at c, width w (height ~0.9w), pointing down; soft curved sides.
func heartPath(center c: CGPoint, width w: CGFloat) -> CGPath {
    let p = CGMutablePath()
    let h = w * 0.9
    let top = c.y - h * 0.5
    let bottom = c.y + h * 0.5
    let notch = top + h * 0.22
    p.move(to: CGPoint(x: c.x, y: bottom))
    p.addCurve(to: CGPoint(x: c.x - w * 0.5, y: top + h * 0.30),
               control1: CGPoint(x: c.x - w * 0.16, y: bottom - h * 0.20),
               control2: CGPoint(x: c.x - w * 0.5, y: top + h * 0.58))
    p.addCurve(to: CGPoint(x: c.x, y: notch),
               control1: CGPoint(x: c.x - w * 0.5, y: top - h * 0.08),
               control2: CGPoint(x: c.x - w * 0.04, y: top - h * 0.10))
    p.addCurve(to: CGPoint(x: c.x + w * 0.5, y: top + h * 0.30),
               control1: CGPoint(x: c.x + w * 0.04, y: top - h * 0.10),
               control2: CGPoint(x: c.x + w * 0.5, y: top - h * 0.08))
    p.addCurve(to: CGPoint(x: c.x, y: bottom),
               control1: CGPoint(x: c.x + w * 0.5, y: top + h * 0.58),
               control2: CGPoint(x: c.x + w * 0.16, y: bottom - h * 0.20))
    p.closeSubpath()
    return p
}

func fillHeart(center: CGPoint, width: CGFloat, top: CGColor, bottom: CGColor, shine: Bool = true) {
    let path = heartPath(center: center, width: width)
    ctx.saveGState()
    ctx.addPath(path); ctx.clip()
    linear([top, bottom], from: CGPoint(x: center.x, y: center.y - width * 0.45),
           to: CGPoint(x: center.x, y: center.y + width * 0.45))
    if shine && !tinted {
        // soft highlight on upper-left lobe
        radial([gray(1, 0.35), gray(1, 0)], center: CGPoint(x: center.x - width * 0.24, y: center.y - width * 0.2),
               radius: width * 0.28)
    }
    ctx.restoreGState()
}

func background() {
    if tinted {
        // Tinted icons: grayscale artwork, iOS applies the tint. Dark background, light foreground.
        linear([gray(0.16), gray(0.04)], from: .zero, to: CGPoint(x: 0, y: S))
    } else if dark {
        linear([rgb(0.05, 0.20, 0.19), rgb(0.02, 0.09, 0.11)], from: .zero, to: CGPoint(x: 0, y: S))
        radial([gray(1, 0.06), gray(1, 0)], center: CGPoint(x: S / 2, y: S * 0.45), radius: S * 0.6)
    } else {
        linear([tableTop, tableBottom], from: .zero, to: CGPoint(x: 0, y: S))
        radial([gray(1, 0.18), gray(1, 0)], center: CGPoint(x: S / 2, y: S * 0.45), radius: S * 0.62)
    }
}

/// Rounded card with center at c, rotated by deg.
func card(center c: CGPoint, size: CGSize, deg: CGFloat, draw: (CGRect) -> Void) {
    ctx.saveGState()
    ctx.translateBy(x: c.x, y: c.y)
    ctx.rotate(by: deg * .pi / 180)
    let r = CGRect(x: -size.width / 2, y: -size.height / 2, width: size.width, height: size.height)
    draw(r)
    ctx.restoreGState()
}

func roundedPath(_ r: CGRect, _ radius: CGFloat) -> CGPath {
    CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil)
}

func shadowed(_ blur: CGFloat, _ dy: CGFloat, _ alpha: CGFloat, _ body: () -> Void) {
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -dy), blur: blur, color: gray(0, alpha))
    body()
    ctx.restoreGState()
}

func faceCard(_ r: CGRect, heartScale: CGFloat = 0.62) {
    let radius = r.width * 0.16
    let face: CGColor = tinted ? gray(0.92) : (dark ? rgb(0.93, 0.93, 0.96) : gray(1))
    shadowed(40, 18, dark || tinted ? 0.55 : 0.30) {
        ctx.addPath(roundedPath(r, radius)); ctx.setFillColor(face); ctx.fillPath()
    }
    // subtle inner edge
    ctx.addPath(roundedPath(r.insetBy(dx: 3, dy: 3), radius - 3))
    ctx.setStrokeColor(gray(0, 0.06)); ctx.setLineWidth(6); ctx.strokePath()
    let hc = CGPoint(x: r.midX, y: r.midY + r.height * 0.03)
    if tinted {
        fillHeart(center: hc, width: r.width * heartScale, top: gray(0.30), bottom: gray(0.10), shine: false)
    } else {
        fillHeart(center: hc, width: r.width * heartScale, top: red, bottom: rgb(0.86, 0.12, 0.33))
    }
}

func backCard(_ r: CGRect) {
    let radius = r.width * 0.16
    shadowed(36, 14, 0.28) {
        ctx.addPath(roundedPath(r, radius)); ctx.setFillColor(tinted ? gray(0.55) : red); ctx.fillPath()
    }
    ctx.saveGState()
    ctx.addPath(roundedPath(r, radius)); ctx.clip()
    if tinted {
        linear([gray(0.62), gray(0.42)], from: CGPoint(x: r.minX, y: r.minY), to: CGPoint(x: r.maxX, y: r.maxY))
    } else {
        linear([red, berry], from: CGPoint(x: r.minX, y: r.minY), to: CGPoint(x: r.maxX, y: r.maxY))
    }
    ctx.restoreGState()
    let inner = r.insetBy(dx: r.width * 0.09, dy: r.width * 0.09)
    ctx.addPath(roundedPath(inner, r.width * 0.11))
    ctx.setStrokeColor(gray(1, 0.45)); ctx.setLineWidth(r.width * 0.035); ctx.strokePath()
}

background()

switch concept {
case "card":
    // One big tilted card with a heart.
    let size = CGSize(width: 520, height: 700)
    card(center: CGPoint(x: 512, y: 528), size: size, deg: -8) { faceCard($0, heartScale: 0.66) }

case "heart":
    // A big glossy heart with a white rim, like a game token.
    let c = CGPoint(x: 512, y: 540)
    shadowed(50, 24, 0.35) {
        ctx.addPath(heartPath(center: c, width: 760)); ctx.setFillColor(tinted ? gray(0.95) : gray(1)); ctx.fillPath()
    }
    if tinted {
        fillHeart(center: c, width: 640, top: gray(0.35), bottom: gray(0.15), shine: false)
    } else {
        fillHeart(center: c, width: 640, top: red, bottom: berry)
    }
    // gold sparkle
    if !tinted {
        let sp = CGMutablePath()
        let sc = CGPoint(x: 772, y: 262), a: CGFloat = 70, b: CGFloat = 16
        sp.move(to: CGPoint(x: sc.x, y: sc.y - a))
        sp.addQuadCurve(to: CGPoint(x: sc.x + a, y: sc.y), control: CGPoint(x: sc.x + b, y: sc.y - b))
        sp.addQuadCurve(to: CGPoint(x: sc.x, y: sc.y + a), control: CGPoint(x: sc.x + b, y: sc.y + b))
        sp.addQuadCurve(to: CGPoint(x: sc.x - a, y: sc.y), control: CGPoint(x: sc.x - b, y: sc.y + b))
        sp.addQuadCurve(to: CGPoint(x: sc.x, y: sc.y - a), control: CGPoint(x: sc.x - b, y: sc.y - b))
        ctx.addPath(sp); ctx.setFillColor(gold); ctx.fillPath()
    }

default: // "fan"
    // A card back peeking behind a white heart card, fanned like a hand.
    let size = CGSize(width: 470, height: 640)
    card(center: CGPoint(x: 432, y: 530), size: size, deg: -14) { backCard($0) }
    card(center: CGPoint(x: 584, y: 516), size: size, deg: 9) { faceCard($0, heartScale: 0.64) }
}

let image = ctx.makeImage()!
let rep = NSBitmapImageRep(cgImage: image)
let data = rep.representation(using: .png, properties: [:])!
try! data.write(to: URL(fileURLWithPath: outPath))
print("wrote \(outPath)")
