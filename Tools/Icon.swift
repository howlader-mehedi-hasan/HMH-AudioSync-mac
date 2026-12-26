import AppKit
import Foundation

let dir=URL(fileURLWithPath:".build/AudioSync.iconset")
try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
for size in [16,32,128,256,512] {
    for scale in [1,2] {
        let width=size*scale
        let bitmap=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:width,pixelsHigh:width,bitsPerSample:8,
            samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        let ctx=NSGraphicsContext(bitmapImageRep:bitmap)!.cgContext
        ctx.scaleBy(x:CGFloat(width)/1024,y:CGFloat(width)/1024)
        let shape=CGPath(roundedRect:CGRect(x:100,y:100,width:824,height:824),cornerWidth:189,cornerHeight:189,transform:nil)
        ctx.setShadow(offset:CGSize(width:0,height:-15),blur:27,color:CGColor(gray:0,alpha:0.28))
        ctx.addPath(shape); ctx.fillPath()
        ctx.setShadow(offset:.zero,blur:0,color:nil)
        ctx.addPath(shape); ctx.clip()
        let colors=[CGColor(red:0.03,green:0.10,blue:0.22,alpha:1),
                    CGColor(red:0.02,green:0.32,blue:0.36,alpha:1),
                    CGColor(red:0.04,green:0.62,blue:0.55,alpha:1)]
        let grad=CGGradient(colorsSpace:CGColorSpaceCreateDeviceRGB(),colors:colors as CFArray,locations:[0,0.62,1])!
        ctx.drawLinearGradient(grad,start:CGPoint(x:340,y:100),end:CGPoint(x:735,y:924),options:[.drawsBeforeStartLocation,.drawsAfterEndLocation])
        ctx.setLineCap(.round)
        for k in [1.0,-1.0] {
            for (r,a) in [(225.0,0.98),(306.0,0.58)] {
                let center=k>0 ? 0.0 : Double.pi
                ctx.setStrokeColor(CGColor(red:0.47,green:1,blue:0.87,alpha:a))
                ctx.setLineWidth(39)
                ctx.addArc(center:CGPoint(x:512,y:512),radius:r,startAngle:center-0.65,endAngle:center+0.65,clockwise:false)
                ctx.strokePath()
            }
        }
        ctx.setLineWidth(63)
        ctx.setStrokeColor(CGColor(gray:1,alpha:1))
        for (i,h) in [84.0,190,115].enumerated() {
            let x=CGFloat(512+100*(i-1))
            ctx.move(to:CGPoint(x:x,y:512-h)); ctx.addLine(to:CGPoint(x:x,y:512+h))
            ctx.strokePath()
        }
        let suffix=scale==2 ? "@2x":""
        try bitmap.representation(using:.png,properties:[:])!.write(to:dir.appendingPathComponent("icon_\(size)x\(size)\(suffix).png"))
    }
}
