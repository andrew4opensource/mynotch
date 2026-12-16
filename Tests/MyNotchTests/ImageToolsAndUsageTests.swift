import AppKit
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import MyNotch

@MainActor
final class ImageToolsTests {
    private let folder: URL
    private let pasteboard = NSPasteboard.withUniqueName()
    private let store: ConversionStore

    init() throws {
        folder = FileManager.default.temporaryDirectory.appending(path: "ImageToolsTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        store = ConversionStore(folder: folder.appending(path: "Converted"), downloads: folder, pasteboard: pasteboard)
    }

    deinit {
        try? FileManager.default.removeItem(at: folder)
    }

    private func picture(_ name: String, text: String? = nil) throws -> URL {
        let url = folder.appending(path: name)
        let context = CGContext(
            data: nil, width: 800, height: 200, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        )!
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 800, height: 200))
        if let text {
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
            text.draw(at: CGPoint(x: 30, y: 60), withAttributes: [.font: NSFont.systemFont(ofSize: 64), .foregroundColor: NSColor.black])
            NSGraphicsContext.restoreGraphicsState()
        }
        let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, context.makeImage()!, nil)
        #expect(CGImageDestinationFinalize(destination))
        return url
    }

    private func run(_ inputs: [URL], _ format: OutputFormat) async throws {
        store.add(inputs)
        store.choose(format, for: try #require(store.awaitingChoice).id)
        await store.waitUntilIdle()
    }

    @Test func offersTheToolsForPicturesOnly() {
        #expect(OutputFormat.offered(for: .image, inputs: [URL(filePath: "/tmp/a.png")]).suffix(3) == [.cutout, .text, .compress])
        #expect(!FileKind.pdf.formats.contains(.text))
    }

    @Test func copiesTheTextOfEveryPicture() async throws {
        try await run([picture("a.png", text: "Hello notch"), picture("b.png", text: "Second page")], .text)
        #expect(pasteboard.string(forType: .string) == "Hello notch\n\nSecond page")
        #expect(store.results.map(\.name) == ["a.txt", "b.txt"])
    }

    @Test func leavesTheClipboardAloneWhenThereIsNoText() async throws {
        pasteboard.clearContents()
        pasteboard.setString("before", forType: .string)
        try await run([picture("blank.png")], .text)
        #expect(pasteboard.string(forType: .string) == "before")
        #expect(store.failures.map(\.message) == ["No text found in this picture"])
    }

    @Test func saysWhenThereIsNoSubjectToCutOut() async throws {
        try await run([picture("blank.png")], .cutout)
        #expect(store.results.isEmpty)
        #expect(store.failures.map(\.message) == ["No subject found in this picture"])
    }
}

@MainActor
struct ClaudeUsageTests {
    private let report = """
    You are currently using your subscription to power your Claude Code usage

    Current session: 4% used · resets Dec 7 at 10:49pm (Asia/Jakarta)
    Current week (all models): 83% used · resets Dec 10 at 5:59pm (Asia/Jakarta)
    Current week (Opus): 12.5% used

      17%  Run fewer sessions at once · up to 10 at once
    """

    @Test func readsEveryLimitFromTheReport() {
        #expect(UsageWindow.parse(report) == [
            UsageWindow(title: "Session", percentUsed: 4, resets: "Dec 7 at 10:49pm"),
            UsageWindow(title: "Week", percentUsed: 83, resets: "Dec 10 at 5:59pm"),
            UsageWindow(title: "Week (Opus)", percentUsed: 12.5, resets: nil),
        ])
    }

    @Test func asksAgainOnlyWhenStaleAndExplainsAnEmptyReport() async {
        let usage = ClaudeUsageStore { "Nothing here" }
        await usage.refreshIfStale()
        let first = usage.updatedAt
        await usage.refreshIfStale()
        #expect(usage.updatedAt == first)
        #expect(usage.windows.isEmpty)
        #expect(usage.problem != nil)
        await usage.refreshIfStale(now: .now + ClaudeUsageStore.staleAfter + 1)
        #expect(usage.updatedAt != first)
    }
}
