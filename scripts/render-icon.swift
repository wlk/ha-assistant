// Renders Assets/logo.svg into Resources/AppIcon.icns.
// Usage: swift scripts/render-icon.swift <logo.svg> <output.icns> [preview.png]
import AppKit

enum RenderError: Error, CustomStringConvertible {
    case usage
    case unreadableLogo(String)
    case renderFailed(Int)
    case iconutilFailed(Int32)

    var description: String {
        switch self {
        case .usage: "usage: render-icon.swift <logo.svg> <output.icns> [preview.png]"
        case .unreadableLogo(let path): "cannot read logo at \(path)"
        case .renderFailed(let size): "could not render the logo at \(size) px"
        case .iconutilFailed(let code): "iconutil exited with status \(code)"
        }
    }
}

func pngData(of logo: NSImage, pixels: Int) throws -> Data {
    guard
        let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
        let context = NSGraphicsContext(bitmapImageRep: bitmap)
    else { throw RenderError.renderFailed(pixels) }

    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = context
    context.imageInterpolation = .high
    logo.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels))
    context.flushGraphics()

    guard let data = bitmap.representation(using: .png, properties: [:]) else {
        throw RenderError.renderFailed(pixels)
    }
    return data
}

func render() throws {
    let arguments = CommandLine.arguments.dropFirst()
    guard arguments.count >= 2 else { throw RenderError.usage }
    let paths = Array(arguments)
    guard let logo = NSImage(contentsOfFile: paths[0]) else { throw RenderError.unreadableLogo(paths[0]) }

    let iconset = FileManager.default.temporaryDirectory
        .appendingPathComponent("AppIcon-\(UUID().uuidString).iconset")
    try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: iconset) }

    for points in [16, 32, 128, 256, 512] {
        try pngData(of: logo, pixels: points)
            .write(to: iconset.appendingPathComponent("icon_\(points)x\(points).png"))
        try pngData(of: logo, pixels: points * 2)
            .write(to: iconset.appendingPathComponent("icon_\(points)x\(points)@2x.png"))
    }

    let iconutil = Process()
    iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
    iconutil.arguments = ["--convert", "icns", "--output", paths[1], iconset.path]
    try iconutil.run()
    iconutil.waitUntilExit()
    guard iconutil.terminationStatus == 0 else {
        throw RenderError.iconutilFailed(iconutil.terminationStatus)
    }

    if paths.count > 2 {
        try pngData(of: logo, pixels: 1024).write(to: URL(fileURLWithPath: paths[2]))
    }
}

do {
    try render()
} catch {
    FileHandle.standardError.write(Data("render-icon: \(error)\n".utf8))
    exit(1)
}
