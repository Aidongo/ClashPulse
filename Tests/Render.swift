import AppKit

@main enum AppIconSet {
    static func render(_ path: String, pixels: Int) throws -> Data {
        let scale = CGFloat(pixels)
        let rect = CGRect(x:0,y:0,width:scale,height:scale)
        guard let svg = NSImage(contentsOfFile:path), svg.isValid,
              let ctx = CGContext(data:nil,width:pixels,height:pixels,bitsPerComponent:8,bytesPerRow:pixels*4,
                                  space:CGColorSpace(name:CGColorSpace.sRGB)!,
                                  bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)
        else { throw CocoaError(.fileReadCorruptFile) }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext:ctx,flipped:false)
        svg.draw(in:rect,from:.zero,operation:.copy,fraction:1)
        NSGraphicsContext.restoreGraphicsState()
        guard let cg = ctx.makeImage(),
              let bytes = NSBitmapImageRep(cgImage:cg).representation(using:.png,properties:[:])
        else { throw CocoaError(.fileWriteUnknown) }
        return bytes
    }

    // Store PNG representations directly. iconutil otherwise re-encodes
    // the two smallest non-Retina slices in its legacy ARGB format.
    static func record(_ tag: String, _ payload: Data) -> Data {
        var length = UInt32(payload.count+8).bigEndian
        return Data(tag.utf8)+Data(bytes:&length,count:4)+payload
    }
    static func main() throws {
        let folder = URL(fileURLWithPath:".build/Pulse.iconset")
        var entries = Data()
        let tags = [(16,"icp4","ic11"),(32,"icp5","ic12"),(128,"ic07","ic13"),
                    (256,"ic08","ic14"),(512,"ic09","ic10")]
        for (width,base,retina) in tags {
            for scale in [1,2] {
                let pixels = width*scale
                let variant = pixels <= 32 ? "icon-small" : "icon"
                let data = try render("Docs/设计稿/图标/\(variant).svg",pixels:pixels)
                let name = "icon_\(width)x\(width)" + (scale == 1 ? "" : "@2x") + ".png"
                try data.write(to:folder.appendingPathComponent(name))
                entries.append(record(scale == 1 ? base : retina,data))
            }
        }
        let file = URL(fileURLWithPath:CommandLine.arguments[1])
        try record("icns",entries).write(to:file,options:.atomic)
        guard let image = NSImage(contentsOf:file), image.isValid, image.representations.count == 10 else {
            throw CocoaError(.fileReadCorruptFile)
        }
        print("PASS icon set, 10 PNG representations")
    }
}
