/// Sorts every action by how much harm it could do. Never asks a model.
public enum Risk: Int, Sendable, Comparable {
    /// It only shows something, or a second click puts it back.
    case free
    /// It changes something, or nobody knows what it does. The model has to be surer.
    case waits
    /// The person has to confirm this exact action.
    case asks

    public static func < (a: Risk, b: Risk) -> Bool { a.rawValue < b.rawValue }
}

public enum Safety {
    static let asksFirst: Set = ["send", "submit", "post", "publish", "tweet", "pay", "charge", "buy", "rent", "purchase", "checkout", "transfer", "donate", "withdraw", "deposit",
                                 "bid", "subscribe", "unsubscribe", "renew", "erase", "uninstall", "authorize", "approve", "request", "call", "deactivate", "allow", "agree", "consent"]
    static let asksPhrases = ["place order", "place your order", "order now", "complete order", "complete booking", "submit order", "confirm order", "complete purchase",
                              "confirm purchase", "confirm payment", "release payment", "place bid", "place your bid", "place bet", "place your bet", "anyway", "check out", "delete permanently", "permanently delete", "delete forever",
                              "delete immediately", "delete all", "empty trash", "empty bin", "empty spam", "reset all", "factory reset", "delete account",
                              "close account", "content and settings", "send money", "go live", "dont save", "always allow", "sign document", "schedule send",
                              "share with everyone", "force quit", "sign in with", "log in with"].map(Speech.plain)
    /// How people get something. With a price on the same button, that is what pressing it costs: "Go Premium, $9.99 a month". A thing with its price next to it is only shown.
    static let gets: Set = ["order", "get", "go", "start", "join", "upgrade", "unlock", "continue", "proceed", "skip", "play", "watch", "try", "book", "reserve", "place", "top", "tip", "support", "claim", "activate", "add",
                            "switch", "keep", "yes", "confirm"]
    /// The last step of an order or a payment is one of these and one of those, whatever stands between them: "Place my order", "Schedule this payment".
    static let settles: Set = ["place", "complete", "finish", "finalize", "finalise", "make", "schedule", "submit", "confirm", "issue"]
    static let deals: Set = ["order", "purchase", "payment", "booking", "reservation", "bid", "refund", "trade"]
    /// Whatever takes something away does it for good together with one of these: "Permanently Remove".
    static let forGood: Set = ["permanently", "forever", "immediately", "irreversibly"], removes: Set = ["delete", "remove", "erase", "discard", "clear", "destroy", "wipe"]
    /// What is gone for good once somebody empties it: "Empty the Trash", "Empty Folder".
    static let emptied: Set = ["trash", "bin", "recycle", "recycling", "wastebasket", "junk", "spam", "deleted", "folder"]
    static let waitsFirst: Set = ["delete", "remove", "archive", "trash", "discard", "clear", "accept", "decline", "reject", "maybe", "share", "reply", "forward",
                                  "leave", "block", "report", "hang", "end", "call", "install", "update", "restart", "shut", "log", "quit",
                                  "close", "revert", "reset", "replace", "merge", "print", "sign", "cancel", "stop", "eject", "move", "record", "answer"]
    /// Words that only show something, or start and stop what can be started again. What isn't on this list counts as a change, in any language: a gap in it
    /// costs a question, while a gap in a list of harmful words would cost whatever the button does.
    static let harmless: Set = ["back", "next", "previous", "prev", "show", "hide", "view", "see", "open", "search", "find", "go", "more", "less", "expand", "collapse", "zoom", "scroll",
                                "play", "pause", "mute", "unmute", "skip", "details", "info", "help", "home", "browse", "explore", "about", "preview", "minimize", "center",
                                "select", "deselect", "learn"]
    /// What only makes a box go away.
    static let leaving = ["cancel", "close", "dismiss", "not now", "no thanks", "maybe later", "later"].map(Speech.plain)
    /// What takes something away that nobody has asked for, like an ad or an offer. "Cancel" isn't here: it belongs to something they have begun. Nor is the letter X, because in a bar
    /// for sharing that is a site, nor "Not interested", which some sites send to whoever has written to them.
    private static let uncovering = ["close", "dismiss", "not now", "no thanks", "no thank you", "maybe later", "later", "remind me later", "ask me later", "hide", "skip", "skip for now",
                                     "dont show again", "continue to site", "continue to article", "continue reading"].map(Speech.plain)
    /// What such a button can call the thing it closes. Not "Close account".
    private static let covers: Set = ["this", "the", "ad", "ads", "advert", "advertisement", "banner", "box", "dialog", "dialogue", "message", "modal", "newsletter", "notice", "notification", "offer",
                                      "overlay", "panel", "pop", "popover", "popup", "prompt", "signup", "sign", "survey", "up", "window", "button", "icon", "form", "teaser", "promo", "promotion", "esc"]
    /// "No thanks, cancel my plan" does more than say no to an offer.
    private static let givesUp: Set = ["cancel", "delete", "remove", "unsubscribe", "leave", "end", "downgrade"]
    /// What says no to cookies and tracking, and what it can say no to. "Reject and subscribe" isn't one.
    private static let refusing = ["do not accept", "dont accept", "do not consent", "dont consent", "disagree", "continue without accepting", "continue without agreeing", "continue without consent",
                                   "continue without consenting"].map(Speech.plain)
    private static let refuses: Set = ["reject", "decline", "refuse", "deny", "disagree"]
    private static let refused: Set = ["all", "cookie", "cookies", "non", "essential", "nonessential", "necessary", "unnecessary", "optional", "additional", "analytics", "marketing", "advertising", "tracking", "the", "and", "close"]
    /// What stands around "only" when a button takes no more than a page needs: "Use necessary cookies only".
    private static let needed: Set = ["necessary", "essential", "essentials", "required"], aroundNeeded: Set = ["only", "use", "keep", "allow", "strictly", "the", "cookies"]
    /// What is gone when somebody says yes to "You will lose your changes".
    private static let losing: Set = ["lose", "lost", "discard", "discarded"], theirs: Set = ["changes", "progress", "draft", "edits", "work", "answers", "data"]
    /// What can be given up without losing anything but a moment.
    static let stoppable: Set = ["search", "searching", "edit", "edits", "editing", "change", "changes", "selection", "reply", "comment", "esc", "upload", "uploads", "uploading", "download", "downloads",
                                 "downloading", "sync", "syncing", "import", "importing", "export", "exporting", "print", "printing", "scan", "scanning", "loading"]
    /// What leaves everything as it is.
    static let keeps: Set = ["save", "keep", "stay", "no", "not", "never", "dont", "undo", "got", "decline", "deny", "reject"]
    /// What turns a box down, unless that is what the box asks: "Stop the download?"
    static let declines: Set = ["block", "stop"]
    /// What doesn't say what a button does, even when the question has the same word: "Only This Event".
    static let vague: Set = ["only", "all", "this", "the", "just", "continue", "proceed"]
    /// Outside of a box these open one. Inside they are the last step.
    static let lastSteps: Set = ["delete", "share", "forward", "invite"]
    /// Their box doesn't wait for an answer. After a minute it goes on by itself.
    static let hasty: Set = ["restart", "shut", "log"]
    /// Menus that only change what can be seen.
    static let shown: Set = ["View", "Go", "Window", "History", "Help"]
    /// Switches that protect the Mac.
    static let guards: Set = ["firewall", "filevault", "lockdown", "gatekeeper", "remote", "sharing"]
    /// Buttons that mean nothing without the question above them.
    static let agrees: Set = ["ok", "okay", "yes", "continue", "confirm", "proceed", "agree", "done", "apply", "save", "replace", "overwrite", "turn", "next"]
    static let alarming: Set = ["delete", "deleted", "erase", "erased", "lose", "lost", "permanent", "permanently", "undone", "undo", "charge", "charged", "payment",
                                "pay", "purchase", "buy", "price", "subscription", "send", "sent", "publish", "post", "transfer", "remove"]
    static let warnings = ["are you sure", "not be saved", "unsaved", "without saving", "already exists", "would like to access"].map(Speech.plain)
    /// What an explicit acceptance can be about. A track, a licence file or the weather conditions can also be ordinary things on a screen.
    private static let binding: Set = ["cookie", "cookies", "consent", "privacy", "tracking", "track", "identifiers", "usage", "terms", "conditions", "license", "licence", "agreement", "policy"]
    private static let permission: Set = ["agree", "accept", "authorize", "allow", "acknowledge", "consent"]
    private static let information: Set = ["settings", "preferences", "history", "details", "speed", "options", "log"]
    static let signsIn = ["sign in", "signin", "log in", "login", "log on", "logon"].map(Speech.plain)
    /// Whoever begins like this writes about it.
    static let aboutSigningIn: Set = ["how", "why", "what", "where", "when", "cant", "cannot", "unable", "trouble", "problems", "help", "forgot"]
    static let codes: Set = ["code", "codes", "passcode", "otp", "pin", "digit", "digits", "password"]
    static let aroundCodes: Set = ["enter", "type", "please", "the", "your", "a", "that", "we", "you", "i", "just", "sent", "texted", "emailed", "received", "to", "from", "by", "via", "in", "of", "and", "or", "here",
                                   "sms", "text", "message", "email", "mail", "phone", "app", "authenticator", "authentication", "verification", "verify", "security", "confirmation", "confirm", "access",
                                   "sign", "signin", "log", "login", "one", "time", "single", "use", "backup", "recovery", "two", "four", "six", "eight", "factor", "step", "2fa", "mfa", "character", "number"]
    /// Every key and shortcut the app will press without asking.
    public static let knownKeys: Set = ["return", "escape", "tab", "space", "delete", "up", "down", "left", "right", "home", "end", "page up", "page down",
                                        "copy", "paste", "cut", "undo", "redo", "save", "select all", "find", "back", "forward", "reload", "new tab", "close tab",
                                        "new window", "zoom in", "zoom out"]

    public static func level(of action: Action, on screen: Screen) -> Risk {
        switch action {
        case .scroll, .open, .select, .takeBack, .finished, .askWhich, .answer: return .free
        // Their words leave the Mac there, through their own browser.
        case .go(.web): return .waits
        case .go: return .free
        // Nothing gets lost, but "a hundred and twenty" has to be heard to the end.
        case .keys: return .waits
        case .window(let move): return move == .close ? .waits : .free
        case .type: return .waits
        case .key(let key): return level(ofKey: key, on: screen)
        case .press(let id), .double(let id), .set(let id, _):
            guard let control = screen.control(id) else { return .asks }
            if case .set = action {
                if control.kind == .field { return .waits }
                if control.kind == .slider { return .free }
            }
            return level(ofPressing: control, on: screen)
        }
    }

    private static func asksConsent(_ words: [String]) -> Bool {
        let topics = words.filter(binding.contains)
        guard !topics.isEmpty else { return false }
        if topics.count > 1 || !permission.isDisjoint(with: words) { return true }
        switch topics[0] {
        case "track", "usage":
            return words.contains { ["we", "you", "me", "data", "activity", "location", "across", "browsing", "analytics", "collect", "share", "report", "statistics"].contains($0) }
        case "terms", "conditions", "license", "licence", "policy":
            return words.count == 1 || words.contains { ["software", "user", "use", "read", "our", "service", "new", "updated", "apply"].contains($0) }
        case "tracking": return !contains(words, ["tracking", "number"])
        default: return !harmless.contains(words[0]) || !information.contains(words.last!)
        }
    }

    private static func asksConsent(around control: Control, on screen: Screen) -> Bool {
        if control.part == .dialog {
            let words = Speech.plain(screen.dialog)
            return Speech.plain(control.name).first == "accept" && !binding.isDisjoint(with: words) || asksConsent(words)
        }
        guard control.isWeb else { return false }
        // A page called "Terms of use" wants an "Accept" for them. A "Next" on a page with recipes for cookies has nothing to do with that.
        let labels = [control.under, control.near] + (Speech.plain(control.name) == ["accept"] ? [screen.window] : [])
        let asks = labels.contains { label in
            let words = Speech.plain(label)
            return asksConsent(words) || words.contains("charged") && hasPrice(label)
        }
        return asks
    }

    static func level(ofPressing control: Control, on screen: Screen) -> Risk {
        if control.kind == .checkbox {
            let words = Speech.plain(control.name)
            // A tick can be taken away again, and what it is for only happens with a button. In a list of things to do its name isn't even an order to anybody.
            if words.contains(where: guards.contains) || asksConsent(words) || words.contains("agree") || words.contains("accept") { return .asks }
            return shows(words) ? .waits : .free
        }
        guard [.button, .link, .menu, .option, .command].contains(control.kind) else { return .free }  // A row's name is someone's subject line, not a verb.
        let words = Speech.plain(control.name)
        guard let first = words.first else { return .waits }
        if control.kind == .button {
            if control.isWeb {
                // A site can delete at once and for good. One that has a place for what was deleted gives it back.
                if words.count == 1, first == "delete" || Tongues.isRemoving(words), !keepsDeleted(screen) { return .asks }
                // On a page, "Comment" first goes to the field. Once something is written in there, the same word sends it.
                if screen.writing != nil, [["comment"], ["reply"], ["add", "comment"]].contains(words) { return .asks }
            }
            // A price in the App Store buys the app. Empty in Finder empties the Trash.
            switch screen.bundle {
            case "com.apple.AppStore" where words == ["get"] || hasPrice(control.name): return .asks
            case "com.apple.finder" where words == ["empty"]: return .asks
            case "com.apple.UserNotificationCenter" where control.part == .dialog && (words == ["ok"] || words == ["dont", "allow"]): return .asks
            default: break
            }
        }
        // With the dots, "Restart…" only opens a box, and its button asks. Without them it is what the Apple menu has while Option is held, and that restarts the Mac at once.
        if hasty.contains(first), control.part == .menu || control.kind == .command, !control.name.hasSuffix("\u{2026}"),
           control.under == "Apple" || screen.controls.contains(where: { $0.part == .menu && $0.name == "About This Mac" }) { return .asks }
        if first == "i", words.dropFirst().first.map(permission.contains) == true { return .asks }
        if isDeed(control) { return .asks }
        if words.count <= 6, words.starts(with: ["sign", "in"]) || words.starts(with: ["log", "in"]) { return .free }
        if permission.contains(first), words.contains("all") || words.contains(where: binding.contains) { return .asks }
        // It opens, and everything in it is looked at for itself.
        if control.kind == .menu { return .free }
        if first == "accept" || agrees.contains(first), asksConsent(around: control, on: screen) { return .asks }
        // On a Mac, three dots mean that it only opens a box and does nothing yet. A web page can write what it wants.
        if !control.isWeb, control.name.hasSuffix("\u{2026}") || control.name.hasSuffix("..."), !hasty.contains(first) { return .free }
        // Next to an order on a page, "Cancel" would mean something else.
        let leaves = control.part == .dialog && leaving.contains(words)
        // One choice of several does nothing yet. The button below does.
        if control.part == .dialog, control.kind != .option, !screen.dialog.isEmpty {
            if goesAhead(control, words, on: screen) { return .asks }
            if agrees.contains(first) || waitsFirst.contains(first), first != "cancel", !leaves { return .waits }
        }
        // What is written in the box goes away with it.
        if leaves { return screen.controls.contains { $0.part == .dialog && $0.kind == .field && !$0.value.isEmpty } ? .waits : .free }
        if words.count <= 6, waitsFirst.contains(first) || words.contains("trash") || shows(words) { return .waits }
        // Links lead somewhere, pop-ups open, and one choice of several can be chosen back. An entry of an open menu is as good as a button.
        // Nobody knows what a link called "Pay $20" does.
        guard control.kind == .button || control.kind == .command || control.part == .menu else { return control.kind == .link && words.count <= 6 && asksFirst.contains(first) ? .waits : .free }
        if onlyShows(control) { return .free }
        // Nothing has a new name before somebody has said it, so this only asks for one. In a box it is the button that comes after that.
        if first == "rename", control.part != .dialog { return .free }
        // In a box its text says what that is about. Everywhere else it is the last step of something.
        if first == "confirm", control.kind == .button { return .asks }
        return harmless.contains(first) ? .free : .waits
    }

    /// Whether the name itself says that this sends something, costs something or can't be undone.
    private static func isDeed(_ control: Control) -> Bool {
        let words = Speech.plain(control.name.replacing("&", with: " and ")), start = Array(words.prefix(6))
        // "Yes, delete it" is the answer to a question the page has asked already.
        let isAnswer = words.count > 1 && words[0] == "yes" && removes.contains(words[1]) || Tongues.isYesToRemoving(words)
        // The name of a link is a title: "Post office". One that says nothing but the verb may be a button that looks like a link, and so may any link in a box.
        if control.kind == .link, control.part != .dialog, !control.isActing { return asksFirst.contains(words[0]) && words.dropFirst().allSatisfy { $0 == "now" } || asksPhrases.contains(words) || Tongues.isOnlyADeed(words) || isAnswer }
        // What somebody has set up over the years is gone after "Restore Defaults", and hardly any app can undo that.
        if ["reset", "restore", "revert"].contains(words[0]), words.last == "default" || words.contains(where: ["defaults", "factory", "settings", "preferences", "everything"].contains) { return true }
        // One choice of several can be chosen back. And nothing leaves a drawing with "Send to Back".
        if control.kind == .option && control.part != .menu || [["send", "to", "back"], ["send", "backward"], ["send", "backwards"], ["pay", "attention"], ["checkout", "branch"]].contains(words) || words.count == 2 && words[0] == "send" && Tongues.isHarmless(words) { return false }
        // A heading like "Call history" describes what will be shown. "Send history" still sends it.
        if words.count == 2, ["call", "transfer", "request", "post", "charge"].contains(words[0]), information.contains(words[1]) { return false }
        // Only a specific editing setting is reversible. The same menu can also grant access or deactivate an account.
        if words.count == 2, words[0] == "deactivate", ["breakpoints", "watchpoints"].contains(words[1]) { return false }
        if control.kind == .command, control.under.split(separator: " > ").first == "Format", words[0] == "allow", words.count > 1,
           words.dropFirst().allSatisfy({ ["hyphenation", "line", "page", "breaks", "orphans", "widows"].contains($0) }) { return false }
        // "Cancel" leaves a box, and "Cancel Upload" stops something that can be started again. "Cancel trip" gives up what somebody has booked or paid for.
        // "Cancel·la" says no more than that in Catalan.
        if words[0] == "cancel", words.count > 1, !control.name.contains("\u{B7}"), Set(words.dropFirst()).isDisjoint(with: stoppable) { return true }
        // What goes into a cart isn't paid for yet.
        if gets.contains(words[0]), hasPrice(control.name), words.prefix(2) != ["add", "to"] { return true }
        if settles.contains(words[0]), words.prefix(4).contains(where: deals.contains) { return true }
        if words[0] == "schedule", words.prefix(4).contains("post") { return true }
        // Apple Pay, or 1-Click Buy.
        if words.count <= 3, ["pay", "buy"].contains(words.last) || words == ["order"] { return true }
        if start.contains(where: forGood.contains), start.contains(where: removes.contains) { return true }
        if isAnswer || words[0] == "empty" && words.dropFirst().contains(where: emptied.contains) { return true }
        // "Help > Send Feedback" opens a page. But a browser has "Allow JavaScript from Apple Events" in its View menu.
        if onlyShows(control) { return ["allow", "authorize", "approve"].contains(words[0]) }
        // "Save and send" sends. How much comes after the verb doesn't matter: "Pay $1,249.00 with Visa ending in 4242".
        return start.indices.contains { ($0 == 0 || ["and", "yes", "next"].contains(start[$0 - 1])) && asksFirst.contains(start[$0]) } || asksPhrases.contains { contains(start, $0) } || Tongues.isDeed(words, hasPrice: hasPrice(control.name))
    }

    private static func hasPrice(_ name: String) -> Bool { name.contains(/\p{Sc}\s?\d|\d\s?(?:\p{Sc}|(?:USD|EUR|GBP)\b)/) }

    private static func onlyShows(_ control: Control) -> Bool { control.kind == .command && control.under.split(separator: " > ").first.map { shown.contains(String($0)) } ?? false }

    /// Everybody in the room can read a password once it is shown.
    private static func shows(_ words: [String]) -> Bool { words.contains { $0.hasPrefix("password") || $0.hasPrefix("passcode") } && words.contains { ["show", "reveal", "view", "unhide", "display"].contains($0) } }

    /// Whether this button does what its box is about, and there is no way back from that.
    private static func goesAhead(_ control: Control, _ words: [String], on screen: Screen) -> Bool {
        // "Yes, cancel" cancels.
        let verb = words.count > 1 && words[0] == "yes" ? words[1] : words[0], text = Speech.plain(screen.dialog), box = screen.controls.filter { $0.part == .dialog }
        // "No" to "Save changes?" is "Don't Save". And what goes to the trash can be taken out again.
        if keeps.contains(verb) || verb == "move" && ["trash", "bin"].contains(words.last) { return words == ["no"] && text.contains("save") && text.contains("changes") }
        // Programs ask back about what is hard to undo: "Archive this channel?" With something to fill in it is a form, and may ask anything.
        let isAsked = screen.dialog.contains(where: "?\u{FF1F}\u{61F}\u{37E}".contains) && text.contains(verb) && !vague.contains(verb) && !box.contains { $0.kind == .field }
        // "Open" only shows something, but not after "This was downloaded. Are you sure you want to open it?"
        if harmless.contains(verb) { return isAsked && contains(text, ["are", "you", "sure"]) }
        if leaving.contains(words) { return words == ["close"] && (isAsked || text.contains { ["lose", "lost", "unsaved"].contains($0) }) }
        if isAsked || lastSteps.contains(verb) || Tongues.isRemoving(words) { return true }
        if declines.contains(verb) { return false }
        // The only way on does what the box says, whatever it is called.
        let isOnlyWay = control.kind == .button && box.allSatisfy { other in
            let words = Speech.plain(other.name)
            return other.id == control.id || other.kind != .button || leaving.contains(words) || words.first.map(keeps.union(declines).union(harmless).contains) ?? true
        }
        return (agrees.contains(words[0]) || Tongues.agrees(words) || waitsFirst.contains(verb) || isOnlyWay) && warns(screen)
    }

    /// Whether the box in front says that something will be gone or sent, or cost money: "Free for a month, then $9.99/month".
    private static func warns(_ screen: Screen) -> Bool {
        let words = Speech.plain(screen.dialog)
        return words.indices.contains { i in
            guard alarming.contains(words[i]) else { return false }
            guard i > 0 else { return true }
            switch words[i] {
            case "post":
                if i == words.count - 1, ["edit", "view", "create", "draft", "new", "blog"].contains(words[0]),
                   words[1..<i].allSatisfy({ Names.small.contains($0) || ["blog", "your", "new"].contains($0) }) { return false }
                return words[0] != "set" || words.dropFirst(i + 1).first != "title"
            case "charge": return words[i - 1] != "battery"
            default: return true
            }
        } || contains(words, ["go", "live"]) || warnings.contains { contains(words, $0) } || Tongues.saysGone(words)
            || screen.dialog.contains(/[$€£¥]\s?\d|\d\s?[€£¥]/) && words.contains { ["week", "month", "mo", "year", "yr"].contains($0) }
    }

    /// Whether it does something to whatever is selected, and hitting the wrong one would matter.
    static func hitsSelection(_ step: Step, on screen: Screen) -> Bool {
        switch step.action {
        case .key("delete"): return screen.focus.flatMap(screen.control)?.kind != .field
        case .press:
            // "Eject (Backup)" already says which one.
            guard let control = step.control, [.button, .command, .option].contains(control.kind), control.kind == .command || step.name == control.name else { return false }
            return ["delete", "remove", "erase", "trash", "move", "archive", "discard", "uninstall", "eject", "unmount", "duplicate", "deactivate", "flag", "mark", "block", "report"].contains(Speech.plain(control.name).first ?? "")
        default: return false
        }
    }

    /// Whether this makes a box, a window or a page go away.
    static func closes(_ action: Action, on screen: Screen) -> Bool {
        switch action {
        case .key("escape"), .key("close tab"), .key("back"), .key("reload"), .window(.close): true
        case .press(let id): screen.control(id).map { ["close", "cancel", "dismiss", "discard", "back", "quit", "reload"].contains(Speech.plain($0.name).first ?? "") } ?? false
        default: false
        }
    }

    static func level(ofKey key: String, on screen: Screen) -> Risk {
        guard knownKeys.contains(key) else { return .asks }
        if key == "select all" { return .free }
        let focus = screen.focus.flatMap(screen.control)
        if key == "delete", focus?.kind != .field, !screen.selection.isEmpty { return .asks }
        guard key == "return" || key == "space" else { return .waits }
        // Both press the button that has the keyboard.
        if let focus, focus.kind != .field, level(ofPressing: focus, on: screen) == .asks { return .asks }
        // Return presses a dialog's main button. When somebody writes a whole text there, it may send, as it does outside of one.
        if key == "return", let main = screen.mainButton.flatMap(screen.control) { return max(.waits, level(ofPressing: main, on: screen)) }
        if !screen.dialog.isEmpty, focus?.isText != true { return warns(screen) ? .asks : .waits }
        guard key == "return" else { return .waits }
        // When nobody knows what has the keyboard, it may well be a message.
        guard let focus else { return screen.isFocusElsewhere ? .waits : .asks }
        // A field that says it is empty may still hold what was just written. Some editors never say what is in them.
        guard focus.kind == .field, !focus.looksUp else { return .waits }
        // The new name of a file in a list only counts once Return is pressed, and in a document Return starts a new line. Everywhere else it may send.
        let isName = screen.controls.contains { $0.kind == .row && $0.isSeen && $0.box.holds(focus.box.middle) }
        return isName || isDocument(focus, on: screen) ? .waits : .asks
    }

    /// An editor for programs can have a terminal below the text, and that runs what is written in it.
    private static func isDocument(_ field: Control, on screen: Screen) -> Bool {
        field.isText && !screen.isShell && !Speech.plain(field.name).contains("terminal") && screen.commands.contains { ["save"] == Speech.plain($0.name) }
    }

    /// Whether a page has a place where deleted things stay for a while, like a mailbox with its "Trash" or "Deleted Items".
    private static func keepsDeleted(_ screen: Screen) -> Bool {
        screen.controls.contains { one in
            guard [.link, .row, .tab].contains(one.kind) else { return false }
            let words = Speech.plain(one.name)
            return words.first.map(["trash", "bin"].contains) ?? false || words.starts(with: ["deleted", "items"]) || words.starts(with: ["recently", "deleted"])
        }
    }

    private static let deletes: Set = ["delete", "erase", "discard"]
    /// Whether something is gone from its place after this: "Move to Trash", "Delete".
    static func takesAway(_ action: Action, on screen: Screen) -> Bool {
        if action == .key("delete") { return true }
        // "Delete Mailbox…" only opens a box, and so far nothing is gone.
        guard case .press(let id) = action, let control = screen.control(id), [.button, .link, .option, .command].contains(control.kind),
              control.isWeb || !"\u{2026}.".contains(control.name.last ?? " ") else { return false }
        let words = Speech.plain(control.name)
        guard let first = words.first, let last = words.last else { return false }
        // The name of a link is a title: "Delete your account - Help". And the link "Trash" shows what is in there.
        if control.kind == .link, control.part != .dialog, !control.isActing { return words.count == 1 && (deletes.contains(first) || Tongues.isRemoving(words)) }
        return deletes.contains(first) || first == "trash" || ["trash", "bin"].contains(last) && words.contains(where: ["to", "in", "into"].contains) || Tongues.isRemoving(words)
            || !control.isWeb && Tongues.putsInTrash(words)
    }

    /// Whether they have said that something should go. "Move" and "put" don't say that, and with a place behind it "toss" doesn't either: "toss it in with the tickets".
    static func wantsGone(_ said: String) -> Bool {
        let words = Speech.plain(said), isPlaced = words.contains(where: ["in", "into", "to", "on", "with"].contains), isOut = words.contains(where: ["out", "off", "away"].contains)
        return words.indices.contains { i in
            // "Don't delete it", "without deleting it", "instead of deleting it".
            guard !words[..<i].suffix(2).contains(where: ["dont", "not", "never", "without", "instead"].contains) else { return false }
            return switch words[i] {
            case "bin", "rid", "gone", "junk", "garbage", "lose", "empty", "clear", "backspace": true
            case "take": isOut
            case "throw", "toss", "chuck", "dump", "drop", "cut", "kill": isOut || !isPlaced
            // "The budget can go", "can it go", but not "where did it go".
            case "go": i == words.count - 1 && words[..<i].suffix(2).contains(where: ["can", "could", "should", "must", "may", "to", "gotta"].contains)
            case let word: ["delet", "remov", "trash", "eras", "discard", "scrap", "scratch", "ditch", "shred", "wip"].contains(where: word.hasPrefix) || Tongues.isRemoving([word]) || Tongues.isTrash(word)
            }
        }
    }

    /// Whether this takes what is selected out of a text.
    static func deletes(_ action: Action, on screen: Screen) -> Bool {
        if [.key("delete"), .key("cut")].contains(action) { return true }
        guard case .press(let id) = action, let name = screen.control(id)?.name else { return false }
        return ["delete", "cut", "remove", "clear", "erase"].contains(Speech.plain(name).first)
    }

    /// The key for a new line in a text, if there is one that is sure not to send anything. In a document that is Return, and everywhere else in a native app
    /// it is Return with Option. On a web page no key means the same everywhere, and in a shell each of them runs what is written there.
    static func lineKey(in field: Control, on screen: Screen) -> String? { !field.isText || field.isWeb ? nil : isDocument(field, on: screen) ? "return" : "new line" }

    /// Whether a button only takes away what lies on top of a page: "Close ad", "No thanks", "\u{D7}".
    package static func uncovers(_ name: String) -> Bool {
        let words = Speech.plain(name), closes: Set = ["close", "dismiss", "hide", "skip"]
        // A cross isn't a word, but everybody knows what it does.
        guard let first = words.first, let last = words.last else { return ["\u{D7}", "\u{2715}", "\u{2716}", "\u{2A2F}", "\u{274C}"].contains(name.trimming(" ")) }
        // "Close subscription banner", "Popup close".
        return uncovering.contains(words) || words.starts(with: ["no", "thanks"]) && givesUp.isDisjoint(with: words) || closes.contains(first) && covers.contains(last)
            || closes.contains(last) && words.dropLast().allSatisfy(covers.contains)
    }

    /// Whether a button says no to what lies on top of a page, when that asks for cookies or tracking. Anywhere else "Reject all" can throw out what others have suggested for a
    /// text, and "Decline" can hang up on somebody or turn down an invitation to "Budget tracking".
    package static func turnsDown(_ name: String, in texts: [String]) -> Bool {
        let all = Speech.plain(name), words = Array(all.first == "i" ? all[1...] : all[...])
        guard let first = words.first, refusing.contains(words) || refuses.contains(first) && words.dropFirst().allSatisfy(refused.contains)
                || words.contains("only") && first != "allow" && !needed.isDisjoint(with: words) && words.allSatisfy(needed.union(aroundNeeded).contains) else { return false }
        return texts.map { Set(Speech.plain($0)) }.contains {
            !$0.isDisjoint(with: ["cookie", "cookies", "consent", "tracking", "trackers"]) && !$0.isDisjoint(with: ["we", "us", "our", "site", "website", "partners", "device", "browser"])
        }
    }

    /// Whether what lies on top asks back before something of theirs is gone: "Close this? Your changes will be lost." That is for them to answer, whatever its buttons are called.
    package static func asksBack(_ texts: [String]) -> Bool {
        let words = Speech.plain(texts.joined(separator: " "))
        return !losing.isDisjoint(with: words) && !theirs.isDisjoint(with: words) || warnings.contains { contains(words, $0) }
    }

    /// Whether the closing itself would be a yes: "By closing this banner you agree to our use of cookies".
    package static func agreesByClosing(_ texts: [String]) -> Bool {
        let words = Speech.plain(texts.joined(separator: " "))
        return ["by closing", "by dismissing", "if you close"].contains { contains(words, Speech.plain($0)) }
    }

    /// Whether pressing the main button of a box only ends what somebody has filled in. "Print" and "Delete" do more than that.
    static func onlyEnds(_ button: Control) -> Bool {
        let words = Speech.plain(button.name)
        guard let first = words.first, !asksPhrases.contains(where: { contains(words, $0) }), !Tongues.isDeed(words) else { return false }
        return agrees.contains(first) || !asksFirst.contains(first) && !waitsFirst.contains(first)
    }

    static func contains(_ words: [String], _ phrase: [String]) -> Bool {
        words.count >= phrase.count && (0...(words.count - phrase.count)).contains { Array(words[$0..<($0 + phrase.count)]) == phrase }
    }

    /// The person may only confirm by saying what they are confirming, such as "send it". A bare "yes" could come from a video. "Send it to Theo" and
    /// "delete the other one" aren't a yes either, because they say something the question didn't.
    public static func confirms(_ text: String, _ step: Step) -> Bool {
        let said = Speech.plain(text), deeds = deeds(of: step)
        guard !refuses(text), Speech.addsNothing(said, to: Set(names(of: step).flatMap(Speech.plain) + deeds.joined())) else { return false }
        guard let verb = Speech.order(in: said).first else { return false }
        return Speech.saysGo(said) || deeds.contains { $0.isSubset(of: said) && ($0.contains(verb) || Speech.pressing.contains(verb)) }
    }

    /// Whether these words are about doing this, even when they are no yes to it: "delete the other one".
    static func isAbout(_ text: String, _ step: Step) -> Bool { deeds(of: step).contains { $0.isSubset(of: Speech.plain(text)) } }

    /// Everything the question about a step mentions.
    static func names(of step: Step) -> [String] { [step.control?.name ?? "", step.name] + step.about }

    /// The words that say what a step does. One of these sets has to be complete.
    private static func deeds(of step: Step) -> [Set<String>] {
        if case .key(let key) = step.action { return [Set(Speech.plain(key))] + (key == "return" ? [["enter"]] : []) }
        if case .set(_, let value) = step.action, step.control?.kind == .checkbox { return [["turn", value], ["switch", value]] }
        let name = Speech.plain(step.control?.name ?? "")
        guard let verb = name.first else { return [] }
        return (agrees.contains(verb) ? [] : [[verb]]) + (name.count > 1 ? [Set(name)] : [])
    }

    /// Words that count as a yes to this step, for telling people what to say: "delete it".
    public static func yes(to step: Step) -> String {
        let name = Speech.plain(step.control?.name ?? "")
        // Nobody says "shut it" for "Shut Down", or "reply it".
        guard let verb = name.first, asksFirst.union(waitsFirst).contains(verb), !agrees.contains(verb), verb != "reply", !refuses(verb + " it"), !["down", "out", "up", "off"].contains(name.dropFirst().first) else { return "do it" }
        return verb + " it"
    }

    /// What only they can fill in before a site lets them in: their password, who they are on a page for signing in, or the code that they are sent after that.
    static func signIn(on screen: Screen) -> Control? {
        if let secret = screen.controls.first(where: { $0.isSecret && $0.isSeen }) { return secret }
        let fields = screen.controls.filter { $0.isWeb && $0.kind == .field && $0.isSeen && $0.isEnabled && !$0.looksUp }
        return fields.first { asksForCode($0.name) } ?? (isForSigningIn(screen.window) || isForSigningIn(screen.dialog) ? fields.first : nil)
    }

    static func isSigningIn(on screen: Screen) -> Bool { signIn(on: screen) != nil }

    /// Whose page an address is, for somebody who is about to sign in there: "larkmail.com" for "https://login.larkmail.com/in?next=home". A copy can put any name in front of its own, so that isn't in it.
    static func site(of address: String) -> String? {
        guard let start = address.firstRange(of: "://"), ["http", "https"].contains(address[..<start.lowerBound].lowercased()) else { return nil }
        let host = address[start.upperBound...].prefix { !"/?#\\".contains($0) }.split(separator: "@", omittingEmptySubsequences: false).last?.split(separator: ":").first ?? "", parts = host.lowercased().split(separator: ".")
        guard parts.count > 1 else { return nil }
        // Numbers have no names in them. And nobody is called "co.uk".
        let count = parts.allSatisfy { $0.allSatisfy(\.isNumber) } ? parts.count : parts[parts.count - 1].count == 2 && parts[parts.count - 2].count < 4 ? 3 : 2
        return parts.suffix(count).joined(separator: ".")
    }

    /// "Sign in - Norwind" and "Norwind Login", but not "How to log in to your account".
    static func isForSigningIn(_ title: String) -> Bool {
        Clues.parts(of: title).contains { part in
            let words = Speech.plain(part)
            guard let first = words.first, !aboutSigningIn.contains(first) else { return false }
            return signsIn.contains { words.starts(with: $0) || words.suffix($0.count).elementsEqual($0) }
        }
    }

    /// "Enter the 6-digit code", but not "Promo code": there has to be nothing in it that such a code has nothing to do with. A password that they let the page show
    /// is in an ordinary field.
    static func asksForCode(_ name: String) -> Bool {
        let words = Speech.plain(name)
        return words.contains(where: codes.contains) && words.allSatisfy { codes.contains($0) || aroundCodes.contains($0) || $0.allSatisfy(\.isNumber) }
    }

    public static func refuses(_ text: String) -> Bool {
        let words = Speech.plain(text)
        // Also as the answer to "Leave Page?"
        return words == ["n"] || contains(words, ["leave", "it"]) || words.contains { ["no", "nope", "nah", "dont", "cancel", "stop", "wait", "never", "not"].contains($0) }
    }
}
