// The Mac's part of `bin/ui-board`: compares pictures, and puts them on labeled sheets.
import AppKit

struct Pixels {
    var width: Int, height: Int, bytes: [UInt8]

    init?(_ path: String) {
        guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        width = image.width; height = image.height
        bytes = [UInt8](repeating: 0, count: width * height * 4)
        CGContext(data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    }

    /// How much two pictures differ, or nil if they look the same: they have the same size, and few pixels
    /// differ by more than drawing noise. `screen`: the system shows the home indicator only now and
    /// then, so what's in its place isn't compared.
    func difference(from other: Pixels, screen: Bool) -> String? {
        guard width == other.width, height == other.height else { return "new size" }
        // The small iPhone, 750 pixels wide, has a home button instead.
        let indicator = screen && width != 750 ? (x: width / 2 - 330..<width / 2 + 330, y: height - 45..<height - 10) : nil
        var different = 0
        for i in stride(from: 0, to: bytes.count, by: 4) where (0..<4).contains(where: { abs(Int(bytes[i + $0]) - Int(other.bytes[i + $0])) > 3 }) {
            if let indicator, indicator.x.contains(i / 4 % width), indicator.y.contains(i / 4 / width) { continue }
            different += 1
        }
        guard different > 8 else { return nil }
        let share = Double(different) / Double(width * height) * 100
        return share < 0.1 ? "under 0.1%" : String(format: "%.1f%%", share)
    }
}

/// Prints the IDs that look different in two folders, or are missing from the second, and how much of each differs.
func compare(_ new: String, _ old: String, _ names: [String]) {
    var changed = [String?](repeating: nil, count: names.count)
    changed.withUnsafeMutableBufferPointer { result in
        nonisolated(unsafe) let result = result
        DispatchQueue.concurrentPerform(iterations: names.count) { i in
            guard let a = Pixels("\(new)/\(names[i]).png") else { fatalError("Can't read \(names[i])") }
            result[i] = Pixels("\(old)/\(names[i]).webp").map { a.difference(from: $0, screen: names[i].hasPrefix("S")) } ?? "new"
        }
    }
    for (name, changed) in zip(names, changed) { if let changed { print("\(name)\t\(changed)") } }
}

struct Item: Decodable {
    struct Image: Decodable { var file: String?; var caption: String?; var width: CGFloat; var height: CGFloat }
    var title: String
    var images: [Image]
}

/// Draws items left to right in rows, on as many sheets as they need, and prints the sheets' paths.
func sheets(_ out: String, _ items: [Item]) {
    let margin: CGFloat = 28, gap: CGFloat = 14, wide: CGFloat = 2060, tall: CGFloat = 1400
    let titleFont = NSFont.systemFont(ofSize: 22, weight: .semibold), captionFont = NSFont.systemFont(ofSize: 19)
    func text(_ s: String, _ font: NSFont, _ color: NSColor) -> NSAttributedString { NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: color]) }
    struct Placed { var item: Item; var frame: CGRect; var titleHeight: CGFloat; var captions: Bool }
    var pages: [[Placed]] = [[]], x = margin, y = margin, row: CGFloat = 0
    for item in items {
        let images = item.images.map(\.width).reduce(0, +) + gap * CGFloat(item.images.count - 1), w = max(images, 230)
        let title = ceil(text(item.title, titleFont, .white).boundingRect(with: CGSize(width: w, height: 400), options: .usesLineFragmentOrigin).height)
        let captions = item.images.contains { $0.caption != nil }
        let h = title + 10 + (captions ? 28 : 0) + (item.images.map(\.height).max() ?? 0)
        if x > margin, x + w > wide - margin { x = margin; y += row + margin * 1.2; row = 0 }
        if !pages[pages.count - 1].isEmpty, x == margin, y + h > tall - margin { pages.append([]); y = margin }
        pages[pages.count - 1].append(Placed(item: item, frame: CGRect(x: x, y: y, width: w, height: h), titleHeight: title, captions: captions))
        x += w + margin; row = max(row, h)
    }
    for (n, page) in pages.enumerated() where !page.isEmpty {
        let size = CGSize(width: page.map(\.frame.maxX).max()! + margin, height: page.map(\.frame.maxY).max()! + margin)
        let context = CGContext(data: nil, width: Int(ceil(size.width)), height: Int(ceil(size.height)), bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        context.translateBy(x: 0, y: ceil(size.height)); context.scaleBy(x: 1, y: -1)
        context.interpolationQuality = .high
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
        NSColor(srgbRed: 0.23, green: 0.23, blue: 0.25, alpha: 1).setFill(); CGRect(origin: .zero, size: size).insetBy(dx: -2, dy: -2).fill()
        for p in page {
            text(p.item.title, titleFont, .white).draw(with: CGRect(x: p.frame.minX, y: p.frame.minY, width: p.frame.width, height: p.titleHeight), options: .usesLineFragmentOrigin)
            var x = p.frame.minX, y = p.frame.minY + p.titleHeight + 10
            if p.captions { y += 28 }
            for image in p.item.images {
                if let caption = image.caption { text(caption, captionFont, .lightGray).draw(at: CGPoint(x: x, y: y - 28)) }
                let frame = CGRect(x: x, y: y, width: image.width, height: image.height)
                if let file = image.file, let picture = NSImage(contentsOfFile: file) {
                    picture.draw(in: frame, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high.rawValue])
                } else {
                    text("None", captionFont, .lightGray).draw(at: CGPoint(x: x, y: y))
                }
                x += image.width + gap
            }
        }
        let path = pages.count == 1 ? out : out.replacingOccurrences(of: ".png", with: "-\(n + 1).png")
        try! NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
        print(path)
    }
}

/// Saves a picture as a PNG with no transparency, which App Store Connect asks for, and prints its size.
func flatten(_ from: String, _ to: String) {
    guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: from) as CFURL, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { fatalError("Can't read \(from)") }
    let frame = CGRect(x: 0, y: 0, width: image.width, height: image.height)
    let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    context.setFillColor(.black); context.fill(frame); context.draw(image, in: frame)
    try! NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: to))
    print("\(image.width)x\(image.height)")
}

let args = Array(CommandLine.arguments.dropFirst())
switch args.first {
case "compare": compare(args[1], args[2], Array(args.dropFirst(3)))
case "sheet": sheets(args[1], try! JSONDecoder().decode([Item].self, from: FileHandle.standardInput.readDataToEndOfFile()))
case "flatten": flatten(args[1], args[2])
default: fatalError("Use bin/ui-board.")
}
