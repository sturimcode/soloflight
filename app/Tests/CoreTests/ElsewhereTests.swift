import Testing
@testable import Core

/// Where things are that aren't in front, as far as plain code can say.
@Suite struct ElsewhereTests {
    static let apps = ["Calendar", "Finder", "Google Chrome", "Messages", "Notes", "Safari", "System Settings"]

    static let letter = Screen(version: 1, app: "TextEdit", bundle: "com.apple.TextEdit", window: "Letter.txt", windowID: 1,
                               controls: [Control(id: 1, kind: .field, name: "Document", value: "Dear Nora"), Control(id: 2, kind: .button, name: "Share")],
                               commands: [command(3, "Find…", under: "Edit > Find"), command(4, "Bold", under: "Format > Font")])
    static func command(_ id: Int, _ name: String, under menu: String) -> Control {
        var out = Control(id: id, kind: .command, name: name, part: .menuBar)
        out.under = menu
        return out
    }

    /// `madeUp` are the words no dictionary knows.
    func clues(_ said: String, open: [Open] = [], on screen: Screen = Self.letter, madeUp: Set<String> = []) -> Clues {
        Clues(said, among: Clues.Words(screen, apps: Self.apps), apps: Self.apps, open: open, isWord: { !madeUp.contains($0.lowercased()) })
    }

    @Test(arguments: [("look up a recipe for banana bread", ["recipe", "banana", "bread"]), ("find Nora in the letter", []), ("make it bold", []), ("share this", []), ("open my notes", []),
                      ("open Fernwork's page", ["Fernwork"]), ("okay, thank you", []), ("go to the tab with the tides", ["tides"])] as [(String, [String])])
    func wordsThatShowNowhere(_ said: String, _ nowhere: [String]) { #expect(clues(said).nowhere == nowhere) }

    /// Names have a capital letter, and so has the first word of a sentence, and what is written in capitals is mostly just short.
    @Test(arguments: [("tell Theo that Fernwork is down", ["Theo", "Fernwork"]), ("Bread and milk. Butter too", []), ("I want the live TV, the thing with the red dot", []), ("open the BBC", ["BBC"]),
                      ("send Nora the PDF", []), ("write to Theo", ["Theo"])] as [(String, [String])])
    func namesThatShowNowhere(_ said: String, _ names: [String]) { #expect(clues(said).names == names) }

    @Test(arguments: [("open my Fernwork and pay the bill", "Fernwork"), ("could you go to the Marsh Island site", "Marsh Island"), ("log in to Larkspur, please", "Larkspur"), ("open Notes", nil), ("open Google Chrome", nil),
                      ("open the tickets folder", nil), ("tell Theo to call me", nil), ("make this Bold", nil)])
    func whatNoAppIsCalled(_ said: String, _ name: String?) { #expect(clues(said).unknown == name) }

    /// Only what they want opened itself can be a site. In small letters, any word can be the name of one.
    @Test(arguments: [("open my Fernwork and pay the bill", "Fernwork"), ("open the Fernwork website", "Fernwork"), ("go to the New York Times, please", "New York Times"), ("open Harbor Bank. Then pay the bill", "Harbor Bank"),
                      ("open the Fernwork letter", nil), ("open the Fernwork folder", nil), ("open Notes", nil), ("open amazon and look for a lamp", "amazon"), ("go to amazon prime video", "amazon prime video"),
                      ("check fernwork", "fernwork"), ("show me the garden", nil), ("show me fernwork", "fernwork"), ("open my fernwork orders", nil), ("open it", nil), ("make this bold", nil), ("go to the bold part", nil), ("open the tickets folder", nil), ("go to the top", nil),
                      ("go to the next page", nil), ("open the last one", nil), ("go back to the tab with the garden", nil), ("open the chat with Theo", nil), ("open the letter from the school", nil)] as [(String, String?)])
    func whatMayBeASite(_ said: String, _ name: String?) { #expect(clues(said, madeUp: ["fernwork"]).site == name) }

    @Test(arguments: [("open my packing list", ["packing list", "packing"]), ("open the Fernwork letter, please", ["Fernwork letter", "Fernwork"]), ("open Fernwork", ["Fernwork"]), ("open the tickets folder", ["tickets folder", "tickets"]),
                      ("go to the top", []), ("open my notes", []), ("write to Theo", [])] as [(String, [String])])
    func whatAFileMayBeCalled(_ said: String, _ names: [String]) { #expect(clues(said).opened == names) }

    /// Many type without capital letters, and speech often comes that way too. What no dictionary knows is a name then, unless it is only a slip of the finger.
    @Test func whatNoDictionaryKnowsIsAName() {
        let small = clues("open my fernwork and go to my message with theo", madeUp: ["fernwork", "theo"])
        #expect(small.names == ["fernwork", "theo"] && small.unknown == "fernwork")
        let slip = clues("open my calandar", madeUp: ["calandar"])
        #expect(slip.nowhere.isEmpty && slip.names.isEmpty && slip.site == nil && slip.opened.isEmpty && clues("open my mesages and tell Theo", madeUp: ["mesages"]).names == ["Theo"])
        // Short ones are mostly shortened words.
        #expect(clues("attach my cv to it", madeUp: ["cv"]).names.isEmpty && clues("open the bbc", madeUp: ["bbc"]).unknown == "bbc")
        // And in a name that is written like one, nothing is taken for a slip: Notes is an app, but Nates is somebody.
        #expect(clues("write to Nates", madeUp: []).names == ["Nates"])
    }

    /// Whoever wants two things wants the first one first, so where the second one is doesn't matter yet. A name in front, or a reason, is nothing to do.
    @Test(arguments: [("show me my loans, and then go to Taskbarn and star the chat", "show me my loans,"), ("look up a dumpling recipe and open the Kettlewise one", "look up a dumpling recipe"),
                      ("close this and open my Fernwork", "close this"), ("pay the bill at Harbor Bank, after that open the lease", "pay the bill at Harbor Bank,"), ("Scroll down. Then click on Larkspur", "Scroll down."),
                      ("when does it close, and then open my calendar", "when does it close,"), ("go to Taskbarn, open the chat with Theo", "go to Taskbarn,"),
                      ("taskbarn, open the chat with olu", nil), ("On the Fernwork page, show me the orders", nil), ("go ahead and open Fernwork", nil), ("okay, now open Fernwork", nil),
                      ("I left my card in the taxi. Open Harbor Bank", nil), ("tell Theo and Nora that it's fine", nil), ("open the box and whisker chart", nil), ("find the next one", nil), ("", nil), ("and", nil), ("open", nil)])
    func whatTheyWantFirst(_ said: String, _ first: String?) { #expect(Speech.first(of: said) == first ?? said) }

    /// The name of a site can stand anywhere, and then it is all of the name that counts.
    @Test func namesInOnePiece() {
        func named(_ said: String) -> [String] { clues(said, madeUp: ["fernwork", "norwind", "olu"]).named }
        #expect(named("show me the grades on the Fernwork School page") == ["Fernwork School"])
        #expect(named("I have to move my trip. It's with Norwind, the train people") == ["Norwind"])
        #expect(named("find the horoscope in the Harbour Courier. Theo sent it") == ["Harbour Courier"])
        #expect(named("is it warm in Kessler Falls") == ["Kessler Falls"] && named("make it bold").isEmpty && named("find Nora in the letter").isEmpty)
        // What they begin with, when that says nothing about what to do. A first sentence that is one says it.
        #expect(named("sawdust corner. theres a thread about glue") == ["sawdust corner"] && named("fernwork, open the chat with theo") == ["fernwork"])
        #expect(named("garden school - whats for lunch on wednesday") == ["garden school"] && named("the landlord's mail, archive it").isEmpty)
        #expect(named("look for glue. there's a thread about it").isEmpty && named("sawdust corner").isEmpty && named("letter, make it bold").isEmpty && named("").isEmpty)
    }

    /// Everybody has hundreds of files called something with "jpg".
    @Test func whatAFileIsCalled() {
        for name in ["packing list", "2026 lease", "Letter", "heat pump jpg"] { #expect(Clues.isName(name), "\(name)") }
        for words in ["jpg", "photos", "the lease", "lease for the flat", "open", "", "jpg of the heat pump"] { #expect(!Clues.isName(words), "\(words)") }
    }

    /// Every app has a menu called "View", and that is no reason to look for Viewtube there. And a name can be said in two words.
    @Test func aNameIsNotJustLikeAnother() {
        let film = Screen(version: 1, app: "Mail", window: "Inbox", controls: [Control(id: 1, kind: .button, name: "Receipt")], commands: [Self.command(2, "Zoom In", under: "View")])
        #expect(clues("open Viewtube", on: film).site == "Viewtube" && clues("open viewtube", on: film, madeUp: ["viewtube"]).site == "viewtube" && clues("open my receipts", on: film).site == nil)
        #expect(clues("find Theo's mails", on: Screen(version: 1, app: "Mail", controls: [Control(id: 1, kind: .row, name: "Theo Brandt")])).nowhere.isEmpty)
        let apps = ["FaceTime", "TextEdit"], here = Clues("open Face Time and call Nora", among: Clues.Words(film, apps: apps), apps: apps)
        #expect(here.site == nil && here.unknown == nil && here.names == ["Nora"] && Clues("open Text Edit", among: Clues.Words(film, apps: apps), apps: apps).site == nil)
    }

    /// In "press Send" nothing is named, and in "put Nora in bold" something shows.
    @Test(arguments: [("find my horoscope", true), ("look up train times to Oslo", true), ("open my Fernwork", true), ("press Send", false), ("put Nora in bold", false), ("go on", false), ("", false)])
    func whetherAllOfItIsSomewhereElse(_ said: String, _ isSo: Bool) { #expect(clues(said).isElsewhere == isSo) }

    /// What it stands for decides whether it is looked for in an app, and only what the model knows as a site is one when it is an ordinary word.
    @Test func whatANameStandsFor() {
        let site = Aside.Kind([0: 0.6, 1: 0.2, 2: 0.1, 3: 0.1]), person = Aside.Kind([3: 0.9, 0: 0.1]), none = Aside.Kind([:]), unread = Aside.Kind([3: 0.6, 0: 0.2], rest: 0.2)
        #expect(abs(site.isSite - 0.8) < 0.001 && abs(site.isInApps - 0.1) < 0.001 && abs(person.isInApps - 0.9) < 0.001 && none.isInApps == 1 && none.isSite == 0 && abs(unread.isInApps - 0.6) < 0.001)
        // It could be a place, a day or a song, so nobody knows that name.
        #expect(abs(Aside.Kind([4: 0.35, 0: 0.3, 5: 0.2, 6: 0.15]).isInApps - 0.35) < 0.001)
    }

    @Test func aSiteThatIsOpenAlreadyIsNotOpenedAgain() {
        let page = Open(app: "Safari", title: "Messages | Fernwork"), other = Open(app: "Safari", title: "Pricing | Fernwork"), home = Open(app: "Safari", title: "(3) Fernwork"), tides = Open(app: "Safari", title: "Tide times")
        func door(_ open: [Open]) -> Door { Aside.way(to: "Fernwork", open: open).door }
        #expect(door([tides, page]) == .window(page) && door([page, other]) == .web("Fernwork") && door([page, other, home]) == .window(home) && door([tides]) == .web("Fernwork"))
        #expect(Aside.way(to: "Fernwork", open: []).name == "web: Fernwork" && Aside.way(to: "Fernwork", open: [home]).name == "window: (3) Fernwork")
        // Wherever they are on a site, only its first page begins with its name.
        let first = Open(app: "Safari", title: "(2) Fernwork - Find help for any job")
        #expect(door([page, first, other]) == .window(first) && door([page, first, home]) == .window(home) && door([first, first]) == .window(first))
        #expect(Aside.way(to: "7 Cups", open: [Open(app: "Safari", title: "Rooms | 7 Cups"), Open(app: "Safari", title: "7 Cups: talk to somebody")]).name == "window: 7 Cups: talk to somebody")
    }

    /// "Go back to my letter": all of it is in the title of another window, and none of it shows here. So "Back" is hardly what they mean.
    @Test func whatIsOnlyInAnotherTitleIsThere() {
        let page = Open(app: "Safari", title: "Your orders | Fernwork"), notes = Open(app: "Notes", title: "Kitchen plans")
        #expect(clues("go back to the tab with my orders", open: [notes, page]).isInTitle && clues("the kitchen plans", open: [page, notes]).isInTitle)
        // Some of it is something else, some of it is here, or nothing of the kind is open.
        #expect(!clues("the kitchen measurements", open: [page, notes]).isInTitle && !clues("bold orders", open: [page]).isInTitle && !clues("my orders", open: [notes]).isInTitle && !clues("go back", open: [page]).isInTitle)
    }

    /// The name of a site stands at the top of all its pages, and their titles say it, too.
    @Test func aDoorKnowsWhatItHasOpened() {
        let orders = Door.window(Open(app: "Safari", title: "Your orders | Fernwork - Google Chrome")), site = Door.web("Fernwork")
        #expect(site.hasOpened("Fernwork") && site.hasOpened("fernwork.") && orders.hasOpened("Fernwork") && orders.hasOpened("Your orders") && Door.window(Open(app: "Mail", title: "Inbox: Dale")).hasOpened("Inbox"))
        #expect(!site.hasOpened("Fernwork help") && !site.hasOpened("") && !orders.hasOpened("Orders") && !orders.hasOpened("Messages") && !Door.files("Budget").hasOpened("Budget"))
        // A word with a hyphen is one word.
        #expect(!Door.window(Open(app: "Safari", title: "Sign-up")).hasOpened("Sign"))
    }

    @Test func whatIsOpenElsewhereCountsWhenItsTitleHasTheirWords() {
        let tides = Open(app: "Safari", title: "Tide times | Marsh Island"), island = Open(app: "Safari", title: "Hotels | Marsh Island"), mail = Open(app: "Mail", title: "Inbox")
        #expect(clues("back to the tide times", open: [mail, island, tides]).open == [tides])
        // The one with more of their words comes first.
        #expect(clues("the tide times on Marsh Island", open: [mail, island, tides]).open == [tides, island])
        #expect(clues("make it bold", open: [mail, island, tides]).open.isEmpty)
        #expect(clues("the tide times", open: [tides, tides]).open == [tides])
        #expect(clues("the tide", open: (1...5).map { Open(app: "Safari", title: "Tide \($0)") }).open.count == 3)
        // The opening hours of one place are no use for those of another.
        let hours = Open(app: "Safari", title: "Opening hours | Tarn Library")
        #expect(clues("look up the opening hours of the pool on Garnet Street", open: [hours]).open.isEmpty && clues("the opening hours of the Tarn Library", open: [hours]).open == [hours])
    }

    @Test func aNameSaysWhatTheyWanted() {
        #expect(Clues.areAll("find my horoscope", in: "horoscope") && !Clues.areAll("find my horoscope and open the first one from the Courier", in: "horoscope"))
        #expect(Clues.areAny("go to my message with Theo", in: "Messages, 1 unread") && !Clues.areAny("go to my message with Theo", in: "Forgot your password?"))
        // Where nothing is named, nothing is in any name.
        #expect(!Clues.areAll("open it", in: "Open") && !Clues.areAny("open it", in: "Open"))
    }

    /// A browser completes the address of a page they have been on. Otherwise it only looks their words up.
    @Test(arguments: [("horoscope", "https://findwell.example/search?q=horoscope&client=x", true), ("tide times", "https://findwell.example/search?client=x&q=tide+times#top", true),
                      ("wine out of a shirt", "https://findwell.example/?q=wine%20out%20of%20a%20shirt", true), ("caf\u{E9}", "https://findwell.example/?q=caf%C3%A9", true), ("Fernwork", "https://fernwork.example/", false),
                      ("Fernwork", "https://fernwork.example/start?from=fernwork.example", false), ("horoscope", "", false), ("100%", "https://findwell.example/?q=100%", true)])
    func aBrowserMayOnlyHaveLookedForIt(_ words: String, _ address: String, _ isSo: Bool) {
        var screen = Self.letter
        screen.address = address
        #expect(Door.web(words).onlyFound(on: screen) == isSo)
    }

    @Test func theFinderAlwaysListsAndAWindowNeverDoes() {
        #expect(Door.files("guest list").onlyFound(on: Self.letter) && !Door.window(Open(app: "Safari", title: "Tides")).onlyFound(on: Self.letter))
    }

    @Test(arguments: [("open Fernwork", true), ("go to Fernwork", true), ("take me to the tide times", true), ("log me in to Larkspur", true), ("go back to my letter", true), ("back to my letter", true), ("ok, back to the list please", true), ("switch over to my letter", true), ("push it back to Friday", false), ("move back to the left", false), ("find my horoscope", false), ("what is the tide", false), ("go away", false)])
    func whoeverWantsItOpenIsNotDoneWithAList(_ said: String, _ isSo: Bool) { #expect(Speech.wantsOpen(said) == isSo) }

    // MARK: The second question

    /// Every example has to end in something that could really be an answer there.
    @Test func theExamplesOnlyUseWhatCanBeSaid() {
        let turns = Aside.lesson.components(separatedBy: Lesson.asks).dropFirst(), apps = ["Calendar", "Clock", "FaceTime", "Maps", "Messages", "Music", "Notes", "Photos", "Reminders"]
        #expect(turns.count == 46)
        for turn in turns {
            let parts = turn.components(separatedBy: Lesson.answers)
            guard parts.count == 2, let said = parts[0].components(separatedBy: "They say: \"").last?.dropLast(), let answer = parts[1].components(separatedBy: Lesson.ends).first else { Issue.record("\(turn)"); continue }
            let open = parts[0].split(separator: "\n").filter { $0.hasPrefix("Also open: ") }.compactMap { line in line.split(separator: "\"").last.map { Open(app: "", title: String($0)) } }
            #expect(Aside.answers(to: String(said), apps: apps, open: open).contains { $0.text == answer }, "\(answer)")
        }
    }

    /// Whoever wants the ebay page doesn't care which browser that takes.
    @Test func aBrowserIsOnlyTheWayToTheWeb() {
        let web = Aside.Place.door(.web("ebay"))
        func joined(_ said: String, _ places: [(Aside.Place, Double)]) -> [String] { Aside.joined(places.map { ($0.0, "\($0.0)", $0.1) }, said: said).map { "\($0.place) \(Int(($0.chance * 100).rounded()))" } }
        #expect(joined("pull up my ebay bids", [(web, 0.5), (.app("Safari"), 0.25), (.app("Mail"), 0.2)]) == ["\(web) 75", "\(Aside.Place.app("Mail")) 20"])
        // They have asked for the browser itself, or there is nothing on the web in question.
        #expect(joined("open Safari and get me ebay", [(web, 0.5), (.app("Safari"), 0.25)]) == ["\(web) 50", "\(Aside.Place.app("Safari")) 25"])
        // The web doesn't know what "this" is, but it knows what is on this week.
        let pointing = Aside.Place.door(.web("can I get this in Spanish")), week = Aside.Place.door(.web("ferry times this week")), theirs = Aside.Place.door(.web("their menu")), cats = Aside.Place.door(.web("why cats lick their paws"))
        #expect(joined("can I get this in Spanish", [(pointing, 0.7), (.here, 0.2)]) == ["\(Aside.Place.here) 90"] && joined("send this to my printer", [(pointing, 0.7)]) == ["\(Aside.Place.here) 70"])
        #expect(joined("look up ferry times this week", [(week, 0.7), (.here, 0.2)]) == ["\(week) 70", "\(Aside.Place.here) 20"])
        #expect(joined("show me their menu", [(theirs, 0.7), (.here, 0.2)]) == ["\(Aside.Place.here) 90"] && joined("look up why cats lick their paws", [(cats, 0.7)]) == ["\(cats) 70"])
        #expect(joined("go online", [(.app("Safari"), 0.6), (.here, 0.3)]) == ["\(Aside.Place.app("Safari")) 60", "\(Aside.Place.here) 30"])
    }

    /// "Open my heron photos": there is a folder with just that name, and an app that only has half of it.
    @Test func aFileWithTheWholeNameIsMeantRatherThanAnAppWithHalfOfIt() {
        let files = Aside.Place.door(.files("heron photos")), app = Aside.Place.app("Photos")
        func joined(_ file: String?) -> [Aside.Place] { Aside.joined([(app, "", 0.7), (files, "", 0.2)], said: "open my heron photos", file: file.map { ("heron photos", $0) }).map(\.place) }
        #expect(joined("Heron photos") == [files] && joined("Heron pictures") == [app, files] && joined("Photos") == [app, files] && joined(nil) == [app, files])
        // The search has stopped at the app, so the folder isn't among the places yet.
        let sure = Aside.joined([(app, "", 0.6), (.app("Finder"), "", 0.3)], said: "open my heron photos", file: ("heron photos", "Heron photos"))
        #expect(sure.map(\.place) == [files] && sure.first?.name == "files: heron photos" && abs((sure.first?.chance ?? 0) - 0.9) < 0.001)
    }

    /// Every file is in the Finder, so that is no answer to where one of them is.
    @Test func theFinderIsOnlyTheWayToTheirFiles() {
        let files = Aside.Place.door(.files("lake house keys")), finder = Aside.Place.app("Finder")
        func joined(_ said: String, _ places: [Aside.Place], _ file: String? = nil) -> [Aside.Place] { Aside.joined(places.map { ($0, "", 0.4) }, said: said, file: file.map { ("lake house keys", $0) }).map(\.place) }
        #expect(joined("find the lake house keys", [finder, files]) == [files] && joined("find the lake house keys", [finder, .here], "Lake house keys.txt") == [.here, files])
        // They have asked for the Finder itself, or nobody knows of any file.
        #expect(joined("look for the lake house keys in the Finder", [finder, files]) == [finder, files] && joined("show me what I downloaded", [finder, .here]) == [finder, .here])
    }

    /// A search engine doesn't know who "he" is. Whoever asks that means somebody in front of them.
    @Test func whoHeIsOnlyShowsHere() {
        for said in ["is he married", "What's her phone number?", "when is he coming", "how much does she want for it", "ok, where was his office"] { #expect(Speech.asksAboutSomebody(said), "\(said)") }
        for said in ["how old was Einstein when he died", "what did the mayor say in his speech", "tell her I'm late", "is it open", "why do they drive on the left", "what is the last ferry"] { #expect(!Speech.asksAboutSomebody(said), "\(said)") }
        let web = Aside.Place.door(.web("is he married")), contacts = Aside.Place.app("Contacts")
        func joined(_ said: String, _ places: [(Aside.Place, Double)]) -> [Aside.Place: Double] { Dictionary(uniqueKeysWithValues: Aside.joined(places.map { ($0.0, "", $0.1) }, said: said).map { ($0.place, $0.chance) }) }
        #expect(joined("is he married", [(web, 0.75), (.answer, 0.25)]) == [.answer: 1] && joined("is he married", [(web, 0.75), (contacts, 0.25)]) == [.answer: 0.75, contacts: 0.25])
        #expect(joined("is Theo married", [(web, 0.75), (.answer, 0.25)]) == [web: 0.75, .answer: 0.25])
        // The first thing they want is something else.
        #expect(joined("look up the ferry and then tell me if he is late", [(web, 1)]) == [web: 1])
    }

    /// The tab in front is not somewhere else, whatever the browser puts behind its title.
    @Test func whatIsInFrontIsNotElsewhere() {
        func isInFront(_ title: String, _ window: String, app: String = "Google Chrome") -> Bool { Open(app: app, title: title).isInFront(on: Screen(version: 1, app: "Google Chrome", window: window)) }
        #expect(isInFront("Tides - Marsh Island", "Tides - Marsh Island - Google Chrome - Sam") && isInFront("Tides", "Tides"))
        #expect(!isInFront("Tides", "Tides - Marsh Island - Google Chrome") && !isInFront("Tides", "Tides", app: "Safari"))
    }

    /// Whoever says that it is here means this window.
    @Test func whatTheySayIsHereIsHere() {
        for said in ["find Theo in here", "there was one from the magazine, further down", "make everything on this page bigger", "is there a wifi page in here?", "the one up there", "close that ad along the bottom", "it has a dark setting on the side I think",
                     "the little x at the very top"] { #expect(Speech.saysHere(said), "\(said)") }
        for said in ["is there a pharmacy near here", "who plays the mother in this film", "come here", "look up the ferry", "how do I get down", "put this in a folder", "why do they drive on the left in Britain", "who is at the top of the league"] { #expect(!Speech.saysHere(said), "\(said)") }
    }

    /// Nobody can look up "they" or "it", unless the question says more than that.
    @Test func whatItIsAboutOnlyShowsHere() {
        for said in ["how long do they live", "who made this", "when does it open?", "what does that mean", "how much is it", "so what are they called", "what does it say for Aries", "does it say anything about the ferry",
                     "what percentage of this is written in Python", "how many people have watched these", "what are their hours", "where do I sign up for their emails", "what's on their menu", "how much is their shipping",
                     "is there a link to their shop", "how do I get to their office"] { #expect(Speech.asksAboutThis(said), "\(said)") }
        for said in ["why do they drive on the left in Britain", "how long does it take to boil an egg", "how do they make cheese", "how long do puffins live", "find it", "is it raining in Oslo", "what's on this week", "is the museum open this Friday",
                     "how do birds find their way", "why do cats lick their paws", "how did the Beatles get their name", "open their menu"] { #expect(!Speech.asksAboutThis(said), "\(said)") }
        let web = Aside.Place.door(.web("how long do they live"))
        #expect(Aside.joined([(web, "", 0.75), (.answer, "", 0.25)], said: "how long do they live").map(\.place) == [.answer])
    }

    /// "Go back to the letter to Theo" next to a chat with Theo: his name shows here, and still nothing here is that letter.
    @Test func allOfItIsOnlyInThatTitle() {
        let letter = Open(app: "TextEdit", title: "Letter to Theo.rtf"), other = Open(app: "Safari", title: "Tides")
        func screen(_ names: [String]) -> Screen { Screen(version: 1, app: "Safari", bundle: "safari", window: "Messages", windowID: 3, controls: names.enumerated().map { Control(id: $0, kind: .link, name: $1) }) }
        let chat = clues("go back to the letter to Theo", open: [other, letter], on: screen(["Theo Brandt", "Priya"])), here = clues("go back to the letter to Theo", open: [other, letter], on: screen(["Theo Brandt", "Letters to Theo"]))
        #expect(chat.isInTitle && !chat.isElsewhere && !chat.isOneHere && chat.open == [letter])
        #expect(!here.isInTitle && here.isOneHere)
        // Only a part of it is in the title.
        #expect(!clues("go back to the long letter to Theo", open: [letter], on: screen(["Theo Brandt"])).isInTitle)
        // "News" shows here, and Hacker News is still something else.
        let news = clues("open Hacker News", on: screen(["News", "Hacker spaces"])), notes = clues("open the letter from Theo", on: screen(["Theo"]))
        #expect(news.called == "Hacker News" && !news.isOneHere && notes.called == nil)
    }

    /// The window has been read and doesn't say it, so it can't be the place to look for the answer.
    @Test func whatTheWindowDoesNotSayIsOnTheWeb() {
        let web = Aside.Place.door(.web("who wrote The Old Man and the Sea")), said = "who wrote The Old Man and the Sea"
        let all = Aside.joined([(web, "web", 0.54), (.answer, "answer", 0.15), (.nothing, "nothing", 0.1)], said: said, isNotHere: true), none = Aside.joined([(.answer, "answer", 0.6), (.nothing, "nothing", 0.4)], said: said, isNotHere: true)
        #expect(all.map(\.place) == [web, .nothing] && abs(all[0].chance - 0.69) < 0.001 && none.map(\.place) == [.nothing])
        #expect(Aside.joined([(web, "web", 0.54), (.answer, "answer", 0.15)], said: said).map(\.place) == [web, .answer])
    }

    /// "Facebook" at the bottom of a shop leads to what the shop has there.
    @Test(arguments: [("https://www.facebook.com/fernwork", "https://fernwork.com/", true), ("https://www.facebook.com/", "https://fernwork.com/", false), ("https://www.facebook.com?ref=1", "https://fernwork.com/", false),
                      ("https://help.fernwork.com/start", "https://www.fernwork.com/a", false), ("/start", "https://fernwork.com", false), ("mailto:sam@fernwork.com", "https://fernwork.com", false), ("https://x.com/fernwork", "", false)])
    func aLinkIntoAnotherSite(_ link: String, _ page: String, _ isInside: Bool) { #expect(Clues.isInside(link, from: page) == isInside) }

    @Test(arguments: [("https://fernwork.com/orders", "https://fernwork.com/", true), ("https://fernwork.com/#top", "https://fernwork.com/", false), ("https://fernwork.com/a", "https://fernwork.com/a#b", false),
                      ("javascript:void(0)", "https://fernwork.com/", false), ("mailto:sam@fernwork.com", "https://fernwork.com/", false), ("https://fernwork.com/a", "", false)])
    func aLinkToAnotherPage(_ link: String, _ page: String, _ isPage: Bool) { #expect(Clues.isPage(link, besides: page) == isPage) }

    /// A page of results has many more links on it than results: other searches, a preview of everything, and what one of the sites consists of.
    @Test func whatWasFoundNeedNotBeTheLongestList() {
        func link(_ id: Int, _ name: String, _ list: Int, width: Double, under: String = "") -> Control {
            var link = Control(id: id, kind: .link, name: name, box: Box(x: 100, y: 40 * Double(id), width: width, height: 20))
            (link.isWeb, link.list, link.under) = (true, list, under)
            return link
        }
        let rest = (20..<40).map { link($0, "Related \($0)", 0, width: 200) }, sites = [link(3, "Larkspur Larkspur https://larkspur.example", -7, width: 250), link(4, "Larkspur - Wikipedia", -7, width: 250)]
        let others = [link(1, "Larkspur preview", 0, width: 400), link(2, "Larkspur deals", -7, width: 250, under: "Sponsored")]
        var screen = Screen(version: 1, window: "Larkspur - Search", controls: others + sites + rest)
        #expect(Page.found("Larkspur", on: screen)?.id == 3 && Page.found("Tides", on: screen) == nil)
        // Whoever counts them means the results too, and on any other page that has a few headlines nobody knows.
        for (address, first) in [("https://example.com/search?q=larkspur&hl=en", [3]), ("https://example.com/larkspur?page=2", []), ("https://example.com/search?q=tides", [])] as [(String, [Int])] {
            screen.address = address
            #expect(Page.counted(in: "open the first result", on: screen).compactMap(\.control) == first, "\(address)")
        }
    }

    /// Right after an answer, these go on from it.
    @Test func whatGoesOnFromTheQuestionBefore() {
        for said in ["what about Friday", "and the first man", "but how about the other one", "okay and the one before that", "um, and for a block comment"] { #expect(Speech.asksOn(said), "\(said)") }
        for said in ["and close it", "and then open Fernwork", "and go back to my letter", "and", "the first man", "what do they want"] { #expect(!Speech.asksOn(said), "\(said)") }
        #expect(Speech.goesOn("what do they want") && Speech.goesOn("is she married") && !Speech.goesOn("when does the museum open"))
    }

    /// Whatever stands in it, it is one question. With another one after it, or with something to do, it isn't.
    @Test func aNameWithAnAndInItIsOneThing() {
        for said in ["who wrote The Old Man and the Sea", "what's the weather and traffic like", "and how do I get from Oslo to Bergen and back?"] { #expect(Speech.isOneQuestion(said), "\(said)") }
        for said in ["is it late and is it far", "what does it say and then close it", "who is that, and what does he want", "what about bread and butter", "open Barnes and Noble", "when does it open and"] { #expect(!Speech.isOneQuestion(said), "\(said)") }
        #expect(!Speech.couldHoldMore("open Barnes and Noble", around: "Barnes and Noble") && Speech.couldHoldMore("open Barnes and Noble and close it", around: "Barnes and Noble"))
        #expect(Speech.couldHoldMore("open Barnes and Noble. Close it", around: "Barnes and Noble") && Speech.couldHoldMore("open the oven and close it", around: "Fernwork"))
        for said in ["will it rain tomorrow", "would this fit in an email", "will the ferry be late"] { #expect(Speech.wantsToKnow(said), "\(said)") }
        for said in ["Will Smith movies", "would love to see it", "will you close it", "would be nice to have it blue"] { #expect(!Speech.wantsToKnow(said), "\(said)") }
    }

    /// Somebody who wants to be on a site isn't there yet when the browser has only looked for its name. Somebody who wants to know what there is about it is.
    @Test func whoWantsToBeOnASite() {
        for (name, said) in [("Hacker News", "open Hacker News and open the first story"), ("OpenStreetMap", "take me to OpenStreetMap"), ("Viewtube", "play the shanty, it's on Viewtube"), ("viewtube", "search viewtube for shanties"),
                             ("Taskbarn", "Taskbarn, open the chat with Olu"), ("New York Times", "show me the New York Times"), ("lyrics to Hallelujah", "pull up the lyrics to Hallelujah"), ("Tinderbox Theatre", "What's on at Tinderbox Theatre?")] {
            #expect(Clues.isPlace(name, in: said), "\(said)")
        }
        for (name, said) in [("weather in Lisbon", "show me the weather in Lisbon"), ("recipe for banana bread", "I need a recipe for banana bread"), ("horoscope", "find my horoscope"), ("Reykjavik", "search for Reykjavik"), ("weather", "check the weather"),
                             ("how tall is the Eiffel Tower", "how tall is the Eiffel Tower"), ("banana bread", "find something on banana bread"), ("Fernwork", "open the oven")] {
            #expect(!Clues.isPlace(name, in: said), "\(said)")
        }
    }

    @Test func aSearchTermMayBeOnlyPartOfWhatTheyWantToOpen() {
        for (term, said) in [("windmill", "open the windmill file"), ("the mosaic folder", "open the mosaic folder"),
                             ("Rillstone", "open the Rillstone ta b"), ("when does the pool open", "when does the pool open, look it up")] {
            #expect(!Clues.isPlace(term, in: said), "\(said)")
        }
    }

    /// The page they still want to see is the one in front of them when it is called that.
    @Test func whatIsLeftMayBeThisPage() {
        let sport = "Sport - Scores, Fixtures, News - Live Sport"
        for rest in ["show me the sport news", "and then go to the sport page", "the sport section please"] { #expect(Clues.isShown(rest, in: sport), "\(rest)") }
        for title in ["Your orders | Fernwork", "Fernwork: Orders", "Orders (3) - Fernwork"] { #expect(Clues.isShown("show me my orders", in: title), "\(title)") }
        // These list everything there is, or are about something else that the words are in.
        for title in ["Home | Breaking News, World News, Sports, Business, Travel, Video & Audio", "Fernwork | Messages, orders, saved people and payments"] {
            for rest in ["show me the sport news", "show me my orders"] { #expect(!Clues.isShown(rest, in: title), "\(rest) \(title)") }
        }
        for rest in ["look at the news", "print the sport news", "show me the weather", "search the news", "show me", "close the sport page", "write sport"] { #expect(!Clues.isShown(rest, in: sport), "\(rest)") }
    }

    /// "On Courtly" says where it is to be done. With a "this" in front of it, the first thing to use is here.
    @Test func whereTheyWantItDone() {
        func hosts(_ said: String) -> Set<String> { clues(said, madeUp: ["courtly"]).hosts }
        #expect(hosts("book the squash court on Courtly for Thursday") == ["Courtly"] && hosts("get a table at Lantern House") == ["Lantern House"] && hosts("on courtly, book the squash court") == ["courtly"])
        #expect(hosts("on my Courtly, book the squash court") == ["Courtly"] && hosts("put it on the Henderson contract").isEmpty)
        #expect(hosts("post this on Courtly").isEmpty && hosts("send it to somebody on Courtly").isEmpty && hosts("the mail from Courtly").isEmpty && hosts("open Courtly").isEmpty)
        // That is an app of theirs, only under the name everybody has for it.
        let messages = Clues("tell my sister I'm late, she's on iMessage", among: Clues.Words(Self.letter, apps: ["Messages"]), apps: ["Messages"], isWord: { $0.lowercased() != "imessage" })
        #expect(messages.hosts.isEmpty && !messages.nowhere.contains("iMessage"), "\(messages.hosts) \(messages.nowhere)")
    }

    /// "Open calc" isn't about a site or a file, because an app of theirs begins like that. "Fernwork" is no app, and "Cal the plumber" is somebody.
    @Test func theBeginningOfAnAppIsItsName() {
        func look(_ said: String, apps: [String]) -> Clues { Clues(said, among: Clues.Words(Self.letter, apps: apps), apps: apps, isWord: { !["calc", "insta", "fernwork"].contains($0.lowercased()) }) }
        for said in ["open calc", "Open Calc.", "switch to calc", "open the calc app", "calc"] {
            let here = look(said, apps: ["Calculator", "Notes"]), away = look(said, apps: ["Notes"])
            #expect(here.unknown == nil && here.site == nil && here.called == nil && here.opened.isEmpty && here.nowhere.isEmpty, "\(said): \(here)")
            #expect(away.nowhere == [said.contains("Calc") ? "Calc" : "calc"], "\(said): \(away)")
        }
        #expect(look("open insta", apps: ["Calculator"]).unknown == "insta" && look("open Fernwork", apps: ["Calculator"]).unknown == "Fernwork")
        #expect(look("open the chat with Cal", apps: ["Calculator"]).nowhere.contains("Cal"))
    }

    /// What a file of theirs may be called: their words, as many in a row as stand for something.
    @Test func wordsInARowMayBeTheNameOfAFile() {
        func runs(_ said: String) -> [String] { clues(said).runs }
        #expect(runs("where's the kitchen budget spreadsheet") == ["kitchen budget spreadsheet", "kitchen budget", "budget spreadsheet"])
        // Not across a comma, and nothing that is only one word long.
        #expect(runs("the leaking pipe, landlord wants it") == ["leaking pipe", "landlord wants"] && runs("open the budget").isEmpty)
    }

    @Test func thePlacesAreTheAppsTheirWordsAndWhatIsOpen() {
        let tides = Open(app: "Safari", title: "Tide times"), all = Aside.answers(to: "open Fernwork now", apps: ["Notes"], open: [tides])
        func place(_ text: String) -> Aside.Place? { all.first { $0.text == text }?.place }
        #expect(place("here") == .here && place("answer") == .answer && place(Page.nothing) == .nothing && place("open: Notes") == .app("Notes"))
        #expect(place("web: Fernwork") == .door(.web("Fernwork")) && place("files: Fernwork now") == .door(.files("Fernwork now")) && place("window: Tide times") == .door(.window(tides)))
        // Everything about how the Mac looks and sounds is in one app, whatever it is called.
        #expect(place("open: Control Center") == .settings && place("open: System Settings") == .settings && place("settings: Fernwork") == .settings)
        #expect(place("web: horoscope") == nil && Set(all.map(\.text)).count == all.count)
    }

    func pick(_ said: String = "open Fernwork", _ action: Action = .askWhich, sure: Double = 0.3, goal: Option? = nil, options: [Option] = []) -> Pick {
        Pick(Ask(request: 1, said: said), action, sure: sure, name: "Find…", goal: goal, options: options)
    }

    @Test func aLikelyPlaceIsWhereItGoes() {
        let web = Aside.Place.door(.web("Fernwork")), here = pick(options: [Option("Find…", .press(3), sure: 0.3)])
        let sure = Aside.choose(among: [(web, "web: Fernwork", 0.8), (.here, "here", 0.2)], instead: here, on: Self.letter)
        #expect(sure.action == .go(.web("Fernwork")) && sure.sure == 0.8)
        // The same place under two names counts once, with both chances.
        let twice = Aside.choose(among: [(.settings, "open: Control Center", 0.4), (.settings, "settings: bluetooth", 0.4)], instead: here, on: Self.letter)
        #expect(twice.action == .open(app: "System Settings") && twice.sure == 0.8)
    }

    @Test func whatIsHereAfterAllStaysAsItWas() {
        let here = pick("find the word tomorrow", .press(3), sure: 0.4, options: [Option("Find…", .press(3), sure: 0.4)])
        #expect(Aside.choose(among: [(.here, "here", 0.7), (.door(.web("tomorrow")), "web: tomorrow", 0.3)], instead: here, on: Self.letter) == here)
        // Being sent to the app in front is as good as staying.
        #expect(Aside.choose(among: [(.app("TextEdit"), "open: TextEdit", 0.9)], instead: here, on: Self.letter) == here)
    }

    @Test func whereNobodyKnowsTheyCanChoose() {
        let here = pick(sure: 0.6, options: [Option("Find…", .press(3), sure: 0.6), Option("Share", .press(2), sure: 0.2)])
        let pick = Aside.choose(among: [(.here, "here", 0.5), (.door(.web("Fernwork")), "web: Fernwork", 0.4)], instead: here, on: Self.letter)
        #expect(pick.options.map(\.action) == [.go(.web("Fernwork")), .press(3), .press(2)] && pick.sure == 0.4)
        // A command that needs something selected first says more than what has to be selected.
        let goal = self.pick(sure: 0.6, goal: Option("Bold", .press(4), sure: 0.6), options: [Option("the words", .select("Nora"), sure: 0.6)])
        #expect(Aside.choose(among: [(.here, "here", 0.5), (.door(.web("Nora")), "web: Nora", 0.4)], instead: goal, on: Self.letter).options.map(\.action) == [.go(.web("Nora")), .press(4)])
    }

    /// A file or an app of theirs is there whatever they say. So as long as something here can be what they mean, it takes more than a guess to leave.
    @Test func whatFitsHereOnlyGivesWayToWhatIsClearlyLikelier() {
        func choose(_ place: Aside.Place, _ chance: Double, here sure: Double, _ action: Action = .press(3), goal: Option? = nil) -> Pick {
            Aside.choose(among: [(place, "there", chance), (.here, "here", 0.9 - chance), (.settings, "open: System Settings", 0.1)], instead: pick("tag the tickets for Harbor", action, sure: sure, goal: goal, options: [Option("Find…", .press(3), sure: sure)]), on: Self.letter)
        }
        let files = Aside.Place.door(.files("Harbor")), notes = Aside.Place.app("Notes"), web = Aside.Place.door(.web("Harbor"))
        for place in [files, notes] {
            let way = place.way(from: Self.letter)!, card = choose(place, 0.6, here: 0.5)
            #expect(card.action == .askWhich && card.options.map(\.action).starts(with: [way, .press(3)]) && card.sure == 0.6)
            // Nothing fits here, or it is clear.
            #expect(choose(place, 0.6, here: 0.2).action == way && choose(place, 0.6, here: 0.5, .finished).action == way && choose(place, 0.75, here: 0.5).action == way && choose(place, 0.75, here: 0.95).action == way)
            // It knows what to do here.
            #expect(choose(place, 0.6, here: 0.9).action == .press(3) && choose(place, 0.6, here: 0.9).sure == 0.9)
            // What it would do here has to select something first, or read the answer to a question.
            #expect(choose(place, 0.6, here: 0.5, .askWhich, goal: Option("Bold", .press(4), sure: 0.5)).action == .askWhich && choose(place, 0.6, here: 0.5, .answer).action == .askWhich)
        }
        // For the web it always took more.
        #expect(choose(web, 0.66, here: 0.5).action == .go(.web("Harbor")) && choose(web, 0.6, here: 0.5).action == .askWhich)
    }

    /// "Summarize this for me." Asked twice, the model says "answer" both times, but 0.68 and 0.64 sure. Nobody has to say yes to an answer first.
    @Test func anAnswerNeedsNoMoreThanItsOwnLimit() {
        func choose(_ chance: Double, here action: Action) -> Pick {
            let here = pick("summarize this for me", action, sure: 0.68, options: action == .answer ? [] : [Option("Find…", action, sure: 0.68)])
            return Aside.choose(among: [(.answer, "answer", chance), (.here, "here", 0.88 - chance), (.app("Notes"), "open: Notes", 0.12)], instead: here, on: Self.letter)
        }
        // Only the same answer gets the share that came from this window as well.
        for chance in [0.64, 0.5] {
            let both = choose(chance, here: .answer)
            let total = chance + (0.88 - chance) * 0.68
            #expect(both.action == .answer && abs(both.sure - total) < 0.0001)
        }
        let other = choose(0.64, here: .press(3))
        #expect(other.action == .answer && other.sure == 0.64)
        #expect(choose(0.5, here: .press(3)).sure < Gate.enough(.free))
    }

    /// A little of everything is no reason to give up on what fits here.
    @Test func nothingLikelyElsewhereChangesNothing() {
        let here = pick("make this one bigger", .press(3), sure: 0.5, options: [Option("Find…", .press(3), sure: 0.5)])
        let places: [(place: Aside.Place, name: String, chance: Double)] = [(.here, "here", 0.4), (.app("Notes"), "open: Notes", 0.25), (.door(.web("bigger")), "web: bigger", 0.2), (.nothing, Page.nothing, 0.15)]
        #expect(Aside.choose(among: places, instead: here, on: Self.letter) == here)
        // Another app and a search in this window aren't what fits here. So nobody goes there on a guess.
        let app = pick("make this one bigger", .open(app: "Mail"), sure: 0.6, options: [Option("open Mail", .open(app: "Mail"), sure: 0.6)])
        var search = here
        search.onlyLooks = true
        for one in [app, search] { #expect(Aside.choose(among: places, instead: one, on: Self.letter).sure < Gate.worthAsking) }
    }

    @Test func whoeverOnlyTalksIsLeftAlone() {
        let here = pick("take the dog out", options: [Option("Find…", .press(3), sure: 0.3)])
        let pick = Aside.choose(among: [(.nothing, Page.nothing, 0.4), (.here, "here", 0.3), (.door(.web("dog")), "web: dog", 0.3)], instead: here, on: Self.letter)
        #expect(pick.action == .finished && pick.name == Page.nothing)
        #expect(Aside.choose(among: [(.nothing, Page.nothing, 0.3), (.door(.web("dog")), "web: dog", 0.4)], instead: here, on: Self.letter).action == .go(.web("dog")))
    }

    // MARK: What the model is told

    @Test func theQuestionSaysWhatPlainCodeHasFound() {
        let page = Page(Self.letter, apps: Self.apps), said = "log in to my Larkspur", tides = Open(app: "Safari", title: "Larkspur | Sign in")
        let question = Aside.whereIs(said, best: page.short(pick(said, .press(3)), on: Self.letter), clues: clues(said, open: [tides]), on: Self.letter)
        #expect(question == "\nIn front: TextEdit, \"Letter.txt\"\nBest thing here: Find… (menu)\nNowhere here: Larkspur\nNo app is called Larkspur\nAlso open: Safari, \"Larkspur | Sign in\"\nThey say: \"log in to my Larkspur\"")
        #expect(Aside.whereIs("make it bold", best: Page.nothing, clues: clues("make it bold"), on: Self.letter) == "\nIn front: TextEdit, \"Letter.txt\"\nBest thing here: nothing\nThey say: \"make it bold\"")
    }

    /// What a page says doesn't show in the names of the things on it.
    @Test func theQuestionQuotesWhatTheWindowSays() {
        let question = Aside.whereIs("what is the wall made of", best: Page.nothing, says: "The wall\nis brick.", clues: clues("what is the wall made of"), on: Self.letter)
        #expect(question.hasPrefix("\nIn front: TextEdit, \"Letter.txt\"\nBest thing here: nothing\nIt says: \"The wall is brick.\"\nNowhere here: "), "\(question)")
    }

    @Test func theBestThingHereIsNeverAnotherApp() {
        let page = Page(Self.letter, apps: Self.apps)
        func short(_ pick: Pick) -> String { page.short(pick, on: Self.letter) }
        #expect(short(pick("", .press(2))) == "Share (button)" && short(pick("", .set(1, "x"))) == "Document (field)" && short(pick("", .open(app: "Messages"))) == Page.nothing)
        // When it has no answer, the first of the guesses is the best there is.
        #expect(short(pick("", .askWhich, options: [Option("nothing", .finished, sure: 0.5), Option("Bold", .press(4), sure: 0.3)])) == "Bold (menu)")
        #expect(short(pick("", .select("Nora"), goal: Option("Bold", .press(4), sure: 0.5))) == "Bold (menu)" && short(pick("", .askWhich)) == Page.nothing)
    }

    @Test func waysToLookForThingsAreNoSignThatItIsHere() {
        let page = Page(Self.letter, apps: Self.apps)
        func isHere(_ id: Int) -> Bool { page.isHere(page.order.first { page.entries[$0]?.target == .control(id) }!, on: Self.letter) }
        #expect(isHere(2) && isHere(4) && !isHere(3) && !page.isHere("open Messages", on: Self.letter))
    }

    /// "Can you make it bigger?" isn't one of them.
    @Test(arguments: [("what does he want for the oak ones", true), ("so, how far from the wall does it have to stand?", true), ("the oak ones, are they any cheaper?", true), ("can you tell me when they close", true),
                      ("go to the ferry page and tell me if the last boat is late", true), ("town hall - when is it open", true), ("tell Theo what I said", false), ("write that down, will you", false),
                      ("can you make it bigger?", false), ("make it bigger", false), ("could you go back", false), ("open the one from Theo", false), ("", false),
                      ("do it", false), ("do that again", false), ("have a look at this", false), ("do we have any milk left", true), ("have I paid this", true), ("what about the blue one", false), ("how about Friday?", false)])
    func whoWantsToKnowSomething(_ said: String, _ isSo: Bool) { #expect(Speech.wantsToKnow(said) == isSo) }

    /// They want to hear it, and not to have it done. "Open the summary" is something else.
    @Test func whoWantsToBeTold() {
        for said in ["summarize this", "Can you summarize the page for me?", "sum it up please", "ok, sum this up", "explain this paragraph", "give me the gist", "give me a quick summary of this", "a short summary please", "the short version", "tldr", "I want a recap of this"] {
            #expect(Speech.wantsToBeTold(said) && Speech.wantsToKnow(said), "\(said)")
        }
        for said in ["open the summary", "write a summary", "sum of all rows", "the latest version", "what does it say", "make it short", "give me a minute", "I want to go back", ""] { #expect(!Speech.wantsToBeTold(said), "\(said)") }
    }

    /// "In the dictionary" names an app, "in the music library" doesn't.
    @Test(arguments: [("look up serendipity in the dictionary", "Dictionary"), ("add the ferry to my calendar, the 9th at 7:40", "Calendar"), ("what have I got on my calendar tomorrow", "Calendar"), ("open this with Preview", "Preview"),
                      ("write that down in Notes and call it Garden", "Notes"), ("is there anything in my email from the school", "Mail"), ("the number in the calculator app", "Calculator"), ("play it in the music library", nil), ("tag it with home", nil), ("sign me in with my email", nil), ("compare it with my notes", nil), ("open it using the Calculator", "Calculator"),
                      ("send it to my phone", nil), ("put it in notes", nil), ("too big to mail", nil), ("the dictionary", nil), ("open the calendar", nil), ("in the calendar folder", nil)])
    func theAppTheyWantItDoneIn(_ said: String, _ app: String?) {
        #expect(Names.host(in: said, apps: ["Calculator", "Calendar", "Dictionary", "Home", "Mail", "Music", "Notes", "Phone", "Preview"]) == app)
    }

    /// "Open calc" got as far as Calculator, and then it was looked for in files and on the web, because nobody had said "Calculator".
    @Test(arguments: [("open calc", "Calculator", true), ("Open the calc app, please.", "Calculator", true), ("calc", "Calculator", true), ("switch to term", "Terminal", true), ("launch studio", "Visual Studio Code", false), ("open vis", "Visual Studio Code", true),
                      ("text Mom", "TextEdit", false), ("turn on the light", "Lightroom", false), ("open my horoscope", "Weather", false), ("open ca", "Calculator", false), ("open calc and add these up", "Calculator", true)])
    func theBeginningOfAName(_ said: String, _ app: String, _ isShort: Bool) {
        #expect(Names.isShort(Speech.first(of: said), for: app) == isShort)
        let pick = Pick(Ask(request: 1, said: said), .open(app: app), sure: 0.58)
        #expect(pick.mayBeElsewhere(on: Self.letter, isMeant: true) == !(isShort || Clues.areAny(said, in: app)))
    }

    @Test func anAppThatShowsHereIsNoOtherApp() {
        var screen = Self.letter
        #expect(Names.host(in: "look it up in the dictionary", apps: ["Dictionary"], on: screen) == "Dictionary")
        screen.controls.append(Control(id: 90, kind: .row, name: "Dictionary, old edition"))
        #expect(Names.host(in: "look it up in the dictionary", apps: ["Dictionary"], on: screen) == nil)
        (screen.controls, screen.app) = (Self.letter.controls, "Dictionary")
        #expect(Names.host(in: "look it up in the dictionary", apps: ["Dictionary"], on: screen) == nil)
    }

    /// Whoever only wants to know something may not want any of the things here pressed, and a search in this window is no use for what is on the web.
    @Test func whatMayBeSomewhereElse() {
        let letter = Self.letter, find = Action.press(3), share = Action.press(2)
        func isAskedAbout(_ said: String, _ action: Action, sure: Double, fits: Double = 0.7, onlyLooks: Bool = false) -> Bool {
            var pick = Pick(Ask(request: 1, said: said), action, sure: sure)
            (pick.fitsHere, pick.onlyLooks) = (fits, onlyLooks)
            return pick.mayBeElsewhere(on: letter, isMeant: true)
        }
        #expect(isAskedAbout("what does he want for it", share, sure: 0.4) && !isAskedAbout("what does he want for it", share, sure: 0.8) && !isAskedAbout("give this to Nora", share, sure: 0.4))
        #expect(isAskedAbout("find me a can opener", find, sure: 0.9, fits: 0, onlyLooks: true) && !isAskedAbout("find the word tomorrow", find, sure: 0.9, fits: 0))
        #expect(Page.onlyLooks(find, on: letter) && !Page.onlyLooks(share, on: letter) && !Page.onlyLooks(.type("Oslo"), on: letter))
        // A little of everything is no reason to stay, either.
        #expect(isAskedAbout("find my horoscope", share, sure: 0.2) && !isAskedAbout("find my horoscope", share, sure: 0.35))
        // Nobody has said that it is in Weather.
        let weather = Action.open(app: "Weather")
        #expect(isAskedAbout("show me my horoscope", weather, sure: 0.7, fits: 0) && !isAskedAbout("show me my horoscope", weather, sure: 0.9, fits: 0) && !isAskedAbout("open the weather", weather, sure: 0.7, fits: 0))
        // At the top of a browser the words go to the web anyway.
        var bar = Control(id: 1, kind: .field, name: "Address and search bar", part: .toolbar), box = Control(id: 2, kind: .field, name: "Search Fernwork")
        (bar.isWeb, box.isWeb) = (false, true)
        var page = Screen(version: 1, app: "Safari", window: "Fernwork", controls: [bar, box])
        page.focus = 2
        #expect(!Page.onlyLooks(.set(1, "lamps"), on: page) && Page.onlyLooks(.set(2, "lamps"), on: page) && Page.onlyLooks(.type("lamps"), on: page))
    }

    /// There are early versions of most of them, and new ones every year.
    @Test func everyBrowserHasABarForAddresses() {
        let bar = Control(id: 1, kind: .field, name: "Address and search bar", part: .toolbar), search = Control(id: 2, kind: .field, name: "Search", part: .toolbar)
        for (app, address, field, isBar) in [("Safari", "", bar, true), ("Google Chrome Beta", "https://www.example.com", bar, true), ("Larkspur", "about:newtab", bar, true), ("Mail", "about:blank", search, false), ("Contacts", "", bar, false)] {
            var page = Screen(version: 1, app: app, controls: [field])
            page.address = address
            #expect(Aside.isAddressBar(field, on: page) == isBar, "\(app)")
        }
    }

    @Test func aDoorIsToldTheWayPeopleWould() {
        var step = Step(id: 1, action: .go(.web("Fernwork")))
        #expect(Lesson.did(step) == "opened \"Fernwork\"")
        step.isOnlyFound = true
        #expect(Lesson.did(step) == "looked up \"Fernwork\" on the web")
        #expect(Lesson.did(Step(id: 1, action: .go(.files("guest list")))) == "looked for \"guest list\" in the Finder")
        #expect(Lesson.did(Step(id: 1, action: .go(.window(Open(app: "Safari", title: "Tide times"))))) == "opened \"Tide times\"")
        #expect(Lesson.did(Step(id: 1, action: .answer)) == "told them the answer")
    }
}

private extension String {
    /// Core and its tests do without Foundation.
    func components(separatedBy mark: String) -> [String] {
        var out: [String] = [], rest = self[...]
        while let at = rest.firstRange(of: mark) {
            out.append(String(rest[..<at.lowerBound]))
            rest = rest[at.upperBound...]
        }
        return out + [String(rest)]
    }
}
