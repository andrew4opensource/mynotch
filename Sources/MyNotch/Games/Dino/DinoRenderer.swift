import SwiftUI

enum DinoRenderer {
    private static let standing: [String] = [
        "..........########..",
        ".........##.########",
        ".........###########",
        ".........###########",
        ".........###########",
        ".........########...",
        ".........#####......",
        ".........########...",
        "#.......#####.......",
        "#......######.......",
        "#.....#########.....",
        "##...##########.#...",
        "###.############....",
        "###############.....",
        ".##############.....",
        "..############......",
        "...##########.......",
        "....#########.......",
        ".....#####..###.....",
        ".....####....##.....",
        ".....###.....#......",
        ".....##......###....",
    ]

    private static let standingAlt: [String] = Array(standing.prefix(18)) + [
        ".....###..#####.....",
        ".....###..##........",
        ".....###..#.........",
        ".....###..###.......",
    ]

    private static let ducking: [String] = [
        "................########..",
        "................##.#######",
        "................#########.",
        "................########..",
        "#...............#####.....",
        "##.....##########........",
        "####..############.......",
        ".##################......",
        "..################.......",
        "...##############........",
        "....############..........",
        ".....####..#####..........",
        ".....###...##.............",
        ".....##....###............",
    ].map { $0.padding(toLength: 26, withPad: ".", startingAt: 0) }

    static func draw(_ engine: DinoEngine, in context: inout GraphicsContext, size: CGSize, paused: Bool) {
        let scale = size.height / DinoEngine.worldHeight
        let night = engine.nightAmount
        let bg = Color(white: 0.94 * (1 - night))
        let fg = Color(white: 0.94 * night + 0.1 * (1 - night))
        let dim = fg.opacity(0.35)

        context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(bg))
        context.scaleBy(x: scale, y: scale)

        drawClouds(engine, in: &context, color: dim)
        drawGround(engine, in: &context, color: fg)
        for obstacle in engine.obstacles {
            drawObstacle(obstacle, time: engine.elapsed, in: &context, color: fg)
        }
        drawDino(engine, in: &context, color: fg, bg: bg)
        drawHUD(engine, in: &context, color: fg, width: size.width / scale)
        drawOverlay(engine, paused: paused, in: &context, color: fg, width: size.width / scale)
    }

    private static func drawSprite(_ rows: [String], at origin: CGPoint, cell: CGFloat, in context: inout GraphicsContext, color: Color) {
        var path = Path()
        for (rowIndex, row) in rows.enumerated() {
            var runStart: Int?
            let chars = Array(row)
            for column in 0...chars.count {
                let filled = column < chars.count && chars[column] == "#"
                if filled, runStart == nil { runStart = column }
                if !filled, let start = runStart {
                    path.addRect(CGRect(
                        x: origin.x + CGFloat(start) * cell,
                        y: origin.y + CGFloat(rowIndex) * cell,
                        width: CGFloat(column - start) * cell,
                        height: cell
                    ))
                    runStart = nil
                }
            }
        }
        context.fill(path, with: .color(color))
    }

    private static func drawDino(_ engine: DinoEngine, in context: inout GraphicsContext, color: Color, bg: Color) {
        let rect = engine.dinoRect
        let sprite: [String]
        if engine.isDucking {
            sprite = ducking
        } else if engine.isAirborne || engine.phase != .running {
            sprite = standing
        } else {
            sprite = Int(engine.scroll / 14) % 2 == 0 ? standing : standingAlt
        }
        drawSprite(sprite, at: rect.origin, cell: 2, in: &context, color: color)
        if engine.phase == .over {
            let eye = engine.isDucking ? CGPoint(x: rect.minX + 36, y: rect.minY + 2) : CGPoint(x: rect.minX + 22, y: rect.minY + 2)
            context.fill(Path(CGRect(x: eye.x, y: eye.y, width: 2, height: 2)), with: .color(bg))
        }
    }

    private static func drawGround(_ engine: DinoEngine, in context: inout GraphicsContext, color: Color) {
        let y = DinoEngine.groundY + 4
        let width = engine.worldWidth
        context.fill(Path(CGRect(x: 0, y: y, width: width, height: 1.5)), with: .color(color))

        var bumps = Path()
        let spacing = 23.0
        let first = Int((engine.scroll / spacing).rounded(.down))
        let count = Int(width / spacing) + 2
        for i in first..<(first + count) {
            let hash = Int((UInt64(i) &* 2654435761) >> 4 & 0xFF)
            let x = Double(i) * spacing - engine.scroll + Double(hash % 11)
            let drop = Double(hash % 3) * 3 + 4
            let length = Double(2 + hash % 5)
            switch hash % 4 {
            case 0: bumps.addRect(CGRect(x: x, y: y + drop, width: length * 2, height: 1))
            case 1: bumps.addRect(CGRect(x: x, y: y + drop + 2, width: length, height: 1))
            default: break
            }
        }
        context.fill(bumps, with: .color(color.opacity(0.6)))
    }

    private static func drawClouds(_ engine: DinoEngine, in context: inout GraphicsContext, color: Color) {
        for cloud in engine.clouds {
            let s = cloud.scale
            var path = Path()
            path.addRoundedRect(in: CGRect(x: cloud.x, y: cloud.y + 8 * s, width: 40 * s, height: 8 * s), cornerSize: CGSize(width: 4 * s, height: 4 * s))
            path.addRoundedRect(in: CGRect(x: cloud.x + 10 * s, y: cloud.y + 2 * s, width: 16 * s, height: 10 * s), cornerSize: CGSize(width: 5 * s, height: 5 * s))
            path.addRoundedRect(in: CGRect(x: cloud.x + 22 * s, y: cloud.y + 5 * s, width: 12 * s, height: 8 * s), cornerSize: CGSize(width: 4 * s, height: 4 * s))
            context.fill(path, with: .color(color))
        }
    }

    private static func drawObstacle(_ obstacle: DinoObstacle, time: Double, in context: inout GraphicsContext, color: Color) {
        let top = DinoEngine.groundY - obstacle.bottom - obstacle.height
        switch obstacle.kind {
        case let .cactus(count, large):
            let unit = large ? 22.0 : 16.0
            for index in 0..<count {
                drawCactus(
                    at: CGPoint(x: obstacle.x + Double(index) * (unit + 2), y: top),
                    width: unit,
                    height: obstacle.height,
                    in: &context,
                    color: color
                )
            }
        case .pterodactyl:
            drawPterodactyl(at: CGPoint(x: obstacle.x, y: top), flapUp: Int(time * 7) % 2 == 0, in: &context, color: color)
        }
    }

    private static func drawCactus(at origin: CGPoint, width: Double, height: Double, in context: inout GraphicsContext, color: Color) {
        let trunk = (width * 0.42).rounded()
        let trunkX = origin.x + ((width - trunk) / 2).rounded()
        let arm = (trunk * 0.7).rounded()
        var path = Path()
        path.addRoundedRect(in: CGRect(x: trunkX, y: origin.y, width: trunk, height: height), cornerSize: CGSize(width: trunk / 2, height: trunk / 2))
        let armY = origin.y + height * 0.34
        let armHeight = height * 0.3
        path.addRect(CGRect(x: origin.x, y: armY + armHeight - arm, width: trunkX - origin.x + 1, height: arm))
        path.addRoundedRect(in: CGRect(x: origin.x, y: armY, width: arm, height: armHeight), cornerSize: CGSize(width: arm / 2, height: arm / 2))
        let rightX = trunkX + trunk - 1
        let rightEnd = origin.x + width
        let armY2 = origin.y + height * 0.22
        path.addRect(CGRect(x: rightX, y: armY2 + armHeight - arm, width: rightEnd - rightX, height: arm))
        path.addRoundedRect(in: CGRect(x: rightEnd - arm, y: armY2, width: arm, height: armHeight), cornerSize: CGSize(width: arm / 2, height: arm / 2))
        context.fill(path, with: .color(color))
    }

    private static func drawPterodactyl(at origin: CGPoint, flapUp: Bool, in context: inout GraphicsContext, color: Color) {
        var path = Path()
        path.addRect(CGRect(x: origin.x + 10, y: origin.y + 12, width: 26, height: 8))
        path.addRect(CGRect(x: origin.x + 4, y: origin.y + 10, width: 12, height: 6))
        path.addRect(CGRect(x: origin.x, y: origin.y + 12, width: 8, height: 2))
        path.addRect(CGRect(x: origin.x + 30, y: origin.y + 14, width: 10, height: 3))
        path.addRect(CGRect(x: origin.x + 14, y: origin.y + 20, width: 14, height: 3))
        var wing = Path()
        if flapUp {
            wing.move(to: CGPoint(x: origin.x + 14, y: origin.y + 12))
            wing.addLine(to: CGPoint(x: origin.x + 26, y: origin.y))
            wing.addLine(to: CGPoint(x: origin.x + 32, y: origin.y))
            wing.addLine(to: CGPoint(x: origin.x + 28, y: origin.y + 12))
        } else {
            wing.move(to: CGPoint(x: origin.x + 14, y: origin.y + 20))
            wing.addLine(to: CGPoint(x: origin.x + 24, y: origin.y + 28))
            wing.addLine(to: CGPoint(x: origin.x + 31, y: origin.y + 28))
            wing.addLine(to: CGPoint(x: origin.x + 28, y: origin.y + 20))
        }
        wing.closeSubpath()
        context.fill(path, with: .color(color))
        context.fill(wing, with: .color(color))
    }

    private static func drawHUD(_ engine: DinoEngine, in context: inout GraphicsContext, color: Color, width: Double) {
        let score = String(format: "%05d", engine.displayScore)
        let best = String(format: "%05d", engine.best)
        let font = Font.system(size: 11, weight: .semibold, design: .monospaced)
        let current = context.resolve(Text(score).font(font).foregroundStyle(color))
        let hi = context.resolve(Text("HI \(best)").font(font).foregroundStyle(color.opacity(0.6)))
        context.draw(current, at: CGPoint(x: width - 10, y: 8), anchor: .topTrailing)
        context.draw(hi, at: CGPoint(x: width - 10 - current.measure(in: CGSize(width: 200, height: 40)).width - 14, y: 8), anchor: .topTrailing)
    }

    private static func drawOverlay(_ engine: DinoEngine, paused: Bool, in context: inout GraphicsContext, color: Color, width: Double) {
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
        let center = CGPoint(x: width / 2, y: 52)
        if let message {
            let text = context.resolve(Text(message).font(.system(size: 15, weight: .bold, design: .monospaced)).foregroundStyle(color))
            context.draw(text, at: center, anchor: .center)
        }
        if let sub {
            let text = context.resolve(Text(sub).font(.system(size: 11, weight: .medium, design: .monospaced)).foregroundStyle(color.opacity(0.7)))
            context.draw(text, at: CGPoint(x: center.x, y: message == nil ? 68 : 74), anchor: .center)
        }
    }
}
