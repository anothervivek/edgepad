// Draws the app icon: swift icon.swift <outdir>  ->  icon.icns and icon.ico
import SwiftUI
import AppKit
struct Icon: View {
    func bar(_ c: Color, _ w: CGFloat, _ h: CGFloat, _ x: CGFloat, _ y: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 34).fill(c).shadow(color: c, radius: 30).frame(width: w, height: h).position(x: x, y: y)
    }
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 185).fill(LinearGradient(colors: [Color(white: 0.2), Color(white: 0.06)], startPoint: .top, endPoint: .bottom))
                .frame(width: 824, height: 824)
            bar(.orange, 600, 84, 512, 292); bar(.yellow, 84, 350, 254, 537)
            bar(.teal, 84, 350, 770, 537); bar(.green, 600, 84, 512, 782)
            Circle().fill(.white).shadow(color: .white, radius: 40).frame(width: 120, height: 120).position(x: 512, y: 537)
        }.frame(width: 1024, height: 1024)
    }
}
@main struct Main {
    @MainActor static func main() throws {
        let out = URL(fileURLWithPath: CommandLine.arguments[1]), set = out.appendingPathComponent("icon.iconset")
        try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
        func png(_ px: Int) -> Data {
            let r = ImageRenderer(content: Icon()); r.scale = CGFloat(px) / 1024
            return NSBitmapImageRep(cgImage: r.cgImage!).representation(using: .png, properties: [:])!
        }
        for s in [16, 32, 128, 256, 512] {
            try png(s).write(to: set.appendingPathComponent("icon_\(s)x\(s).png"))
            try png(s * 2).write(to: set.appendingPathComponent("icon_\(s)x\(s)@2x.png"))
        }
        // .ico: header, one directory entry per size, then the PNGs
        let sizes = [16, 32, 48, 256], images = sizes.map(png)
        var d = Data()
        func le(_ v: Int, _ n: Int) { for i in 0..<n { d.append(UInt8((v >> (8 * i)) & 255)) } }
        le(0, 2); le(1, 2); le(sizes.count, 2)
        var offset = 6 + 16 * sizes.count
        for (s, i) in zip(sizes, images) { le(s & 255, 1); le(s & 255, 1); le(0, 2); le(1, 2); le(32, 2); le(i.count, 4); le(offset, 4); offset += i.count }
        images.forEach { d.append($0) }
        try d.write(to: out.appendingPathComponent("icon.ico"))
    }
}
