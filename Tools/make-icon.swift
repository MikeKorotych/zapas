// Draws the icon, matches, one burning and one burnt down, into Resources/AppIcon.icns and docs/icon.png. Usage: swift Tools/make-icon.swift
import SwiftUI

let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()

typealias P = CGPath
func rr(_ x: CGFloat,_ y: CGFloat,_ w: CGFloat,_ h: CGFloat,_ r: CGFloat) -> P { P(roundedRect: CGRect(x:x,y:y,width:w,height:h), cornerWidth: min(r,w/2,h/2), cornerHeight: min(r,w/2,h/2), transform: nil) }
func dot(_ x: CGFloat,_ y: CGFloat,_ r: CGFloat) -> P { P(ellipseIn: CGRect(x:x-r,y:y-r,width:2*r,height:2*r), transform: nil) }
func pt(_ x: CGFloat,_ y: CGFloat) -> CGPoint { CGPoint(x:x,y:y) }
enum M { case silver, dim, fire }
typealias Art = [(P, M)]

/// The symbol on a square of 700, from the top left corner.
func symbol() -> Art {
    var a: Art = []; for x in [CGFloat(200),302] { a.append((rr(x-22,215,44,330,14).union(dot(x,215,43)),.silver)) }
    a.append((rr(382,292,44,253,14),.silver))
    let f = CGMutablePath(); f.move(to: pt(409,118)); f.addCurve(to: pt(453,226), control1: pt(424,152), control2: pt(453,184)); f.addCurve(to: pt(403,283), control1: pt(453,262), control2: pt(431,283)); f.addCurve(to: pt(355,232), control1: pt(375,283), control2: pt(355,262)); f.addCurve(to: pt(409,118), control1: pt(355,190), control2: pt(414,176)); f.closeSubpath()
    a.append((f,.fire))
    let s = CGMutablePath(); s.addLines(between: [pt(480,420),pt(491,410),pt(502,424),pt(513,419),pt(524,434),pt(524,545),pt(480,545)]); s.closeSubpath()
    a.append((s,.dim)); return a
}

let sp = CGColorSpace(name: CGColorSpace.sRGB)!
func col(_ h: UInt32,_ a: CGFloat = 1) -> CGColor { CGColor(srgbRed: CGFloat(h>>16&255)/255, green: CGFloat(h>>8&255)/255, blue: CGFloat(h&255)/255, alpha: a) }
func grad(_ s: [(CGFloat, CGColor)]) -> CGGradient { CGGradient(colorsSpace: sp, colors: s.map(\.1) as CFArray, locations: s.map(\.0))! }
func ctx(_ w: Int,_ h: Int) -> CGContext { let c = CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:0,space:sp,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!; c.interpolationQuality = .high; return c }
let all: CGGradientDrawingOptions = [.drawsBeforeStartLocation,.drawsAfterEndLocation]
/// The slab and the symbol: every part is a piece of metal with a side, a polished edge and a shadow.
func icon(_ art: Art,_ px: Int) -> CGImage {
    let c = ctx(px,px), u = CGFloat(px)/1024; c.scaleBy(x:u,y:u)
    let plate = CGRect(x:100,y:100,width:824,height:824)
    func o(_ i: CGFloat) -> P { Path(roundedRect: plate.insetBy(dx:i,dy:i), cornerRadius:186-i, style:.continuous).cgPath }
    c.saveGState(); c.setShadow(offset: CGSize(width:0,height:-12*u), blur:24*u, color: CGColor(gray:0,alpha:0.4)); c.addPath(o(0)); c.setFillColor(col(0)); c.fillPath(); c.restoreGState()
    c.addPath(o(0)); c.clip()
    // The slab: matte, lit from above, a soft gleam low on the right, darker where it bends away.
    c.drawLinearGradient(grad([(0,col(0x5E5957)),(0.28,col(0x403D3D)),(0.62,col(0x1A191A)),(1,col(0x020202))]), start: pt(0,924), end: pt(0,100), options: all)
    c.drawRadialGradient(grad([(0,col(0x8A8684,0.20)),(1,col(0x8A8684,0))]), startCenter: pt(700,330), startRadius: 0, endCenter: pt(700,330), endRadius: 330, options: [])
    for k in 0..<26 { c.addPath(o(CGFloat(k)*1.6).copy(strokingWithWidth: 5, lineCap:.round, lineJoin:.round, miterLimit:10)); c.setFillColor(col(0,0.085*(1-CGFloat(k)/26))); c.fillPath() }
    c.saveGState(); c.addPath(o(1.5).copy(strokingWithWidth: 5, lineCap:.round, lineJoin:.round, miterLimit:10)); c.clip()
    c.drawLinearGradient(grad([(0,col(0xFFFFFF,0.50)),(0.14,col(0xFFFFFF,0.18)),(0.5,col(0xFFFFFF,0.10)),(0.85,col(0xFFFFFF,0.12)),(1,col(0xFFFFFF,0.34))]), start: pt(0,924), end: pt(0,100), options: all); c.restoreGState()
    let z: CGFloat = (px <= 32 ? 1.16 : 0.97) * 824/700
    c.translateBy(x:512,y:512); c.scaleBy(x:z,y:-z); c.translateBy(x:-350,y:-350)
    let deep: CGFloat = 15
    for (p,m) in art {
        let (t,b,s1,s2): (UInt32,UInt32,UInt32,UInt32) = switch m {
        case .silver: (0xFFFFFF,0x9C9C9E,0x8C8C8E,0x3C3C3E)
        case .dim: (0x8E8E90,0x4C4C4E,0x47474A,0x1E1E20)
        case .fire: (0xFFD04A,0xF08A00,0xB45A00,0x6A3000) }
        let q = p.boundingBox, near = m == .fire, y0 = near ? q.minY : 110, y1 = near ? q.maxY : 600
        // The shadows on the slab: a wide soft one and a short dark one.
        for (dy,bl,al) in [(CGFloat(34),CGFloat(46),CGFloat(0.55)),(20,14,0.8)] { c.saveGState(); c.setShadow(offset: CGSize(width:0,height:-dy*u*z), blur:bl*u*z, color: CGColor(gray:0,alpha:al)); c.addPath(p); c.setFillColor(col(s2)); c.fillPath(); c.restoreGState() }
        // The side: seen from slightly below, so it shows under every lower edge.
        for k in stride(from: deep, through: 0, by: -0.5) { var mv = CGAffineTransform(translationX: -k*0.16, y: k); let w = k/deep
            c.addPath(p.copy(using:&mv)!); let v = col(s1).components!, d = col(s2).components!, e = w > 0.82 ? 1.55 : 1.0; c.setFillColor(CGColor(srgbRed: min(1,(v[0]*(1-w)+d[0]*w)*e), green: min(1,(v[1]*(1-w)+d[1]*w)*e), blue: min(1,(v[2]*(1-w)+d[2]*w)*e), alpha:1)); c.fillPath() }
        // The dark seam, the face and its polished edge.
        c.addPath(p); c.setFillColor(col(s2)); c.fillPath()
        c.saveGState(); c.addPath(p); c.clip()
        c.drawLinearGradient(grad([(0,col(t)),(1,col(b))]), start: pt(0,y0), end: pt(0,y1), options: all)
        c.drawLinearGradient(grad([(0,col(0xFFFFFF,0)),(1,col(0xFFFFFF,0.16))]), start: pt(150,0), end: pt(560,0), options: all)
        c.addPath(p.copy(strokingWithWidth: 13, lineCap:.round, lineJoin:.round, miterLimit:10)); c.setFillColor(col(s2,0.30)); c.fillPath()
        c.addPath(p.copy(strokingWithWidth: 9, lineCap:.round, lineJoin:.round, miterLimit:10)); c.setFillColor(col(0xFFFFFF, near ? 0.55 : m == .dim ? 0.38 : 0.92)); c.fillPath()
        c.restoreGState()
    }
    return c.makeImage()!
}
func png(_ size: Int) -> Data { NSBitmapImageRep(cgImage: icon(symbol(), size)).representation(using: .png, properties: [:])! }

let set = FileManager.default.temporaryDirectory.appending(path: "Zapas-\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    try png(size).write(to: set.appending(path: "icon_\(size)x\(size).png"))
    try png(size * 2).write(to: set.appending(path: "icon_\(size)x\(size)@2x.png"))
}
let pack = Process()
pack.executableURL = URL(filePath: "/usr/bin/iconutil")
pack.arguments = ["-c", "icns", set.path, "-o", root.appending(path: "Resources/AppIcon.icns").path]
try pack.run()
pack.waitUntilExit()
try png(256).write(to: root.appending(path: "docs/icon.png"))
try FileManager.default.removeItem(at: set)
