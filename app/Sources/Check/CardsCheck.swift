import AppKit
import Core
import Stage

/// Draws every kind of question the app can ask and everything an answer can look like, for looking at the words and the shape of the cards.
@MainActor func drawCards(_ file: String) {
    func control(_ kind: Control.Kind, _ name: String, _ value: String = "") -> Control { Control(id: name.hashValue, kind: kind, name: name, value: value) }
    func step(_ action: Action, _ control: Control?, _ name: String? = nil, about: [String] = []) -> Step {
        var out = Step(id: 0, action: action, control: control, name: name ?? control?.name ?? "")
        out.about = about
        return out
    }
    func press(_ kind: Control.Kind, _ name: String, _ whole: String? = nil, about: [String] = []) -> Step { step(.press(1), control(kind, name), whole, about: about) }
    func option(_ kind: Control.Kind, _ name: String, _ whole: String? = nil) -> Option { Option(whole ?? name, .press(1), control: control(kind, name), sure: 0.3) }
    func instead(_ new: String, of old: String) -> Step {
        var out = step(.type(new), nil)
        out.place = Place(.instead(old))
        return out
    }
    let field = control(.field, "Note")
    func places(_ all: [(Place, Double)], _ words: String) -> Question { .which(all.map { Option("at the cursor", .type(words), control: field, sure: $0.1, place: $0.0) }) }
    let questions: [Question] = [
        .sure(press(.button, "Send")),
        .sure(press(.button, "Delete", about: ["Packing for Lisbon, Tuesday, 14 items", "Groceries", "Gift ideas"])),
        .sure(press(.command, "Move to Trash", "File > Move to Trash", about: ["Letter to the landlord (old).docx"])),
        .sure(press(.button, "Eject", "Eject (Backup disk)")),
        .sure(step(.key("return"), nil)),
        .sure(step(.set(1, "off"), control(.checkbox, "Firewall", "on"))),
        .sure(press(.button, "Close"), loses: control(.field, "Title", "Trip to Lisbon")),
        .sure(instead("dinner with Noor on Sunday", of: "lunch with Noor on Wednesday")),
        .which([option(.tab, "Drafts"), option(.row, "Old drafts"), option(.command, "Show Drafts in a Separate Window With a Long Name", "Mailbox > Show Drafts in a Separate Window With a Long Name")]),
        .which([option(.command, "Left", "Window > Move & Resize > Left"), option(.command, "Left", "Format > Text > Align > Left"), Option("open Mail", .open(app: "Mail"), sure: 0.2)]),
        .which([option(.tab, "Drafts")]),
        places([(Place(.end, isLine: true), 0.35), (Place(.instead("two torches")), 0.3), (.cursor, 0.2)], "batteries"),
        places([(Place(.after("We leave from the station at eight on Saturday, whatever the weather is like"), isLine: true), 0.4), (Place(.instead("two torches")), 0.3)], "Bring your own lunch"),
        places([(Place(.after("stove")), 0.4)], "gas"),
        .which([option(.button, "Close")], goal: option(.button, "Save")),
        .which([option(.row, "Invoice March.pdf"), option(.row, "Invoice March (old).pdf")], goal: option(.command, "Move to Trash", "File > Move to Trash")),
        .which([option(.row, "Packing list copy.txt")], goal: option(.command, "Rename", "File > Rename")),
        .which([Option("Select All", .key("select all"), sure: 0.4), Option("Dear Margaret", .select("Dear Margaret"), sure: 0.3)], goal: option(.menu, "Text color")),
        .which([option(.row, "Budget 2026"), Option("key Escape", .key("escape"), sure: 0.2), Option("scroll down", .scroll(.down), sure: 0.2)], goal: option(.command, "Rename", "File > Rename")),
    ]
    for (name, image) in [("", picture(of: questions)), ("-dark", picture(of: questions, isTyping: true, isDark: true)),
                          ("-answers", pictureOfAnswers(on: 1)), ("-answers-dark", pictureOfAnswers(on: 0.1, isDark: true))] {
        let url = URL(filePath: file), place = url.deletingPathExtension().path + name + ".png"
        guard let image, let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { return print("could not draw") }
        try? data.write(to: URL(filePath: place))
        print(place)
    }
}
