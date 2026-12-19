// iOS uygulama ikonu: turuncu zemin, kumanda ve kizilotesi dalgalari (1024x1024 PNG)
// Kullanim: swift ikon_uret.swift <cikti.png>
import AppKit

let s: CGFloat = 1024
let img = NSImage(size: NSSize(width: s, height: s))
img.lockFocus()
let ctx = NSGraphicsContext.current!.cgContext
// zemin: turuncu gradyan
let renk = [NSColor(red: 1.0, green: 0.58, blue: 0.10, alpha: 1).cgColor,
            NSColor(red: 0.93, green: 0.33, blue: 0.05, alpha: 1).cgColor] as CFArray
let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: renk, locations: [0, 1])!
ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: s), end: CGPoint(x: s, y: 0), options: [])
// kumanda govdesi (egik)
ctx.saveGState()
ctx.translateBy(x: 400, y: 470)
ctx.rotate(by: -0.42)
let govde = CGRect(x: -125, y: -330, width: 250, height: 600)
ctx.setShadow(offset: CGSize(width: 0, height: -18), blur: 40, color: NSColor.black.withAlphaComponent(0.25).cgColor)
ctx.setFillColor(NSColor(white: 0.12, alpha: 1).cgColor)
ctx.addPath(CGPath(roundedRect: govde, cornerWidth: 110, cornerHeight: 110, transform: nil))
ctx.fillPath()
ctx.setShadow(offset: .zero, blur: 0)
// ust LED ve tuslar
ctx.setFillColor(NSColor(red: 1.0, green: 0.55, blue: 0.1, alpha: 1).cgColor)
ctx.fillEllipse(in: CGRect(x: -30, y: 185, width: 60, height: 60))
ctx.setFillColor(NSColor(white: 0.32, alpha: 1).cgColor)
ctx.fillEllipse(in: CGRect(x: -75, y: 20, width: 150, height: 150))
ctx.setFillColor(NSColor(white: 0.5, alpha: 1).cgColor)
ctx.fillEllipse(in: CGRect(x: -32, y: 63, width: 64, height: 64))
for r in 0..<3 { for c in 0..<3 {
    ctx.setFillColor(NSColor(white: 0.3, alpha: 1).cgColor)
    ctx.fillEllipse(in: CGRect(x: -78 + CGFloat(c) * 58, y: -90 - CGFloat(r) * 62, width: 40, height: 40))
}}
ctx.restoreGState()
// kizilotesi dalgalari (sag ust)
ctx.setStrokeColor(NSColor.white.cgColor)
ctx.setLineCap(.round)
for i in 0..<3 {
    let r = 150 + CGFloat(i) * 105
    ctx.setLineWidth(48)
    ctx.setAlpha(1 - CGFloat(i) * 0.25)
    ctx.addArc(center: CGPoint(x: 470, y: 560), radius: r, startAngle: 0.15, endAngle: 0.95, clockwise: false)
    ctx.strokePath()
}
img.unlockFocus()
// App Store ikonu alfa kanali kabul etmez: dogrudan opak (RGBX) baglama ciz
func yaz(_ boy: Int, _ yol: String) {
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    let bc = CGContext(data: nil, width: boy, height: boy, bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                       bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    bc.interpolationQuality = .high
    var r = CGRect(x: 0, y: 0, width: s, height: s)
    let cg = img.cgImage(forProposedRect: &r, context: nil, hints: nil)!
    bc.draw(cg, in: CGRect(x: 0, y: 0, width: boy, height: boy))
    let rep = NSBitmapImageRep(cgImage: bc.makeImage()!)
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: yol))
}
yaz(1024, CommandLine.arguments[1])
// uygulama ici logo (ust cubuk ve ilk acilis ekrani)
if CommandLine.arguments.count > 2 { yaz(256, CommandLine.arguments[2]) }
print("ikon yazildi")
