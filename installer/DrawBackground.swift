import AppKit
import UniformTypeIdentifiers

let width = 680, height = 410
let colors = CGColorSpace(name: CGColorSpace.sRGB)!
let canvas = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                       bytesPerRow: 0, space: colors, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
let fill = CGGradient(colorsSpace: colors, colors: [
    CGColor(red: 0.08, green: 0.13, blue: 0.23, alpha: 1),
    CGColor(red: 0.19, green: 0.26, blue: 0.47, alpha: 1),
    CGColor(red: 0.31, green: 0.55, blue: 0.63, alpha: 1)
] as CFArray, locations: nil)!
canvas.drawLinearGradient(fill, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 670, y: 400),
                          options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(cgContext: canvas, flipped: false)
let heading = NSAttributedString(string: "DeskLaunch", attributes: [
    .font: NSFont.systemFont(ofSize: 43, weight: .semibold), .foregroundColor: NSColor.white
])
heading.draw(at: CGPoint(x: 34, y: 326))
let caption = NSAttributedString(string: "Drag DeskLaunch into Applications", attributes: [
    .font: NSFont.systemFont(ofSize: 17, weight: .medium), .foregroundColor: NSColor.white.withAlphaComponent(0.83)
])
caption.draw(at: CGPoint(x: 36, y: 295))
NSGraphicsContext.restoreGraphicsState()
canvas.setStrokeColor(CGColor(red: 0.77, green: 0.91, blue: 0.98, alpha: 0.85))
canvas.setLineWidth(3)
canvas.setLineCap(.round)
canvas.setLineJoin(.round)
canvas.move(to: CGPoint(x: 297, y: 186))
canvas.addLine(to: CGPoint(x: 379, y: 186))
canvas.move(to: CGPoint(x: 366, y: 198))
canvas.addLine(to: CGPoint(x: 379, y: 186))
canvas.addLine(to: CGPoint(x: 366, y: 174))
canvas.strokePath()
let destination = URL(fileURLWithPath: CommandLine.arguments[1])
let output = CGImageDestinationCreateWithURL(destination as CFURL, UTType.png.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(output, canvas.makeImage()!, nil)
precondition(CGImageDestinationFinalize(output))
