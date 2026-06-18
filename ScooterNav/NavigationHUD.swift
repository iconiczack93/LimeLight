import SwiftUI
import MapKit

struct NavigationHUD: View {
    let step: MKRoute.Step?
    let distance: Double // meters

    private var distanceText: String {
        if distance < 1000 {
            return "\(Int((distance / 10).rounded() * 10))m"
        }
        return String(format: "%.1f mi", distance / 1609.34)
    }

    private var cardColor: Color {
        if distance < 50  { return Color(red: 0.85, green: 0.15, blue: 0.15) }
        if distance < 150 { return Color(red: 0.85, green: 0.70, blue: 0.0) }
        return Color(white: 0.12)
    }

    private var arrowIcon: String {
        let inst = step?.instructions.lowercased() ?? ""
        if inst.contains("u-turn") || inst.contains("uturn") { return "arrow.uturn.left" }
        if inst.contains("turn left") || inst.contains("left turn") { return "arrow.turn.up.left" }
        if inst.contains("turn right") || inst.contains("right turn") { return "arrow.turn.up.right" }
        if inst.contains("left")  { return "arrow.up.left" }   // bear/keep/slight left
        if inst.contains("right") { return "arrow.up.right" }  // bear/keep/slight right
        if inst.contains("exit")  { return "arrow.up.right" }
        return "arrow.up"
    }

    var body: some View {
        HStack(spacing: 16) {
            Image(systemName: arrowIcon)
                .font(.system(size: 60, weight: .bold))
                .foregroundColor(.white)
                .frame(width: 72)

            VStack(alignment: .leading, spacing: 4) {
                Text(distanceText)
                    .font(.system(size: 52, weight: .bold, design: .rounded))
                    .foregroundColor(.white)
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)

                if let inst = step?.instructions, !inst.isEmpty {
                    Text(inst)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(.white.opacity(0.85))
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
        .background(cardColor)
        .cornerRadius(18)
        .padding(.horizontal, 12)
        .animation(.easeInOut(duration: 0.25), value: distance < 150)
        .animation(.easeInOut(duration: 0.25), value: distance < 50)
    }
}
