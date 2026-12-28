import AppKit
import CoreGraphics

let size = 1024
let cs = CGColorSpaceCreateDeviceRGB()
let ctx = CGContext(data: nil, width: size, height: size,
                    bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
let full = CGRect(x: 0, y: 0, width: size, height: size)
ctx.setFillColor(NSColor(calibratedRed: 0.012, green: 0.032, blue: 0.052, alpha: 1).cgColor)
ctx.fill(full)

func color(_ cyan: CGFloat, _ alpha: CGFloat = 1) -> CGColor {
    NSColor(calibratedRed: 0.05, green: 0.88 + 0.08 * cyan,
            blue: 0.35 + 0.56 * cyan, alpha: alpha).cgColor
}
func dot(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ c: CGFloat = 0) {
    ctx.setFillColor(color(c))
    ctx.fillEllipse(in: CGRect(x: x-r, y: y-r, width: r*2, height: r*2))
}
func line(_ from: CGPoint, _ to: CGPoint, _ c: CGFloat = 0, _ width: CGFloat = 5) {
    ctx.setStrokeColor(color(c, 0.7))
    ctx.setLineWidth(width)
    ctx.move(to: from); ctx.addLine(to: to); ctx.strokePath()
}
func lerp(_ a: CGPoint, _ b: CGPoint, _ t: CGFloat) -> CGPoint {
    CGPoint(x: a.x+(b.x-a.x)*t, y: a.y+(b.y-a.y)*t)
}
func pointCloudPlane(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint, _ d: CGPoint,
                     _ cyan: CGFloat) {
    for iy in 0...24 {
        for ix in 0...27 {
            let u = CGFloat(ix)/27, v = CGFloat(iy)/24
            let top = lerp(a,b,u), bottom = lerp(d,c,u)
            let p = lerp(top,bottom,v)
            dot(p.x,p.y,1.6 + 0.6*(1-v),cyan)
        }
    }
}
// Three walls of a room drawn as a glowing, forward-facing point cloud.
let A=CGPoint(x:145,y:790), B=CGPoint(x:515,y:660), C=CGPoint(x:515,y:230), D=CGPoint(x:145,y:350)
let E=CGPoint(x:875,y:795), F=CGPoint(x:875,y:345)
pointCloudPlane(A,B,C,D,0.95)
pointCloudPlane(B,E,F,C,0.2)
line(A,B,0.8,5); line(B,E,0.3,5); line(B,C,0.35,6)
line(D,C,0.8,5); line(C,F,0.25,5)
// Floor grid perspective.
for i in 0...15 {
    let t=CGFloat(i)/15
    let back=lerp(D,F,t), front=CGPoint(x:55+900*t,y:115)
    for j in 0...13 {
        let p=lerp(back,front,CGFloat(j)/13)
        dot(p.x,p.y,2.1,t)
    }
}
// Scanner target brackets
ctx.setLineWidth(14)
ctx.setStrokeColor(color(0.2,0.92))
let inset: CGFloat=95, len:CGFloat=95
for x in [inset, CGFloat(size)-inset] {
    for y in [inset, CGFloat(size)-inset] {
        let dx:CGFloat = x < 512 ? 1 : -1
        let dy:CGFloat = y < 512 ? 1 : -1
        ctx.move(to: CGPoint(x:x,y:y+dy*len))
        ctx.addLine(to: CGPoint(x:x,y:y))
        ctx.addLine(to: CGPoint(x:x+dx*len,y:y))
        ctx.strokePath()
    }
}
// LiDAR lens in the foreground.
ctx.setStrokeColor(color(0.8,0.9))
ctx.setLineWidth(14)
ctx.strokeEllipse(in:CGRect(x:422,y:405,width:180,height:180))
ctx.setFillColor(color(0.1))
ctx.fillEllipse(in:CGRect(x:492,y:475,width:40,height:40))
let out = "LiDARNightVision/Assets.xcassets/AppIcon.appiconset"
try FileManager.default.createDirectory(atPath:out,withIntermediateDirectories:true)
guard let image = ctx.makeImage() else { fatalError("icon render") }
let rep = NSBitmapImageRep(cgImage:image)
guard let png = rep.representation(using:.png,properties:[:]) else { fatalError("PNG") }
try png.write(to:URL(fileURLWithPath:out+"/AppIcon.png"))
let json = """
{"images":[{"filename":"AppIcon.png","idiom":"universal","platform":"ios","size":"1024x1024"}],"info":{"author":"xcode","version":1}}
"""
try json.write(toFile:out+"/Contents.json",atomically:true,encoding:.utf8)
print("Generated app icon: \(png.count) bytes")
