import AppKit
for n in [16,32,128,256,512] {
    for scale in [1,2] {
        let px=n*scale
        let rep=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:px,pixelsHigh:px,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        NSGraphicsContext.saveGraphicsState()
        let c=NSGraphicsContext(bitmapImageRep:rep)!
        NSGraphicsContext.current=c
        let ratio=CGFloat(px)/1024
        c.cgContext.scaleBy(x:ratio,y:ratio)
        func rect(_ r:CGRect,_ radius:CGFloat,_ color:NSColor){
            color.setFill()
            NSBezierPath(roundedRect:r,xRadius:radius,yRadius:radius).fill()
        }
        let bg=NSColor(srgbRed:0.96,green:0.94,blue:0.88,alpha:1)
        let dark=NSColor(srgbRed:0.12,green:0.14,blue:0.15,alpha:1)
        let accent=NSColor(srgbRed:1,green:0.34,blue:0.09,alpha:1)
        rect(.init(x:100,y:90,width:824,height:824),180,.lightGray)
        rect(.init(x:100,y:104,width:824,height:824),180,bg)
        rect(.init(x:189,y:193,width:646,height:646),323,dark)
        for i in -2...2{
            let h=CGFloat([140,280,426,280,140][i+2])
            rect(.init(x:CGFloat(480+102*i),y:516-h/2,width:64,height:h),32,i==0 ? accent:bg)
        }
        NSGraphicsContext.restoreGraphicsState()
        let url=URL(fileURLWithPath:"build/StereoLab.iconset/icon_\(n)x\(n)\(scale==2 ? "@2x":"").png")
        try rep.representation(using:.png,properties:[:])!.write(to:url)
    }
}
