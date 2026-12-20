import AppKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

let size = 1024
let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)

func roundedRect(_ rect: CGRect, radius: CGFloat) -> CGPath {
    CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
}

func savePNG(_ context: CGContext, to url: URL) throws {
    guard let image = context.makeImage(),
          let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
        throw NSError(domain: "ISLANDCOREIcon", code: 1)
    }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else { throw NSError(domain: "ISLANDCOREIcon", code: 2) }
}

func makeIcon(_ variant: String) throws {
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8,
                              bytesPerRow: size * 4, space: colorSpace,
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
        throw NSError(domain: "ISLANDCOREIcon", code: 3)
    }
    let bounds = CGRect(x: 0, y: 0, width: size, height: size)
    let dark = variant == "dark"
    let tinted = variant == "tinted"
    let top = tinted ? CGColor(gray: 0.02, alpha: 1) : CGColor(red: dark ? 0.008 : 0.012, green: dark ? 0.012 : 0.025, blue: dark ? 0.045 : 0.11, alpha: 1)
    let bottom = tinted ? CGColor(gray: 0.12, alpha: 1) : CGColor(red: 0.025, green: 0.008, blue: 0.10, alpha: 1)
    let bg = CGGradient(colorsSpace: colorSpace, colors: [top, bottom] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(bg, start: CGPoint(x: 0, y: size), end: CGPoint(x: size, y: 0), options: [])
    
    if !tinted {
        // Broad, quiet arcs create depth without competing with the capsule.
        ctx.saveGState()
        ctx.setShadow(offset: .zero, blur: 42, color: CGColor(red: 0.08, green: 0.22, blue: 1, alpha: 0.48))
        let arc = CGMutablePath()
        arc.move(to: CGPoint(x: -110, y: 810))
        arc.addCurve(to: CGPoint(x: 700, y: 1120), control1: CGPoint(x: 20, y: 1110), control2: CGPoint(x: 420, y: 1100))
        ctx.addPath(arc)
        ctx.setStrokeColor(CGColor(red: 0.06, green: 0.24, blue: 1, alpha: 0.58))
        ctx.setLineWidth(105)
        ctx.strokePath()
        ctx.restoreGState()

        ctx.saveGState()
        ctx.setShadow(offset: .zero, blur: 48, color: CGColor(red: 0.48, green: 0.08, blue: 1, alpha: 0.48))
        let lower = CGMutablePath()
        lower.move(to: CGPoint(x: 420, y: -120))
        lower.addCurve(to: CGPoint(x: 1130, y: 220), control1: CGPoint(x: 620, y: 170), control2: CGPoint(x: 950, y: 260))
        ctx.addPath(lower)
        ctx.setStrokeColor(CGColor(red: 0.42, green: 0.08, blue: 1, alpha: 0.52))
        ctx.setLineWidth(115)
        ctx.strokePath()
        ctx.restoreGState()
    }

    let capsule = roundedRect(CGRect(x: 105, y: 360, width: 814, height: 304), radius: 152)
    ctx.saveGState()
    ctx.addPath(capsule)
    ctx.setShadow(offset: .zero, blur: tinted ? 16 : 34,
                  color: tinted ? CGColor(gray: 0.8, alpha: 0.25) : CGColor(red: 0.18, green: 0.20, blue: 1, alpha: 0.78))
    ctx.setFillColor(CGColor(red: 0.003, green: 0.004, blue: 0.012, alpha: 1))
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(capsule)
    ctx.setLineWidth(13)
    ctx.setStrokeColor(tinted ? CGColor(gray: 0.74, alpha: 1) : CGColor(red: 0.18, green: 0.48, blue: 1, alpha: 0.96))
    ctx.strokePath()
    ctx.addPath(capsule)
    ctx.setLineWidth(7)
    ctx.setStrokeColor(tinted ? CGColor(gray: 0.98, alpha: 0.9) : CGColor(red: 0.62, green: 0.20, blue: 1, alpha: 0.92))
    ctx.strokePath()
    ctx.restoreGState()

    // A restrained glass reflection along the upper inner edge.
    let shine = CGMutablePath()
    shine.move(to: CGPoint(x: 205, y: 598))
    shine.addCurve(to: CGPoint(x: 810, y: 608), control1: CGPoint(x: 360, y: 655), control2: CGPoint(x: 650, y: 650))
    ctx.saveGState()
    ctx.addPath(shine)
    ctx.setLineWidth(9)
    ctx.setLineCap(.round)
    ctx.setStrokeColor(tinted ? CGColor(gray: 1, alpha: 0.7) : CGColor(red: 0.56, green: 0.82, blue: 1, alpha: 0.72))
    ctx.setShadow(offset: .zero, blur: 15, color: tinted ? CGColor(gray: 1, alpha: 0.4) : CGColor(red: 0.10, green: 0.56, blue: 1, alpha: 0.9))
    ctx.strokePath()
    ctx.restoreGState()

    let name = variant == "normal" ? "AppIcon1024.png" : (variant == "dark" ? "AppIcon1024-dark.png" : "AppIcon1024-tinted.png")
    try savePNG(ctx, to: output.appendingPathComponent(name))
}

try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
try makeIcon("normal")
try makeIcon("dark")
try makeIcon("tinted")
