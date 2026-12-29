import AppKit
import SwiftUI

/// The app's mark: a shield with four tiles, one of them turned: something here is not like the rest.
/// When there is something to review, a dot appears in its upper corner.
struct Mark: Shape {
    var alert = false
    var menuBar = false

    /// The outlines are drawn on this grid and scaled to where they are used.
    private static let grid = CGSize(width: 413, height: 488)

    static let shield: CGPath = {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 220, y: 7))
        path.addCurve(to: CGPoint(x: 381, y: 79), control1: CGPoint(x: 264, y: 45), control2: CGPoint(x: 322, y: 70))
        path.addCurve(to: CGPoint(x: 413, y: 116), control1: CGPoint(x: 400, y: 82), control2: CGPoint(x: 413, y: 96))
        path.addLine(to: CGPoint(x: 413, y: 160))
        path.addCurve(to: CGPoint(x: 220, y: 483), control1: CGPoint(x: 413, y: 306), control2: CGPoint(x: 330, y: 425))
        path.addQuadCurve(to: CGPoint(x: 193, y: 483), control: CGPoint(x: 206.5, y: 492))
        path.addCurve(to: CGPoint(x: 0, y: 160), control1: CGPoint(x: 83, y: 425), control2: CGPoint(x: 0, y: 306))
        path.addLine(to: CGPoint(x: 0, y: 116))
        path.addCurve(to: CGPoint(x: 32, y: 79), control1: CGPoint(x: 0, y: 96), control2: CGPoint(x: 13, y: 82))
        path.addCurve(to: CGPoint(x: 193, y: 7), control1: CGPoint(x: 91, y: 70), control2: CGPoint(x: 149, y: 45))
        path.addQuadCurve(to: CGPoint(x: 220, y: 7), control: CGPoint(x: 206.5, y: -5))
        path.closeSubpath()
        return path
    }()

    static let tiles = tileGrid(from: CGPoint(x: 98, y: 114), side: 96, gap: 25, radius: 24, turnedSide: 90, turnedRadius: 22)

    /// In the menu bar a tile is six pixels wide. Sharp corners and edges on whole pixels keep the turned one from looking round.
    private static let menuBarTiles = tileGrid(from: CGPoint(x: 99, y: 137), side: 92, gap: 31, radius: 12, turnedSide: 86, turnedRadius: 4)

    private static func tileGrid(from origin: CGPoint, side: CGFloat, gap: CGFloat, radius: CGFloat, turnedSide: CGFloat, turnedRadius: CGFloat) -> CGPath {
        let path = CGMutablePath(), step = side + gap
        for (column, row) in [(0, 0), (1, 0), (0, 1)] as [(CGFloat, CGFloat)] {
            path.addRoundedRect(in: CGRect(x: origin.x + column * step, y: origin.y + row * step, width: side, height: side),
                                cornerWidth: radius, cornerHeight: radius)
        }
        let turned = CGAffineTransform(translationX: origin.x + step + side / 2, y: origin.y + step + side / 2).rotated(by: .pi / 4)
        path.addRoundedRect(in: CGRect(x: -turnedSide / 2, y: -turnedSide / 2, width: turnedSide, height: turnedSide),
                            cornerWidth: turnedRadius, cornerHeight: turnedRadius, transform: turned)
        return path
    }

    func path(in rect: CGRect) -> Path {
        var shape = Self.shield.subtracting(menuBar ? Self.menuBarTiles : Self.tiles)
        if alert {
            func dot(_ radius: CGFloat) -> CGPath {
                CGPath(ellipseIn: CGRect(x: 400 - radius, y: 26 - radius, width: radius * 2, height: radius * 2), transform: nil)
            }
            shape = shape.subtracting(dot(107)).union(dot(68))
        }
        return Self.fit(shape, in: rect)
    }

    static func fit(_ path: CGPath, in rect: CGRect) -> Path {
        let scale = min(rect.width / grid.width, rect.height / grid.height)
        return Path(path).applying(CGAffineTransform(translationX: rect.midX - grid.width * scale / 2, y: rect.midY - grid.height * scale / 2)
            .scaledBy(x: scale, y: scale))
    }

    /// Sized to match the other icons in the menu bar. The shield stays put when the dot appears.
    @MainActor static func menuBarImage(alert: Bool) -> NSImage {
        let image = NSImage(size: NSSize(width: 17, height: 18), flipped: true) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.addPath(Mark(alert: alert, menuBar: true).path(in: CGRect(x: 0.75, y: 1.5, width: 13.5, height: 16)).cgPath)
            context.setFillColor(.black)
            context.fillPath()
            return true
        }
        image.isTemplate = true
        return image
    }
}

struct AppIcon: View {
    private struct Shield: Shape {
        func path(in rect: CGRect) -> Path { Mark.fit(Mark.shield, in: rect) }
    }

    private struct Tiles: Shape {
        func path(in rect: CGRect) -> Path { Mark.fit(Mark.tiles, in: rect) }
    }

    var body: some View {
        let tile = RoundedRectangle(cornerRadius: 185, style: .continuous)
        ZStack {
            tile
                .fill(LinearGradient(colors: [Color(red: 0.89, green: 0.96, blue: 1.0), Color(red: 0.70, green: 0.86, blue: 1.0),
                                              Color(red: 0.49, green: 0.73, blue: 1.0)], startPoint: .top, endPoint: .bottom))
                .overlay(tile.strokeBorder(LinearGradient(colors: [.white.opacity(0.9), .white.opacity(0.15)], startPoint: .top, endPoint: .bottom), lineWidth: 5))
                .padding(100)
                .shadow(color: .black.opacity(0.28), radius: 18, y: 12)
            ZStack {
                Shield()
                    .fill(LinearGradient(colors: [Color(red: 0.36, green: 0.84, blue: 0.98), Color(red: 0.13, green: 0.66, blue: 1.0),
                                                  Color(red: 0.0, green: 0.38, blue: 1.0)], startPoint: .top, endPoint: .bottom))
                    .shadow(color: Color(red: 0.0, green: 0.30, blue: 0.85).opacity(0.35), radius: 16, y: 12)
                Tiles().fill(Color(red: 0.0, green: 0.09, blue: 0.50))
            }
            .frame(width: 607, height: 717)
        }
    }
}
