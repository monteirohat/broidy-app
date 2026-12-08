// Draws the app icon: a needle with a length of thread through its eye,
// the thread sewn in satin (as the editor's Stitches button has it, drawn
// in lines).
//
//   swift scripts/make-icon.swift [folder]
//
// Writes the light and the dark icon into the asset catalog, or into
// `folder` to look at first.

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let side: CGFloat = 1024

func color(_ hex: UInt32) -> CGColor {
    CGColor(
        srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
        green: CGFloat((hex >> 8) & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255,
        alpha: 1
    )
}

/// The needle, from its point (bottom left) to its head (top right), and
/// how thick it is; its eye, a slot a little below its head.
let point = CGPoint(x: 206, y: 754)
let head = CGPoint(x: 704, y: 256)
let needleWidth: CGFloat = 76
let (eyeLength, eyeWidth, eyeFromHead): (CGFloat, CGFloat, CGFloat) = (150, 34, 112)
let length = hypot(head.x - point.x, head.y - point.y)
/// Along the needle, toward its head; and square to it, down to the right.
let along = CGPoint(x: (head.x - point.x) / length, y: (head.y - point.y) / length)
let aside = CGPoint(x: -along.y, y: along.x)
func onNeedle(_ distance: CGFloat, _ off: CGFloat) -> CGPoint {
    CGPoint(x: point.x + along.x * distance + aside.x * off, y: point.y + along.y * distance + aside.y * off)
}

/// The thread: from behind the needle, through its eye, and away in a
/// curl (as on the Stitches button). How thick it is, how far apart its
/// stitches lie along it, and how thick each is drawn.
let threadWidth: CGFloat = 40
let (spacing, stitch): (CGFloat, CGFloat) = (14, 4.5)
let (tail, out) = (onNeedle(length - eyeFromHead, -86), onNeedle(length - eyeFromHead, 70))
let curves: [[CGPoint]] = [
    [tail, onNeedle(length - eyeFromHead, -30), onNeedle(length - eyeFromHead, 30), out],
    [out, CGPoint(x: out.x + aside.x * 70, y: out.y + aside.y * 70), CGPoint(x: 820, y: 460), CGPoint(x: 780, y: 545)],
    [CGPoint(x: 780, y: 545), CGPoint(x: 750, y: 612), CGPoint(x: 640, y: 622), CGPoint(x: 570, y: 672)],
    [CGPoint(x: 570, y: 672), CGPoint(x: 510, y: 714), CGPoint(x: 480, y: 752), CGPoint(x: 480, y: 794)],
]

func bezier(_ c: [CGPoint], _ t: CGFloat) -> CGPoint {
    let u = 1 - t
    let (a, b, d, e) = (u * u * u, 3 * u * u * t, 3 * u * t * t, t * t * t)
    return CGPoint(
        x: a * c[0].x + b * c[1].x + d * c[2].x + e * c[3].x,
        y: a * c[0].y + b * c[1].y + d * c[2].y + e * c[3].y
    )
}

/// The thread as close-set points along it.
let threadPoints: [CGPoint] = curves.flatMap { c in (0..<400).map { bezier(c, CGFloat($0) / 400) } } + [curves.last![3]]

func icon(cloth: CGColor, needle: CGColor, thread: CGColor, shine: CGColor, to file: String) {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let context = CGContext(
        data: nil, width: Int(side), height: Int(side), bitsPerComponent: 8, bytesPerRow: 0,
        space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
    )!
    // The top left is the origin, as on screen.
    context.translateBy(x: 0, y: side)
    context.scaleBy(x: 1, y: -1)

    context.setFillColor(cloth)
    context.fill(CGRect(x: 0, y: 0, width: side, height: side))

    /// The thread on one side of the needle: behind it, or in front.
    func sew(behind: Bool) {
        context.saveGState()
        let half = CGMutablePath()
        let far = side * 2
        let away: CGFloat = behind ? -far : far
        half.addLines(between: [onNeedle(-far, 0), onNeedle(far, 0), onNeedle(far, away), onNeedle(-far, away)])
        half.closeSubpath()
        context.addPath(half)
        context.clip()

        let line = CGMutablePath()
        line.addLines(between: threadPoints)
        let strand = line.copy(strokingWithWidth: threadWidth, lineCap: .round, lineJoin: .round, miterLimit: 10)
        context.addPath(strand)
        context.setFillColor(thread)
        context.fillPath()

        // Its stitches across it, leaning a little, as a satin's.
        context.addPath(strand)
        context.clip()
        context.setStrokeColor(shine)
        context.setLineWidth(stitch)
        context.setLineCap(.butt)
        var gone: CGFloat = spacing / 2
        for (from, to) in zip(threadPoints, threadPoints.dropFirst()) {
            let step = hypot(to.x - from.x, to.y - from.y)
            guard step > 0 else { continue }
            gone += step
            guard gone >= spacing else { continue }
            gone -= spacing
            let way = CGPoint(x: (to.x - from.x) / step, y: (to.y - from.y) / step)
            let lean = CGPoint(x: -way.y + way.x * 0.4, y: way.x + way.y * 0.4)
            context.move(to: CGPoint(x: to.x - lean.x * threadWidth, y: to.y - lean.y * threadWidth))
            context.addLine(to: CGPoint(x: to.x + lean.x * threadWidth, y: to.y + lean.y * threadWidth))
        }
        context.strokePath()
        context.restoreGState()
    }

    // The thread behind the needle, seen through its eye.
    sew(behind: true)

    // The needle: sharp at its point, as thick as it is by a quarter of
    // the way up, round at its head, and its eye a hole through it.
    context.saveGState()
    let hole = CGMutablePath()
    hole.addRect(CGRect(x: 0, y: 0, width: side, height: side))
    let eye = CGMutablePath()
    eye.move(to: onNeedle(length - eyeFromHead - eyeLength / 2 + eyeWidth / 2, 0))
    eye.addLine(to: onNeedle(length - eyeFromHead + eyeLength / 2 - eyeWidth / 2, 0))
    hole.addPath(eye.copy(strokingWithWidth: eyeWidth, lineCap: .round, lineJoin: .round, miterLimit: 10))
    context.addPath(hole)
    context.clip(using: .evenOdd)
    let body = CGMutablePath()
    let w = needleWidth / 2
    body.addLines(between: [
        point,
        onNeedle(length * 0.25, w), onNeedle(length, w),
        onNeedle(length, -w), onNeedle(length * 0.25, -w),
    ])
    body.closeSubpath()
    context.setFillColor(needle)
    context.addPath(body)
    context.fillPath()
    context.fillEllipse(in: CGRect(x: head.x - w, y: head.y - w, width: needleWidth, height: needleWidth))
    context.restoreGState()

    // The thread out of the eye, in front.
    sew(behind: false)

    let url = URL(fileURLWithPath: file)
    let png = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(png, context.makeImage()!, nil)
    guard CGImageDestinationFinalize(png) else {
        fatalError("couldn't write \(file)")
    }
    print("wrote \(file)")
}

let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().path
let set = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "\(root)/Broidy/Assets.xcassets/AppIcon.appiconset"
try FileManager.default.createDirectory(atPath: set, withIntermediateDirectories: true)
icon(cloth: color(0xF6EEDD), needle: color(0x24467E), thread: color(0x2B6CC4), shine: color(0x5E93DB), to: "\(set)/AppIcon.png")
icon(cloth: color(0x141B2E), needle: color(0xC9D5EA), thread: color(0x8FB4EE), shine: color(0x6C96D8), to: "\(set)/AppIcon-dark.png")
