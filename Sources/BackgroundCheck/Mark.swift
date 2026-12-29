import AppKit
import SwiftUI

/// The app's mark: a ring with an opening, like a power symbol, and a check that leaves through it.
/// When something needs a look, the check gives way to an exclamation mark.
struct Mark: Shape {
    var alert = false

    func path(in rect: CGRect) -> Path {
        let side = min(rect.width, rect.height)
        let origin = CGPoint(x: rect.midX - side / 2, y: rect.midY - side / 2)
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: origin.x + x * side, y: origin.y + y * side) }
        let stroke = StrokeStyle(lineWidth: side * 0.105, lineCap: .round, lineJoin: .round)

        var line = Path()
        if alert {
            line.addArc(center: point(0.5, 0.5), radius: side * 0.4475, startAngle: .degrees(0), endAngle: .degrees(360), clockwise: false)
            line.closeSubpath()
            line.move(to: point(0.5, 0.27))
            line.addLine(to: point(0.5, 0.53))
        } else {
            line.addArc(center: point(0.5, 0.5), radius: side * 0.4475, startAngle: .degrees(-8), endAngle: .degrees(-72), clockwise: false)
            line.move(to: point(0.30, 0.50))
            line.addLine(to: point(0.46, 0.66))
            line.addLine(to: point(0.86, 0.19))
        }
        var shape = line.strokedPath(stroke)
        if alert {
            let dot = side * 0.13
            shape.addEllipse(in: CGRect(origin: point(0.5 - 0.065, 0.645), size: CGSize(width: dot, height: dot)))
        }
        return shape
    }

    /// Sized to match the other icons in the menu bar, which fill about 17 of its points.
    @MainActor static func menuBarImage(alert: Bool) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.addPath(Mark(alert: alert).path(in: rect.insetBy(dx: 0.5, dy: 0.5)).cgPath)
            context.setFillColor(.black)
            context.fillPath()
            return true
        }
        image.isTemplate = true
        return image
    }
}

struct AppIcon: View {
    enum Look: String, CaseIterable { case green, graphite, light }
    var look = Look.green

    private var background: [Color] {
        switch look {
        case .green: return [Color(red: 0.16, green: 0.74, blue: 0.50), Color(red: 0.03, green: 0.47, blue: 0.38)]
        case .graphite: return [Color(red: 0.27, green: 0.30, blue: 0.34), Color(red: 0.10, green: 0.11, blue: 0.14)]
        case .light: return [.white, Color(red: 0.90, green: 0.92, blue: 0.94)]
        }
    }
    private var mark: [Color] {
        switch look {
        case .green: return [.white, Color(red: 0.88, green: 0.98, blue: 0.93)]
        case .graphite: return [Color(red: 0.45, green: 0.95, blue: 0.68), Color(red: 0.16, green: 0.78, blue: 0.52)]
        case .light: return [Color(red: 0.12, green: 0.70, blue: 0.47), Color(red: 0.03, green: 0.47, blue: 0.38)]
        }
    }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 185, style: .continuous)
                .fill(LinearGradient(colors: background, startPoint: .top, endPoint: .bottom))
                .overlay(RoundedRectangle(cornerRadius: 185, style: .continuous)
                    .strokeBorder(LinearGradient(colors: [.white.opacity(0.35), .clear], startPoint: .top, endPoint: .center), lineWidth: 5))
                .padding(100)
                .shadow(color: .black.opacity(0.28), radius: 18, y: 12)
            Mark()
                .fill(LinearGradient(colors: mark, startPoint: .top, endPoint: .bottom))
                .frame(width: 490, height: 490)
                .shadow(color: .black.opacity(look == .light ? 0.10 : 0.22), radius: 12, y: 8)
        }
    }
}
