import AppKit
import Foundation

guard CommandLine.arguments.count == 4 else {
    fputs("Usage: swift pixel-diff.swift <realDir> <bloodDir> <outDir>\n", stderr)
    exit(2)
}
let realDir = CommandLine.arguments[1]
let bloodDir = CommandLine.arguments[2]
let outDir = CommandLine.arguments[3]
try? FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)

func loadRGBA(_ path: String) -> (w: Int, h: Int, data: [UInt8])? {
    guard let img = NSImage(contentsOfFile: path),
          let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
    let w = cg.width, h = cg.height
    var data = [UInt8](repeating: 0, count: w * h * 4)
    let cs = CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(data: &data, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                              space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
    ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
    return (w, h, data)
}

func saveRGBA(_ path: String, w: Int, h: Int, data: [UInt8]) {
    var mut = data
    let cs = CGColorSpaceCreateDeviceRGB()
    mut.withUnsafeMutableBytes { ptr in
        guard let ctx = CGContext(data: ptr.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let cg = ctx.makeImage() else { return }
        let rep = NSBitmapImageRep(cgImage: cg)
        if let png = rep.representation(using: .png, properties: [:]) {
            try? png.write(to: URL(fileURLWithPath: path))
        }
    }
}

func rgb(_ d: [UInt8], _ w: Int, _ x: Int, _ y: Int) -> (Int, Int, Int) {
    let i = (y * w + x) * 4
    return (Int(d[i]), Int(d[i+1]), Int(d[i+2]))
}

func regionStats(_ a: [UInt8], _ b: [UInt8], w: Int, y0: Int, y1: Int) -> (mae: Double, pct8: Double, pct24: Double) {
    var sumAbs: Double = 0
    var c8 = 0, c24 = 0
    let count = max(1, (y1 - y0) * w)
    for y in y0..<y1 {
        let row = y * w * 4
        for x in 0..<w {
            let i = row + x * 4
            let dr = abs(Int(a[i]) - Int(b[i]))
            let dg = abs(Int(a[i+1]) - Int(b[i+1]))
            let db = abs(Int(a[i+2]) - Int(b[i+2]))
            let m = max(dr, max(dg, db))
            sumAbs += Double(dr + dg + db) / 3.0
            if m > 8 { c8 += 1 }
            if m > 24 { c24 += 1 }
        }
    }
    return (sumAbs / Double(count), Double(c8) * 100.0 / Double(count), Double(c24) * 100.0 / Double(count))
}

func findBox(_ d: [UInt8], w: Int, h: Int, x0: Int = 0, x1: Int = -1, y0: Int, y1: Int, pred: (Int, Int, Int) -> Bool) -> CGRect? {
    let ex = x1 < 0 ? w : min(w, x1)
    var minX = ex, maxX = -1, minY = h, maxY = -1
    for y in y0..<min(h, y1) {
        let row = y * w * 4
        for x in max(0, x0)..<ex {
            let i = row + x * 4
            if pred(Int(d[i]), Int(d[i+1]), Int(d[i+2])) {
                if x < minX { minX = x }; if x > maxX { maxX = x }
                if y < minY { minY = y }; if y > maxY { maxY = y }
            }
        }
    }
    guard maxX >= minX, maxY >= minY else { return nil }
    return CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
}

func fmtPt(_ r: CGRect?, _ sc: Double = 3.0) -> String {
    guard let r else { return "none" }
    return String(format: "(%.1f, %.1f, %.1f×%.1f pt)", r.minX/sc, r.minY/sc, r.width/sc, r.height/sc)
}

func deltaPt(_ a: CGRect?, _ b: CGRect?, _ sc: Double = 3.0) -> String {
    guard let a, let b else { return "n/a" }
    return String(format: "Δx=%+.1f Δy=%+.1f Δw=%+.1f Δh=%+.1f pt",
                  (b.minX-a.minX)/sc, (b.minY-a.minY)/sc, (b.width-a.width)/sc, (b.height-a.height)/sc)
}

let files = (try? FileManager.default.contentsOfDirectory(atPath: realDir))?.filter { $0.hasSuffix(".png") }.sorted() ?? []
for f in files {
    let rp = (realDir as NSString).appendingPathComponent(f)
    let bp = (bloodDir as NSString).appendingPathComponent(f)
    guard FileManager.default.fileExists(atPath: bp),
          let r = loadRGBA(rp), let b = loadRGBA(bp), r.w == b.w, r.h == b.h else {
        print("SKIP \(f) (missing pair or size mismatch)")
        continue
    }
    let w = r.w, h = r.h
    let yHdr0 = Int(Double(h) * 0.068), yHdr1 = Int(Double(h) * 0.135)
    let yBot0 = Int(Double(h) * 0.72), yBot1 = Int(Double(h) * 0.99)
    let full = regionStats(r.data, b.data, w: w, y0: yHdr0, y1: h)
    let hdr = regionStats(r.data, b.data, w: w, y0: yHdr0, y1: yHdr1)
    let bot = regionStats(r.data, b.data, w: w, y0: yBot0, y1: yBot1)
    print(String(format: "=== %@ (%dx%d) ===", f, w, h))
    print(String(format: "  full(no-sb): MAE=%.1f  >8=%.1f%%  >24=%.1f%%", full.mae, full.pct8, full.pct24))
    print(String(format: "  header:      MAE=%.1f  >8=%.1f%%  >24=%.1f%%", hdr.mae, hdr.pct8, hdr.pct24))
    print(String(format: "  bottom:      MAE=%.1f  >8=%.1f%%  >24=%.1f%%", bot.mae, bot.pct8, bot.pct24))

    // Left menu circle & right more circle
    if !f.contains("settings") && !f.contains("drawer") {
        let rMenu = findBox(r.data, w: w, h: h, x0: 0, x1: w/4, y0: yHdr0, y1: yHdr1) { cr, cg, cb in max(cr, max(cg, cb)) > 35 }
        let bMenu = findBox(b.data, w: w, h: h, x0: 0, x1: w/4, y0: yHdr0, y1: yHdr1) { cr, cg, cb in max(cr, max(cg, cb)) > 35 }
        print("  MenuCircle:  real=\(fmtPt(rMenu)) blood=\(fmtPt(bMenu)) \(deltaPt(rMenu, bMenu))")
    }
    if f.contains("permission") {
        let rBlue = findBox(r.data, w: w, h: h, y0: yBot0, y1: yBot1) { cr, cg, cb in cb - cr > 100 && cb > 150 }
        let bBlue = findBox(b.data, w: w, h: h, y0: yBot0, y1: yBot1) { cr, cg, cb in cb - cr > 100 && cb > 150 }
        print("  AlwaysAllow: real=\(fmtPt(rBlue)) blood=\(fmtPt(bBlue)) \(deltaPt(rBlue, bBlue))")
        if let rb = rBlue, let bb = bBlue {
            let rc = rgb(r.data, w, Int(rb.midX), Int(rb.minY + 12))
            let bc = rgb(b.data, w, Int(bb.midX), Int(bb.minY + 12))
            print(String(format: "  AlwaysRGB:   real=#%02X%02X%02X blood=#%02X%02X%02X", rc.0, rc.1, rc.2, bc.0, bc.1, bc.2))
        }
    }
    if f.contains("new-session") || f.contains("reconnecting") {
        let rComp = findBox(r.data, w: w, h: h, y0: Int(Double(h) * 0.85), y1: h) { cr, cg, cb in max(cr, max(cg, cb)) > 22 }
        let bComp = findBox(b.data, w: w, h: h, y0: Int(Double(h) * 0.85), y1: h) { cr, cg, cb in max(cr, max(cg, cb)) > 22 }
        print("  Composer:    real=\(fmtPt(rComp)) blood=\(fmtPt(bComp)) \(deltaPt(rComp, bComp))")
    }
    if f.contains("drawer") {
        let rc = rgb(r.data, w, Int(Double(w)*0.15), Int(Double(h)*0.78))
        let bc = rgb(b.data, w, Int(Double(w)*0.15), Int(Double(h)*0.78))
        print(String(format: "  DrawerBg:    real=#%02X%02X%02X blood=#%02X%02X%02X", rc.0, rc.1, rc.2, bc.0, bc.1, bc.2))
    }
    if f.contains("settings") {
        let rbg = rgb(r.data, w, Int(Double(w)*0.02), Int(Double(h)*0.50))
        let bbg = rgb(b.data, w, Int(Double(w)*0.02), Int(Double(h)*0.50))
        let rcd = rgb(r.data, w, Int(Double(w)*0.50), Int(Double(h)*0.41))
        let bcd = rgb(b.data, w, Int(Double(w)*0.50), Int(Double(h)*0.50))
        print(String(format: "  SettingsBg:  real=#%02X%02X%02X blood=#%02X%02X%02X  Card: real=#%02X%02X%02X blood=#%02X%02X%02X",
                             rbg.0, rbg.1, rbg.2, bbg.0, bbg.1, bbg.2, rcd.0, rcd.1, rcd.2, bcd.0, bcd.1, bcd.2))
    }

    let sw = w / 2, sh = h / 2, outW = sw * 3
    var out = [UInt8](repeating: 255, count: outW * sh * 4)
    for y in 0..<sh {
        let sy = y * 2
        for x in 0..<sw {
            let sx = x * 2
            let si = (sy * w + sx) * 4
            let (rr, rg, rb) = (r.data[si], r.data[si+1], r.data[si+2])
            let (br, bg, bb) = (b.data[si], b.data[si+1], b.data[si+2])
            let o1 = (y * outW + x) * 4
            out[o1] = rr; out[o1+1] = rg; out[o1+2] = rb
            let o2 = (y * outW + sw + x) * 4
            out[o2] = br; out[o2+1] = bg; out[o2+2] = bb
            let o3 = (y * outW + sw*2 + x) * 4
            out[o3]   = UInt8(min(255, abs(Int(rr) - Int(br)) * 4))
            out[o3+1] = UInt8(min(255, abs(Int(rg) - Int(bg)) * 4))
            out[o3+2] = UInt8(min(255, abs(Int(rb) - Int(bb)) * 4))
        }
    }
    saveRGBA((outDir as NSString).appendingPathComponent("diff-" + f), w: outW, h: sh, data: out)
}