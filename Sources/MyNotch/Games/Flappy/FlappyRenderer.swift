import SwiftUI

enum FlappyRenderer {
    private static let pipeBody = Color(red: 0.36, green: 0.74, blue: 0.27)
    private static let pipeShade = Color(red: 0.2, green: 0.5, blue: 0.16)
    private static let pipeHighlight = Color.white.opacity(0.18)
    private static let birdBody = Color(red: 1.0, green: 0.84, blue: 0.27)
    private static let birdWing = Color(red: 0.96, green: 0.6, blue: 0.18)
    private static let birdBeak = Color(red: 0.96, green: 0.46, blue: 0.14)
    private static let groundFill = Color(white: 0.14)
    private static let groundEdge = Color(white: 0.3)
    private static let groundStripe = Color(white: 0.22)

    static func draw(_ engine: FlappyEngine, in context: inout GraphicsContext, size: CGSize, paused: Bool) {
        let scale = size.height / FlappyEngine.worldHeight
        let width = size.width / scale

        context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.black))
        context.scaleBy(x: scale, y: scale)

        for pipe in engine.pipes {
            drawPipe(pipe, in: &context)
        }
        drawGround(engine, in: &context, width: width)
        drawBird(engine, in: &context)
        drawHUD(engine, in: &context, width: width)
        drawOverlay(engine, paused: paused, in: &context, width: width)
    }

    private static func drawPipe(_ pipe: FlappyPipe, in context: inout GraphicsContext) {
        let rects = FlappyEngine.rects(for: pipe)
        let cap = FlappyEngine.pipeCapHeight
        let overhang = FlappyEngine.pipeCapOverhang

        var bodies = Path()
        bodies.addRect(rects.top)
        bodies.addRect(rects.bottom)
        context.fill(bodies, with: .color(pipeBody))

        var shade = Path()
        for rect in [rects.top, rects.bottom] {
            shade.addRect(CGRect(x: rect.maxX - 4, y: rect.minY, width: 4, height: rect.height))
        }
        context.fill(shade, with: .color(pipeShade))

        var highlight = Path()
        for rect in [rects.top, rects.bottom] {
            highlight.addRect(CGRect(x: rect.minX + 3, y: rect.minY, width: 2, height: rect.height))
        }
        context.fill(highlight, with: .color(pipeHighlight))

        var caps = Path()
        caps.addRoundedRect(
            in: CGRect(x: rects.top.minX - overhang, y: rects.top.maxY - cap, width: rects.top.width + overhang * 2, height: cap),
            cornerSize: CGSize(width: 2, height: 2)
        )
        caps.addRoundedRect(
            in: CGRect(x: rects.bottom.minX - overhang, y: rects.bottom.minY, width: rects.bottom.width + overhang * 2, height: cap),
            cornerSize: CGSize(width: 2, height: 2)
        )
        context.fill(caps, with: .color(pipeBody))
        context.stroke(caps, with: .color(pipeShade), lineWidth: 1)
    }

    private static func drawGround(_ engine: FlappyEngine, in context: inout GraphicsContext, width: Double) {
        let top = FlappyEngine.floorY
        context.fill(Path(CGRect(x: 0, y: top, width: width, height: FlappyEngine.groundHeight)), with: .color(groundFill))
        context.fill(Path(CGRect(x: 0, y: top, width: width, height: 1)), with: .color(groundEdge))

        var stripes = Path()
        let spacing = 16.0
        var x = -engine.scroll.truncatingRemainder(dividingBy: spacing)
        while x < width {
            stripes.addRect(CGRect(x: x, y: top + 5, width: 6, height: 1.5))
            x += spacing
        }
        context.fill(stripes, with: .color(groundStripe))
    }

    private static func drawBird(_ engine: FlappyEngine, in context: inout GraphicsContext) {
        let size = FlappyEngine.birdSize
        let tilt = engine.phase == .ready ? 0 : min(max(engine.velocity / 300, -0.5), 0.9)
        let wingAngle: Double
        if engine.phase == .ready {
            wingAngle = sin(engine.elapsed * 14) * 0.5
        } else {
            wingAngle = engine.velocity < 0 ? -0.6 : 0.35
        }

        var bird = context
        bird.translateBy(x: engine.birdX, y: engine.birdY)
        bird.rotate(by: .radians(tilt))

        bird.fill(Path(ellipseIn: CGRect(x: -size.width / 2, y: -size.height / 2, width: size.width, height: size.height)), with: .color(birdBody))

        var wing = bird
        wing.translateBy(x: -3, y: 1)
        wing.rotate(by: .radians(wingAngle))
        wing.fill(Path(ellipseIn: CGRect(x: -4.5, y: -2.5, width: 9, height: 5)), with: .color(birdWing))

        var beak = Path()
        beak.move(to: CGPoint(x: size.width / 2 - 2, y: -2))
        beak.addLine(to: CGPoint(x: size.width / 2 + 4, y: 1))
        beak.addLine(to: CGPoint(x: size.width / 2 - 2, y: 3))
        beak.closeSubpath()
        bird.fill(beak, with: .color(birdBeak))

        bird.fill(Path(ellipseIn: CGRect(x: 2, y: -4, width: 4, height: 4)), with: .color(.white))
        bird.fill(Path(ellipseIn: CGRect(x: 3.5, y: -2.5, width: 2, height: 2)), with: .color(.black))
    }

    private static func drawHUD(_ engine: FlappyEngine, in context: inout GraphicsContext, width: Double) {
        let font = Font.system(size: 11, weight: .semibold, design: .monospaced)
        let score = context.resolve(Text("\(engine.score)").font(.system(size: 16, weight: .bold, design: .monospaced)).foregroundStyle(.white))
        context.draw(score, at: CGPoint(x: width / 2, y: 6), anchor: .top)
        let best = context.resolve(Text("BEST \(engine.best)").font(font).foregroundStyle(.white.opacity(0.6)))
        context.draw(best, at: CGPoint(x: width - 8, y: 8), anchor: .topTrailing)
    }

    private static func drawOverlay(_ engine: FlappyEngine, paused: Bool, in context: inout GraphicsContext, width: Double) {
        let message: String?
        let sub: String?
        if paused {
            message = "Paused"
            sub = "Press space to resume"
        } else {
            switch engine.phase {
            case .ready:
                message = nil
                sub = "Press space"
            case .running:
                message = nil
                sub = nil
            case .over:
                message = engine.newBest ? "GAME OVER  -  New best" : "GAME OVER"
                sub = "Press space or return to restart"
            }
        }
        let center = CGPoint(x: width / 2, y: 62)
        if let message {
            let text = context.resolve(Text(message).font(.system(size: 13, weight: .bold, design: .monospaced)).foregroundStyle(.white))
            context.draw(text, at: center, anchor: .center)
        }
        if let sub {
            let text = context.resolve(Text(sub).font(.system(size: 10, weight: .medium, design: .monospaced)).foregroundStyle(.white.opacity(0.7)))
            context.draw(text, at: CGPoint(x: center.x, y: message == nil ? center.y : center.y + 14), anchor: .center)
        }
    }
}
