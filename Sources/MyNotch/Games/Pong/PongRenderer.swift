import SwiftUI

enum PongRenderer {
    static func draw(_ engine: PongEngine, in context: inout GraphicsContext, size: CGSize) {
        let scale = size.height / PongEngine.worldHeight
        let width = size.width / scale
        let height = PongEngine.worldHeight

        context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.black))
        context.scaleBy(x: scale, y: scale)

        drawCenterLine(width: width, height: height, in: &context)
        drawScores(engine, width: width, height: height, in: &context)
        drawPaddle(x: engine.paddleLeft(.player), y: engine.playerY, in: &context)
        drawPaddle(x: engine.paddleLeft(.cpu), y: engine.cpuY, in: &context)
        drawBall(engine.ball, in: &context)
        drawOverlay(engine, width: width, height: height, in: &context)
        drawStatus(engine, width: width, height: height, in: &context)
    }

    private static func drawCenterLine(width: Double, height: Double, in context: inout GraphicsContext) {
        var path = Path()
        for y in stride(from: 0.0, to: height, by: 12) {
            path.addRect(CGRect(x: width / 2 - 1, y: y + 2, width: 2, height: 7))
        }
        context.fill(path, with: .color(.white.opacity(0.3)))
    }

    private static func drawScores(_ engine: PongEngine, width: Double, height: Double, in context: inout GraphicsContext) {
        let font = Font.system(size: 76, weight: .semibold, design: .monospaced)
        let color = Color.white.opacity(0.16)
        let player = context.resolve(Text("\(engine.playerScore)").font(font).foregroundStyle(color))
        let cpu = context.resolve(Text("\(engine.cpuScore)").font(font).foregroundStyle(color))
        context.draw(player, at: CGPoint(x: width * 0.25, y: height / 2), anchor: .center)
        context.draw(cpu, at: CGPoint(x: width * 0.75, y: height / 2), anchor: .center)
    }

    private static func drawPaddle(x: Double, y: Double, in context: inout GraphicsContext) {
        let rect = CGRect(x: x, y: y - PongEngine.paddleHeight / 2, width: PongEngine.paddleWidth, height: PongEngine.paddleHeight)
        context.fill(Path(roundedRect: rect, cornerRadius: 3), with: .color(.white))
    }

    private static func drawBall(_ ball: PongBall, in context: inout GraphicsContext) {
        let half = PongEngine.ballHalf
        context.fill(Path(CGRect(x: ball.x - half, y: ball.y - half, width: half * 2, height: half * 2)), with: .color(.white))
    }

    private static func drawOverlay(_ engine: PongEngine, width: Double, height: Double, in context: inout GraphicsContext) {
        let message: String?
        let sub: String?
        switch engine.phase {
        case .ready:
            message = "Space to serve"
            sub = nil
        case .playing:
            message = nil
            sub = nil
        case .paused:
            message = "Paused"
            sub = "Space to resume"
        case .matchOver:
            message = engine.matchWinner == .player ? "You win the match" : "CPU wins the match"
            sub = "Return to play again"
        }
        let center = CGPoint(x: width / 2, y: height / 2)
        if let message {
            drawLabel(message, size: 13, weight: .bold, opacity: 1, at: CGPoint(x: center.x, y: center.y - 6), in: &context)
        }
        if let sub {
            drawLabel(sub, size: 10, weight: .medium, opacity: 0.7, at: CGPoint(x: center.x, y: center.y + 13), in: &context)
        }
    }

    private static func drawStatus(_ engine: PongEngine, width: Double, height: Double, in context: inout GraphicsContext) {
        let text = "Wins \(engine.wins)    Streak \(engine.winStreak)    Best \(engine.bestStreak)"
        drawLabel(text, size: 9, weight: .medium, opacity: 0.45, at: CGPoint(x: width / 2, y: height - 9), in: &context)
    }

    private static func drawLabel(
        _ string: String,
        size: CGFloat,
        weight: Font.Weight,
        opacity: Double,
        at point: CGPoint,
        in context: inout GraphicsContext
    ) {
        let text = context.resolve(
            Text(string).font(.system(size: size, weight: weight, design: .monospaced)).foregroundStyle(.white.opacity(opacity))
        )
        let measured = text.measure(in: CGSize(width: 400, height: 60))
        let padding: CGFloat = 6
        let box = CGRect(
            x: point.x - measured.width / 2 - padding,
            y: point.y - measured.height / 2 - 3,
            width: measured.width + padding * 2,
            height: measured.height + 6
        )
        context.fill(Path(roundedRect: box, cornerRadius: 4), with: .color(.black))
        context.draw(text, at: point, anchor: .center)
    }
}
