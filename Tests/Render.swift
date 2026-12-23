import SwiftUI
import AppKit

@main struct Render {
    @MainActor static func main() throws {
        func png<V: View>(_ v: V, _ scale: CGFloat, _ path: String) throws {
            let renderer = ImageRenderer(content:v)
            renderer.scale = scale
            guard let image = renderer.cgImage else { throw CocoaError(.fileWriteUnknown) }
            let rep = NSBitmapImageRep(cgImage:image)
            try rep.representation(using:.png,properties:[:])!.write(to: URL(fileURLWithPath:path))
        }
        let logo = ZStack {
            RoundedRectangle(cornerRadius:52).fill(Ink.sky)
            Path { p in
                p.move(to:CGPoint(x:34,y:130))
                for (x,y) in [(76,130),(105,59),(148,194),(177,115),(221,115)] {
                    p.addLine(to:CGPoint(x:x,y:y))
                }
            }.stroke(LinearGradient(colors:[Ink.mint,Ink.blue],startPoint:.leading,endPoint:.trailing),
                style:StrokeStyle(lineWidth:15,lineCap:.round,lineJoin:.round))
        }.frame(width:216,height:216).frame(width:256,height:256)
        for width in [16,32,128,256,512] {
            for scale in [1,2] {
                let name = "icon_\(width)x\(width)" + (scale == 1 ? "" : "@2x")
                try png(logo,CGFloat(width*scale)/256,".build/Pulse.iconset/\(name).png")
            }
        }
        let demo = Activity.demo
        let big = Dashboard(data:demo,preview:true).frame(width:344,height:360).background(Ink.sky)
            .clipShape(RoundedRectangle(cornerRadius:23,style:.continuous))
        try png(big,2,".build/large.png")
        let other = HStack {
            Dashboard(data:.unavailable).frame(width:320,height:320).background(Ink.sky)
            Dashboard(data:demo).frame(width:320,height:320).background(Ink.sky)
        }
        try png(other,1,".build/layout.png")
    }
}
