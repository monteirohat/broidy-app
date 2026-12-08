// Draws the app icon: a capybara, side on, sewn in a fill stitch on blue.
//
//   swift scripts/make-icon.swift [folder]
//
// Writes the light and the dark icon into the asset catalog, or into
// `folder` to look at first. The app draws the same capybara, small, as
// its mark (`Capybara` in Broidy/Home/HomeView.swift).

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

func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }

/// The capybara, facing right: a long barrel of a body, a big boxy head
/// held forward, short legs, no tail; and its ear, eye and nostril.
func capybara() -> CGPath {
    let b = CGMutablePath()
    b.move(to: p(176, 540))
    // The rump, up to the back, which runs nearly level to the shoulders.
    b.addCurve(to: p(380, 352), control1: p(172, 430), control2: p(260, 356))
    b.addCurve(to: p(612, 368), control1: p(480, 348), control2: p(572, 366))
    // The head: flat on top, sloping a little to a tall, blunt muzzle.
    b.addCurve(to: p(806, 366), control1: p(652, 370), control2: p(740, 350))
    b.addCurve(to: p(872, 430), control1: p(846, 374), control2: p(870, 396))
    b.addCurve(to: p(842, 530), control1: p(876, 476), control2: p(870, 516))
    b.addCurve(to: p(740, 548), control1: p(816, 546), control2: p(776, 550))
    // The throat and chest, and the front leg.
    b.addCurve(to: p(664, 600), control1: p(704, 548), control2: p(672, 566))
    b.addCurve(to: p(672, 724), control1: p(658, 640), control2: p(672, 690))
    b.addCurve(to: p(604, 730), control1: p(674, 744), control2: p(606, 746))
    b.addLine(to: p(602, 668))
    // The belly, the hind leg, and the haunch back up to the rump.
    b.addCurve(to: p(414, 672), control1: p(540, 688), control2: p(470, 690))
    b.addLine(to: p(410, 724))
    b.addCurve(to: p(330, 730), control1: p(410, 746), control2: p(332, 746))
    b.addCurve(to: p(176, 540), control1: p(282, 728), control2: p(184, 660))
    b.closeSubpath()
    b.addEllipse(in: ear)
    return b
}
let ear = CGRect(x: 626, y: 334, width: 44, height: 40)
let eye = CGRect(x: 738, y: 400, width: 20, height: 15)
let nostril = CGRect(x: 846, y: 418, width: 13, height: 9)

/// The fill stitch: rows of stitches, each row's set a third of a stitch
/// along from the last, the rows leaning up a little to the right; how
/// long a stitch is, the gap to the next, how far apart the rows lie, and
/// how thick a stitch is drawn.
let (stitch, gap, row, thickness): (CGFloat, CGFloat, CGFloat, CGFloat) = (30, 12, 11.5, 9)
let lean: CGFloat = -0.30

func icon(cloth: CGColor, thread: CGColor, shade: CGColor, eyes: CGColor, to file: String) {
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

    // The capybara, a little up and left to sit in the middle.
    context.translateBy(x: -12, y: -34)
    let shape = capybara()

    // The cloth showing between the stitches, a shade darker than the thread.
    context.setFillColor(shade)
    context.addPath(shape)
    context.fillPath()

    // The stitches.
    context.saveGState()
    context.addPath(shape)
    context.clip()
    context.translateBy(x: side / 2, y: side / 2)
    context.rotate(by: lean)
    context.translateBy(x: -side / 2, y: -side / 2)
    context.setStrokeColor(thread)
    context.setLineWidth(thickness)
    context.setLineCap(.round)
    var n = 0
    var y: CGFloat = -side / 2
    while y < side * 1.5 {
        context.setLineDash(phase: CGFloat(n % 3) * (stitch + gap) / 3, lengths: [stitch, gap])
        context.move(to: p(-side / 2, y))
        context.addLine(to: p(side * 1.5, y))
        context.strokePath()
        y += row
        n += 1
    }
    context.restoreGState()

    context.setFillColor(eyes)
    context.fillEllipse(in: eye)
    context.fillEllipse(in: nostril)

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
icon(cloth: color(0x1E3A66), thread: color(0xC9945F), shade: color(0x9A6A40), eyes: color(0x1E1610), to: "\(set)/AppIcon.png")
icon(cloth: color(0x121A26), thread: color(0xC9945F), shade: color(0x8A5E38), eyes: color(0x120D09), to: "\(set)/AppIcon-dark.png")
