import AppKit
import UniformTypeIdentifiers

let surface = CGContext(data: nil, width: 512, height: 512, bitsPerComponent: 8,
                        bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    CGColor(red: r, green: g, blue: b, alpha: a)
}
func rounded(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> CGPath {
    CGPath(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerWidth: r, cornerHeight: r, transform: nil)
}
surface.saveGState()
surface.addPath(rounded(36, 36, 440, 440, 106))
surface.clip()
let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                      colors: [color(0.045, 0.08, 0.22), color(0.16, 0.33, 0.64), color(0.30, 0.61, 0.84)] as CFArray,
                      locations: nil)!
surface.drawLinearGradient(grad, start: CGPoint(x: 58, y: 26), end: CGPoint(x: 440, y: 488), options: [])
surface.restoreGState()
surface.addPath(rounded(121, 173, 270, 174, 28))
surface.setStrokeColor(color(0.92, 0.98, 1))
surface.setLineWidth(15)
surface.strokePath()
surface.addPath(rounded(157, 211, 86, 99, 12))
surface.setFillColor(color(0.56, 0.81, 1))
surface.fillPath()
surface.addPath(rounded(255, 211, 98, 99, 12))
surface.setFillColor(color(0.70, 0.87, 1))
surface.fillPath()
surface.setStrokeColor(color(0.92, 0.98, 1))
surface.setLineCap(.round)
surface.move(to: CGPoint(x: 256, y: 171))
surface.addLine(to: CGPoint(x: 256, y: 134))
surface.move(to: CGPoint(x: 211, y: 133))
surface.addLine(to: CGPoint(x: 301, y: 133))
surface.strokePath()

let image = URL(fileURLWithPath: CommandLine.arguments[1])
let output = CGImageDestinationCreateWithURL(image as CFURL, UTType.png.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(output, surface.makeImage()!, nil)
precondition(CGImageDestinationFinalize(output))
