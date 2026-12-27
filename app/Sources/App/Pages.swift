import Eyes
import Stage
import SwiftUI

/// Every page of the first window has the same size and the same places: a picture, one title, a sentence or two, and one button. So nothing jumps, and people always know where to look.
struct Page<Picture: View, Title: View>: View {
    var text: String
    var button: String?
    var press: () -> Void = {}
    /// A quiet way on, so that nobody is stuck here, and what it is called.
    var skip: (() -> Void)?
    var skips = "Skip"
    var back: (() -> Void)?
    var line: DownloadLine?
    var choice: (name: String, isOn: Binding<Bool>)?
    @ViewBuilder let picture: Picture
    @ViewBuilder let title: Title

    /// With larger text a small MacBook has less room than this between the menu bar and the Dock. The picture gives way then, so that nobody has to look for the button.
    static var size: CGSize { CGSize(width: 600, height: height(on: NSScreen.main?.visibleFrame.height)) }
    static func height(on screen: CGFloat?) -> CGFloat { max(448, min(584, screen ?? 584)) }
    static var pictureHeight: CGFloat { size.height - 208 }

    var body: some View {
        VStack(spacing: 0) {
            picture.frame(width: Self.size.width, height: Self.pictureHeight).clipped()
            VStack(spacing: 8) {
                title.font(.system(size: 26, weight: .semibold)).frame(minHeight: 32)
                Text(text)
                    .font(.system(size: 14.5))
                    .lineSpacing(3)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 440)
            }
            .padding(.top, 26)
            Spacer(minLength: 0)
            HStack(spacing: 12) {
                if let back {
                    Button(action: back) { Image(systemName: "chevron.left").font(.system(size: 13, weight: .semibold)).frame(width: 30, height: 30).background(.quaternary.opacity(0.7), in: .circle).contentShape(.circle) }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Back")
                }
                if let line { line }
                if let choice { Toggle(choice.name, isOn: choice.isOn).toggleStyle(.checkbox).font(.system(size: 12.5)).foregroundStyle(.secondary) }
                Spacer()
                if let skip { Button(skips, action: skip).buttonStyle(.plain).font(.system(size: 13.5)).foregroundStyle(.secondary).padding(.trailing, button == nil ? 8 : 0) }
                if let button {
                    Button(action: press) { Text(button).font(.system(size: 14, weight: .medium)).padding(.horizontal, 8).frame(height: 22) }
                        .buttonStyle(.borderedProminent)
                        .buttonBorderShape(.capsule)
                        .controlSize(.large)
                        .tint(Tint.button[0])
                        .keyboardShortcut(.defaultAction)
                }
            }
            .padding(EdgeInsets(top: 0, leading: 20, bottom: 20, trailing: 20))
            .frame(height: 56)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .background(Color(nsColor: .windowBackgroundColor))
        .ignoresSafeArea()
    }
}

/// The one quiet line about the download. It is on every page, so nobody has to sit and watch it.
struct DownloadLine: View {
    /// Nil when there is nothing to show a share of.
    var share: Double?
    var text: String
    var retry: (() -> Void)?

    var body: some View {
        HStack(spacing: 8) {
            if let share {
                ZStack {
                    Circle().stroke(.quaternary, lineWidth: 2.5)
                    Circle().trim(from: 0, to: share).stroke(Tint.rich, style: StrokeStyle(lineWidth: 2.5, lineCap: .round)).rotationEffect(.degrees(-90))
                }
                .frame(width: 15, height: 15)
            }
            Text(text).font(.system(size: 12.5)).monospacedDigit().foregroundStyle(.secondary)
            if let retry { Button("Try Again", action: retry).buttonStyle(.link).font(.system(size: 12.5)) }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: The pages

struct HelloPage: View {
    var line: DownloadLine?
    var at: Double?
    var press: () -> Void = {}

    var body: some View {
        Page(text: "Say it or type it, and \(appName) does the clicking.\nEverything happens on this Mac, even without internet.", button: "Get Started", press: press, line: line) {
            Film(at: at)
        } title: { Text("Tell your Mac what to do") }
    }
}

/// One sentence to say, and the words turn dark as they are heard. The controls are real, and the app presses them the way it would in any other window.
struct TryPage: View {
    @Bindable var practice: Practice
    /// What stands before the sentence, unless they type it.
    var says = "Say"
    var text: String
    var line: DownloadLine?
    /// What has to be asked before it can begin.
    var ask: (() -> Void)?
    /// What comes after this one is done.
    var button = "Continue"
    /// For a picture: whether the drop is at the lamp, and how far the lamp has come on.
    var pointsAtLamp = false, turn: Double?
    private var drawn: Double? { OrbPicture.moment == nil ? nil : turn ?? (practice.isOn ? 1 : 0) }
    var next: () -> Void = {}, again: () -> Void = {}, back: (() -> Void)?
    @Environment(\.accessibilityReduceMotion) private var isCalm

    var body: some View {
        let isDone = practice.isDone, ask = isDone || practice.isOpen ? nil : ask
        Page(text: text, button: isDone ? button : ask != nil ? "Continue" : practice.isOver ? "Try Again" : nil, press: isDone ? next : ask ?? again, skip: isDone ? nil : next, back: back, line: line) {
            RoomView(glow: drawn.map { RoomView.glow(true, practice.brightness) * $0 } ?? RoomView.glow(practice.isOn, practice.brightness), color: practice.light.color)
                .animation(isCalm ? nil : .easeOut(duration: 0.35), value: [practice.isOn ? practice.brightness : -1, Double(Practice.Light.allCases.firstIndex(of: practice.light) ?? 0)])
                .overlay(alignment: .trailing) { LampPanel(isOn: $practice.isOn, light: $practice.light, brightness: $practice.brightness, note: $practice.note, parts: practice.lesson.parts, drawn: drawn).padding(.trailing, 52).offset(y: -30) }
                .overlayPreferenceValue(LampPanel.Spots.self) { spots in
                    GeometryReader { room in
                        if pointsAtLamp, let spot = spots[.lamp] {
                            let box = room[spot].insetBy(dx: -4, dy: -4)
                            Ring(cornerRadius: box.height / 2).frame(width: box.width, height: box.height).position(x: box.midX, y: box.midY)
                        }
                    }
                }
        } title: {
            if isDone { Text("There you go") } else {
                let words = practice.lesson.phrase.split(separator: " ").map(String.init), heard = practice.heard
                let sentence = words.enumerated().reduce(Text(verbatim: "")) { line, word in
                    Text("\(line)\(Text(verbatim: (word.offset == 0 ? "" : " ") + word.element).foregroundStyle(word.offset < heard || heard == 0 ? AnyShapeStyle(.primary) : AnyShapeStyle(.tertiary)))")
                }
                Text("\(Text(practice.isTyping ? "Type" : says).foregroundStyle(.secondary)) \u{201C}\(sentence)\u{201D}")
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 480)
            }
        }
    }
}

struct AllowPage: View {
    /// `partly` is what macOS 27.3 offers first: the app may only go into some apps, and everywhere else it can't press anything.
    enum State { case asks, waits, stuck, partly }
    var page: Permission.Page
    var state = State.asks
    var icon: NSImage
    var line: DownloadLine?
    var open: () -> Void = {}, back: (() -> Void)?

    var body: some View {
        Page(text: text, button: state == .asks ? "Open System Settings" : "Open Again", press: open, back: back, line: line) {
            SettingsPicture(name: page.name, icon: icon, hasSwitches: page != .override)
        } title: { Text("Let it work in your other apps") }
    }

    private var text: String {
        switch (state, page) {
        case (.asks, .override): "macOS warns you several times first, because an app like this can reach everything you can. Nothing it sees leaves this Mac without your yes."
        case (.asks, _): "macOS wants your permission for that, once.\nNothing \(appName) sees leaves this Mac without your yes."
        case (.waits, .override), (.stuck, .override): "The card on System Settings names each step.\nThis window goes on by itself once you\u{2019}re done."
        case (.waits, _): "Turn on \(appName) in the list.\nThis window goes on by itself once you\u{2019}re done."
        case (.stuck, _): "Turn on \(appName) in the list.\nIf it\u{2019}s on already, select it, click \u{2212} and drag the icon in again."
        case (.partly, _): "So far macOS only lets it into some of your apps. Press + again, and this time choose Override System Protections."
        }
    }
}

/// Only for people who want to talk and have told macOS that nobody may listen, or whom it hasn't asked yet.
struct MicrophonePage: View {
    var isAsked = true
    var icon: NSImage
    var line: DownloadLine?
    var open: () -> Void = {}, type: () -> Void = {}, back: (() -> Void)?

    var body: some View {
        Page(text: isAsked ? "The microphone is off for \(appName). Turn it on in the list, and if macOS wants to reopen the app then, let it." : "macOS asks you about the microphone next.\nThe sound of your voice is never saved.",
             button: isAsked ? "Open System Settings" : "Continue", press: open, skip: type, skips: "Just Type", back: back, line: line) {
            SettingsPicture(name: "Microphone", icon: icon)
        } title: { Text("Let it hear you") }
    }
}

/// Only for people who are faster than their internet.
struct WaitPage: View {
    var share: Double, title: String, text: String
    var button: String?
    /// `type` is for whoever wants to talk, when that won't work on this Mac.
    var press: () -> Void = {}, type: (() -> Void)?, back: (() -> Void)?

    var body: some View {
        Page(text: text, button: button, press: press, skip: type, skips: "Just Type", back: back) {
            ZStack {
                RoomView(isOn: true, light: .amber, brightness: 34)
                ZStack {
                    Circle().stroke(.white.opacity(0.12), lineWidth: 5)
                    Circle().trim(from: 0, to: share).stroke(LinearGradient(colors: [Tint.warm, Tint.rich], startPoint: .top, endPoint: .bottom), style: StrokeStyle(lineWidth: 5, lineCap: .round)).rotationEffect(.degrees(-90))
                    OrbPicture(radius: 42, awake: 0.5, isWorking: button == nil)
                }
                .frame(width: 148, height: 148)
                .offset(x: 110, y: -16)
            }
        } title: { Text(title) }
    }
}

struct ReadyPage: View {
    var talk: Keys.Combo, isTyping = false, isPressed = false
    var opensAtLogin: Binding<Bool>?
    var close: () -> Void = {}

    var body: some View {
        Page(text: isTyping ? "Then type what you want and press Return. It works in any app.\nClick the orb if you\u{2019}d rather talk. Esc stops it at any time." : "Then say what you want, or just start typing.\nIt works in any app, and Esc stops it at any time.",
             button: "Done", press: close, choice: opensAtLogin.map { ("Open \(appName) when I log in", $0) }) {
            ScreenPicture()
        } title: {
            HStack(spacing: 10) { Text("Press"); ShortcutView(combo: talk, size: 16, isPressed: isPressed) }
        }
    }
}

// MARK: Pictures

/// The list in System Settings with our app in it, so people know what to look for.
struct SettingsPicture: View {
    /// What the page is called, and whether its apps have a switch. Since macOS 27.3 they are added with a button instead.
    var name: String, icon: NSImage, hasSwitches = true

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.13, green: 0.165, blue: 0.235), Color(red: 0.075, green: 0.095, blue: 0.140)], startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [Tint.rich.opacity(0.28), .clear], center: UnitPoint(x: 0.5, y: 0.62), startRadius: 20, endRadius: 330)
            VStack(alignment: .leading, spacing: 10) {
                Text(name).font(.system(size: 14, weight: .semibold)).padding(.leading, 4)
                VStack(spacing: 0) {
                    placeholder(116)
                    Divider().padding(.leading, 50)
                    if !hasSwitches {
                        placeholder(84)
                        Divider()
                        HStack(spacing: 12) {
                            Image(systemName: "plus").font(.system(size: 13, weight: .medium)).frame(width: 26, height: 22).background { Ring(cornerRadius: 9).padding(-4) }
                            Image(systemName: "minus").font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary)
                            Spacer()
                        }
                        .padding(.horizontal, 14)
                        .frame(height: 40)
                    } else {
                        HStack(spacing: 12) {
                            Image(nsImage: icon).resizable().frame(width: 34, height: 34).padding(-3)
                            Text(appName).font(.system(size: 14, weight: .medium))
                            Spacer()
                            DrawnSwitch(share: 1, color: .blue).background { Ring(cornerRadius: 15).padding(-4) }
                        }
                        .padding(.horizontal, 14)
                        .frame(height: 50)
                        Divider().padding(.leading, 50)
                        placeholder(84)
                    }
                }
                .background(Color(nsColor: .controlBackgroundColor), in: .rect(cornerRadius: 12))
                .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(.primary.opacity(0.08), lineWidth: 1) }
            }
            .padding(18)
            .frame(width: 404)
            .background(Color(nsColor: .windowBackgroundColor), in: .rect(cornerRadius: 20))
            .compositingGroup()
            .shadow(color: .black.opacity(0.35), radius: 24, y: 12)
            .overlay(alignment: .bottomLeading) {
                if !hasSwitches {
                    HStack(spacing: 10) {
                        Image(nsImage: icon).resizable().frame(width: 30, height: 30)
                        Text(appName).font(.system(size: 14, weight: .medium))
                    }
                    .padding(EdgeInsets(top: 7, leading: 9, bottom: 7, trailing: 20))
                    .background(Color(nsColor: .windowBackgroundColor), in: .rect(cornerRadius: 13))
                    .overlay { RoundedRectangle(cornerRadius: 13).strokeBorder(.primary.opacity(0.10), lineWidth: 1) }
                    .compositingGroup()
                    .shadow(color: .black.opacity(0.30), radius: 14, y: 6)
                    .offset(x: 84, y: 16)
                }
            }
            .offset(y: 12)
        }
        .accessibilityHidden(true)
    }

    private func placeholder(_ width: CGFloat) -> some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 7).fill(.quaternary).frame(width: 28, height: 28)
            Capsule().fill(.quaternary).frame(width: width, height: 9)
            Spacer()
            if hasSwitches { Capsule().fill(.quaternary).frame(width: 38, height: 21) }
        }
        .padding(.horizontal, 14)
        .frame(height: 50)
    }
}

/// A whole little screen: the app lives in the menu bar and comes up at the bottom.
private struct ScreenPicture: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.13, green: 0.165, blue: 0.235), Color(red: 0.075, green: 0.095, blue: 0.140)], startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [Tint.rich.opacity(0.30), .clear], center: UnitPoint(x: 0.5, y: 0.55), startRadius: 40, endRadius: 340)
            ZStack(alignment: .top) {
                LinearGradient(colors: [Color(red: 0.05, green: 0.27, blue: 0.40), Color(red: 0.10, green: 0.50, blue: 0.47), Color(red: 0.55, green: 0.82, blue: 0.52)], startPoint: .topLeading, endPoint: .bottomTrailing)
                HStack(spacing: 13) {
                    Image(systemName: "apple.logo").font(.system(size: 12))
                    ForEach([30.0, 20, 24, 22], id: \.self) { width in Capsule().fill(.white.opacity(0.55)).frame(width: width, height: 5) }
                    Spacer()
                    Image(nsImage: Conductor.icon(isOn: false)).renderingMode(.template).resizable().frame(width: 15, height: 15).background { Ring(cornerRadius: 10).padding(-6) }
                    Capsule().fill(.white.opacity(0.55)).frame(width: 16, height: 5)
                    Capsule().fill(.white.opacity(0.55)).frame(width: 34, height: 5)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .frame(height: 25)
                .background(.black.opacity(0.20))
                MiniBar(words: "Open my downloads").scaleEffect(0.92, anchor: .bottom).frame(maxHeight: .infinity, alignment: .bottom).padding(.bottom, 16)
            }
            .frame(width: 446, height: 268)
            .clipShape(.rect(cornerRadius: 11))
            .padding(9)
            .background(Color(white: 0.045), in: .rect(cornerRadius: 19))
            .overlay { RoundedRectangle(cornerRadius: 19).strokeBorder(.white.opacity(0.16), lineWidth: 1) }
            .compositingGroup()
            .shadow(color: .black.opacity(0.35), radius: 24, y: 12)
            .offset(y: 13)
        }
        .accessibilityHidden(true)
    }
}

