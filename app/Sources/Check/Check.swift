import Foundation
import Session

/// Small jobs around the app. None of them needs a model.
@main enum Check {
    @MainActor static func main() {
        setvbuf(stdout, nil, _IOLBF, 0)
        let options = Array(CommandLine.arguments.dropFirst(2)), what = CommandLine.arguments.dropFirst().first
        // Everything runs without internet, the way the app does.
        if !["seal", "listen"].contains(what), !Seal.close() { return print("macOS didn't block the internet, so nothing was done") }
        switch what {
        case "seal":
            Task {
                do { try await checkSeal(); exit(0) } catch { print(error); exit(1) }
            }
            dispatchMain()
        case "listen": countVisits()
        case "icon": drawIcon(options.first ?? "icon.iconset")
        case "look": drawLook(options.first ?? "look.png")
        case "cards": drawCards(options.first ?? "cards.png")
        default:
            print("""
                check seal                  nothing gets out once the app has blocked its own internet access
                check cards FILE.png        draws every kind of question and answer
                check look FILE.png         draws the orb in every mood
                check icon FOLDER.iconset   draws the app's icon in every size
                """)
        }
    }
}
