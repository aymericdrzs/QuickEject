// Dessine l'icône de QuickEject et génère AppIcon.icns.  Usage : swift icon.swift
// Motif : le symbole « éjecter » avec deux barres, pour les deux disques éjectés d'un coup.
import AppKit
import SwiftUI

func color(_ hex: Int) -> CGColor {
    CGColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
}

func render(_ px: Int, to path: String) throws {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let c = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.scaleBy(x: CGFloat(px) / 1024, y: CGFloat(px) / 1024)   // grille Apple 1024, forme 824

    let tile = RoundedRectangle(cornerRadius: 185, style: .continuous)
        .path(in: CGRect(x: 100, y: 100, width: 824, height: 824)).cgPath
    c.saveGState()
    c.setShadow(offset: CGSize(width: 0, height: -10 * CGFloat(px) / 1024), blur: 20 * CGFloat(px) / 1024,
                color: CGColor(gray: 0, alpha: 0.3))
    c.addPath(tile); c.setFillColor(color(0xF0441F)); c.fillPath()
    c.restoreGState()
    c.saveGState()
    c.addPath(tile); c.clip()
    c.drawLinearGradient(CGGradient(colorsSpace: space, colors: [color(0xFF6A3D), color(0xE93A17)] as CFArray, locations: nil)!,
                         start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])
    c.restoreGState()

    // Triangle aux angles arrondis (rempli + contour à jointures rondes)
    c.setFillColor(color(0xFFF7F0)); c.setStrokeColor(color(0xFFF7F0))
    c.setLineJoin(.round); c.setLineWidth(56)
    c.move(to: CGPoint(x: 512, y: 720))
    c.addLine(to: CGPoint(x: 716, y: 506)); c.addLine(to: CGPoint(x: 308, y: 506))
    c.closePath(); c.drawPath(using: .fillStroke)
    // Les deux disques
    for y in [354, 246] as [CGFloat] {
        c.addPath(CGPath(roundedRect: CGRect(x: 280, y: y, width: 464, height: 72), cornerWidth: 28, cornerHeight: 28, transform: nil))
    }
    c.fillPath()

    let rep = NSBitmapImageRep(cgImage: c.makeImage()!)
    try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}

let set = NSTemporaryDirectory() + "QuickEject.iconset"
try? FileManager.default.removeItem(atPath: set)
try FileManager.default.createDirectory(atPath: set, withIntermediateDirectories: true)
for s in [16, 32, 128, 256, 512] {
    try render(s, to: "\(set)/icon_\(s)x\(s).png")
    try render(s * 2, to: "\(set)/icon_\(s)x\(s)@2x.png")
}
let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", set, "-o", "AppIcon.icns"]
try p.run(); p.waitUntilExit()
try? FileManager.default.removeItem(atPath: set)
exit(p.terminationStatus)
