import Stage
import SwiftUI

/// A room at night with a lamp on a table. It is the first thing people see the app switch on, and then the first thing they switch on with it, so nothing real can go wrong.
struct RoomView: View {
    /// How bright the lamp is, 0 to 1.
    var glow: Double, color: Color

    init(glow: Double, color: Color) { (self.glow, self.color) = (glow, color) }
    init(isOn: Bool, light: Practice.Light = .amber, brightness: Double = 60) { self.init(glow: Self.glow(isOn, brightness), color: light.color) }

    static func glow(_ isOn: Bool, _ brightness: Double = 60) -> Double { isOn ? 0.25 + 0.75 * brightness / 100 : 0 }

    /// Where the table begins, and where the lamp stands, as shares of the room.
    static let table = 0.80, lamp = 0.30

    var body: some View {
        GeometryReader { room in
            let size = room.size, middle = size.width * Self.lamp, edge = size.height * Self.table
            ZStack(alignment: .topLeading) {
                LinearGradient(colors: [Color(red: 0.115, green: 0.145, blue: 0.205), Color(red: 0.075, green: 0.095, blue: 0.140)], startPoint: .top, endPoint: .bottom)
                // Light on the wall, wide and soft, with a brighter heart around the shade.
                RadialGradient(colors: [color.opacity(0.78), color.opacity(0.36), color.opacity(0.13), color.opacity(0.03)], center: UnitPoint(x: Self.lamp, y: 0.50), startRadius: 10, endRadius: size.width * 0.86).opacity(glow)
                // The table.
                Rectangle()
                    .fill(LinearGradient(colors: [Color(red: 0.165, green: 0.150, blue: 0.165), Color(red: 0.085, green: 0.080, blue: 0.100)], startPoint: .top, endPoint: .bottom))
                    .overlay { EllipticalGradient(stops: Self.fading(color, from: 0.85), center: UnitPoint(x: Self.lamp, y: 0.05), startRadiusFraction: 0, endRadiusFraction: 0.72).opacity(glow) }
                    .overlay(alignment: .top) { Rectangle().fill(LinearGradient(colors: [.white.opacity(0.10), color.opacity(0.7 * glow + 0.05), .white.opacity(0.04)], startPoint: .leading, endPoint: .trailing)).frame(height: 1) }
                    .frame(height: size.height - edge)
                    .offset(y: edge)
                Lamp(glow: glow, color: color).position(x: middle, y: edge - Lamp.size.height / 2 + 10)
            }
        }
        .clipped()
        .accessibilityHidden(true)
    }
}

extension RoomView {
    /// Light that gets weaker without an edge anywhere.
    static func fading(_ color: Color, from strength: Double) -> [Gradient.Stop] { stride(from: 0.0, through: 1, by: 0.1).map { .init(color: color.opacity(strength * pow(1 - $0, 2.4)), location: $0) } }
}

/// A round shade on a thin stem. It is drawn, so its light can have any color and brightness.
private struct Lamp: View {
    let glow: Double, color: Color
    static let size = CGSize(width: 150, height: 196)

    var body: some View {
        let metal = LinearGradient(colors: [Color(white: 0.30), Color(white: 0.62), Color(white: 0.36)], startPoint: .leading, endPoint: .trailing)
        let shade = UnevenRoundedRectangle(topLeadingRadius: 75, bottomLeadingRadius: 13, bottomTrailingRadius: 13, topTrailingRadius: 75, style: .circular)
        ZStack(alignment: .top) {
            Rectangle().fill(metal).frame(width: 7, height: 104).offset(y: 80)
            EllipticalGradient(colors: [.black.opacity(0.55), .clear], center: .center, startRadiusFraction: 0, endRadiusFraction: 0.5).frame(width: 132, height: 26).offset(y: 176)
            Capsule().fill(metal).frame(width: 82, height: 10).offset(y: 181)
            // What falls out below the shade.
            EllipticalGradient(colors: [color.mix(with: .white, by: 0.4).opacity(0.95), color.opacity(0.45), .clear], center: .center, startRadiusFraction: 0, endRadiusFraction: 0.5)
                .frame(width: 190, height: 96).offset(y: 36).opacity(glow)
            shade
                .fill(LinearGradient(colors: [Color(red: 0.33, green: 0.37, blue: 0.45), Color(red: 0.23, green: 0.27, blue: 0.34)], startPoint: .top, endPoint: .bottom))
                .overlay { shade.fill(LinearGradient(colors: [color, color.mix(with: .white, by: 0.55), color.mix(with: .white, by: 0.9)], startPoint: .top, endPoint: .bottom)).opacity(glow == 0 ? 0 : 0.6 + 0.4 * glow) }
                .overlay { shade.strokeBorder(LinearGradient(colors: [.white.opacity(0.30), .white.opacity(0.03)], startPoint: .top, endPoint: .bottom), lineWidth: 1) }
                .frame(width: 150, height: 84)
                .shadow(color: color.opacity(0.75 * glow), radius: 34)
        }
        .frame(width: Self.size.width, height: Self.size.height, alignment: .top)
    }
}

/// A switch as a picture, for places where nobody can press it.
struct DrawnSwitch: View {
    /// 0 is off and 1 is on.
    var share: Double, color = Tint.rich

    var body: some View {
        Capsule().fill(Color.gray.opacity(0.35))
            .overlay { Capsule().fill(color).opacity(share) }
            .frame(width: 46, height: 22)
            .overlay(alignment: .leading) { Capsule().fill(.white).frame(width: 27, height: 18).padding(2).shadow(color: .black.opacity(0.18), radius: 1.5, y: 1).offset(x: 15 * share) }
    }
}

/// The controls of the lamp, on a little panel in the room. In the welcome film they are only drawn, afterwards they work.
struct LampPanel: View {
    enum Part { case lamp, color, brightness, note }
    @Binding var isOn: Bool
    @Binding var light: Practice.Light
    @Binding var brightness: Double
    var note = Binding.constant("")
    var parts: [Part] = [.lamp]
    /// Where the switch is, for a picture.
    var drawn: Double?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(parts, id: \.self) { part in
                switch part {
                case .lamp:
                    HStack {
                        Text("Lamp")
                        Spacer()
                        Group { if let drawn { DrawnSwitch(share: drawn) } else { Toggle("Lamp", isOn: $isOn).toggleStyle(.switch).labelsHidden().tint(Tint.rich) } }.anchorPreference(key: Spots.self, value: .bounds) { [.lamp: $0] }
                    }
                case .color:
                    HStack(spacing: 10) {
                        Text("Color")
                        Spacer()
                        ForEach(Practice.Light.allCases, id: \.self) { light in
                            Button { self.light = light } label: {
                                Circle().fill(light.color).frame(width: 20, height: 20).overlay { Circle().strokeBorder(.white, lineWidth: self.light == light ? 2 : 0) }.contentShape(.circle)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(light.rawValue)
                            .accessibilityAddTraits(self.light == light ? .isSelected : [])
                            .anchorPreference(key: Spots.self, value: .bounds) { [.color(light): $0] }
                        }
                    }
                case .brightness:
                    VStack(alignment: .leading, spacing: 6) {
                        HStack { Text("Brightness"); Spacer(); Text("\(Int(brightness.rounded()))").monospacedDigit().foregroundStyle(.white.opacity(0.6)) }
                        Slider(value: $brightness, in: 0...100) { Text("Brightness") }.labelsHidden().tint(Tint.rich)
                    }
                case .note:
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Note")
                        TextField("Note", text: note, prompt: Text("Nothing yet")).textFieldStyle(.plain).padding(EdgeInsets(top: 6, leading: 9, bottom: 6, trailing: 9)).background(.white.opacity(0.10), in: .rect(cornerRadius: 8)).accessibilityLabel("Note")
                    }
                }
            }
        }
        .font(.system(size: 14, weight: .medium))
        .foregroundStyle(.white)
        .padding(EdgeInsets(top: 15, leading: 18, bottom: 15, trailing: 16))
        .frame(width: 212)
        .background(Color(red: 0.16, green: 0.19, blue: 0.26).opacity(0.86), in: .rect(cornerRadius: 18))
        .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(.white.opacity(0.13), lineWidth: 1) }
        .shadow(color: .black.opacity(0.30), radius: 16, y: 8)
        .environment(\.colorScheme, .dark)
    }

    /// Where each control is, so that the film knows where the drop has to go.
    enum Spot: Hashable { case lamp, color(Practice.Light) }
    struct Spots: PreferenceKey {
        static let defaultValue: [Spot: Anchor<CGRect>] = [:]
        static func reduce(value: inout [Spot: Anchor<CGRect>], nextValue: () -> [Spot: Anchor<CGRect>]) { value.merge(nextValue()) { $1 } }
    }
}
