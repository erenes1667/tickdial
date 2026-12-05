// The app icon: the day ring with a few meetings on it and the wait burning down.
// Drawn in code; Resources/AppIcon.icns is made from it by scripts/make-icon.sh.
import SwiftUI

struct IconArt: View {
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 186, style: .continuous)
        ZStack {
            shape.fill(RadialGradient(colors: [Color(RGBA(hex: 0x1D548F)), Color(RGBA(hex: 0x0C1A38)), Color(RGBA(hex: 0x090B0E))],
                                      center: UnitPoint(x: 0.5, y: 0.52), startRadius: 0, endRadius: 560))
            Canvas { context, size in
                let centre = CGPoint(x: size.width / 2, y: size.height / 2 + 8)
                func arc(_ radius: CGFloat, _ from: Double, _ to: Double) -> Path {
                    var path = Path()
                    path.addArc(center: centre, radius: radius, startAngle: .degrees(from), endAngle: .degrees(to), clockwise: false)
                    return path
                }
                let band = StrokeStyle(lineWidth: 92, lineCap: .butt)
                let blue = Color(RGBA(hex: 0x7CCBFF))
                context.stroke(arc(264, 120, 420), with: .color(.white.opacity(0.13)), style: band)
                context.stroke(arc(264, 150, 188), with: .color(.white.opacity(0.42)), style: band)   // earlier
                context.stroke(arc(264, 300, 352), with: .color(blue), style: band)                  // next
                context.stroke(arc(264, 372, 396), with: .color(.white.opacity(0.7)), style: band)   // later
                context.stroke(arc(186, 252, 300), with: .color(blue), style: StrokeStyle(lineWidth: 24, lineCap: .butt))
                // now
                let angle = 252.0 * .pi / 180
                func at(_ radius: CGFloat) -> CGPoint {
                    CGPoint(x: centre.x + radius * cos(angle), y: centre.y + radius * sin(angle))
                }
                var needle = Path()
                needle.move(to: at(186))
                needle.addLine(to: at(326))
                context.stroke(needle, with: .color(.white), style: StrokeStyle(lineWidth: 22, lineCap: .round))
                context.fill(Path(ellipseIn: CGRect(x: at(330).x - 30, y: at(330).y - 30, width: 60, height: 60)), with: .color(.white))
            }
            shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.35), .white.opacity(0.04)],
                                              startPoint: .top, endPoint: .bottom), lineWidth: 3)
        }
        // The macOS icon grid: an 824 point body on a 1024 canvas, with its drop shadow.
        .frame(width: 824, height: 824)
        .clipShape(shape)
        .shadow(color: .black.opacity(0.3), radius: 20, y: 12)
        .frame(width: 1024, height: 1024)
    }
}
