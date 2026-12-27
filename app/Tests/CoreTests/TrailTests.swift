@testable import Core
import Testing

/// Where the back button leads, as far as somebody who was there the whole time can know it.
struct TrailTests {
    /// A window with two buttons in its bar and ten rows. Their names say what is in it.
    func screen(_ title: String, _ things: String = "", back: Bool = true, forward: Bool = false, app: String = "Files", id: Int = 1, tab: Int? = nil) -> Screen {
        var controls = [("back", back), ("forward", forward)].enumerated().map { i, one in
            var button = Control(id: i + 1, kind: .button, name: one.0)
            (button.part, button.isEnabled) = (.toolbar, one.1)
            return button
        }
        for id in [21, 22] where tab != nil {
            var one = Control(id: id, kind: .tab, name: "Tab \(id)")
            (one.part, one.isChosen) = (.tabs, id == tab)
            controls.append(one)
        }
        controls += (0..<10).map { Control(id: $0 + 50, kind: .row, name: "\(things.isEmpty ? title : things) \($0)") }
        return Screen(version: 1, app: app, bundle: app, window: title, windowID: id, controls: controls)
    }

    /// What stands on the two buttons at the end, when each of these was there for five seconds.
    func buttons(_ screens: Screen...) -> [String] { marked(screens.enumerated().map { ($1, Double($0) * 5) }) }
    func marked(_ screens: [(Screen, Double)]) -> [String] {
        var trail = Trail()
        for (screen, time) in screens { trail.follow(screen, at: time) }
        var last = screens.last!.0
        trail.mark(&last)
        return last.controls.filter { $0.kind == .button }.map(\.value)
    }

    @Test func saysWhereTheyLead() {
        let home = screen("Home", back: false), trip = screen("Trip"), photos = screen("Photos"), day = screen("Day 1"), late = screen("Day 2")
        #expect(buttons(home) == ["", ""])
        #expect(buttons(home, trip) == ["to \"Home\"", ""])
        #expect(buttons(home, trip, photos, day, late) == ["to \"Day 1\", then \"Photos\", then \"Trip\"", ""])
        // Home is opened again from the side, and that is a new page like any other.
        #expect(buttons(home, trip, screen("Home")) == ["to \"Trip\", then \"Home\"", ""])
    }

    @Test func goesBackAndForwardWithThem() {
        let home = screen("Home", back: false, forward: true), trip = screen("Trip"), photos = screen("Photos")
        #expect(buttons(screen("Home", back: false), trip, home) == ["", "to \"Trip\""])
        #expect(buttons(screen("Home", back: false), trip, photos, screen("Trip", forward: true)) == ["to \"Home\"", "to \"Photos\""])
        #expect(buttons(screen("Home", back: false), trip, photos, screen("Trip", forward: true), photos) == ["to \"Trip\", then \"Home\"", ""])
        // Back twice and forward once.
        #expect(buttons(screen("Home", back: false), trip, photos, screen("Trip", forward: true), home, screen("Trip", forward: true)) == ["to \"Home\"", "to \"Photos\""])
        // From there they go somewhere else, and what was ahead is gone.
        #expect(buttons(screen("Home", back: false), trip, photos, screen("Trip", forward: true), screen("Music")) == ["to \"Trip\", then \"Home\"", ""])
        // They go back to something from before the app was watching. What was before that, nobody knows.
        #expect(buttons(trip, screen("Home", forward: true)) == ["", "to \"Trip\""])
        // Two steps at once lead nowhere we know.
        #expect(buttons(screen("Home"), trip, photos, screen("Attic", forward: true)) == ["", ""])
    }

    @Test func everyWindowAndEveryTabHasItsOwn() {
        #expect(buttons(screen("Home"), screen("Trip"), screen("Attic", id: 2)) == ["", ""])
        #expect(buttons(screen("Home"), screen("Trip"), screen("Attic", id: 2), screen("Trip")) == ["to \"Home\"", ""])
        // Some windows can't be told apart.
        #expect(buttons(screen("Home", id: 0), screen("Trip", id: 0)) == ["", ""])
        #expect(buttons(screen("Home", tab: 21), screen("Trip", tab: 22)) == ["", ""])
        #expect(buttons(screen("Home", tab: 21), screen("Trip", tab: 21), screen("Attic", tab: 22), screen("Trip", tab: 21)) == ["to \"Home\"", ""])
    }

    @Test func aTitleThatCountsIsStillTheSamePlace() {
        #expect(buttons(screen("Inbox, 3 unread", "Letter"), screen("Inbox, 2 unread", "Letter"), screen("Inbox", "Letter")) == ["", ""])
        #expect(buttons(screen("Inbox, 3 unread", "Letter"), screen("Inbox, 2 unread", "Letter"), screen("Sent")) == ["to \"Inbox, 2 unread\"", ""])
        #expect(buttons(screen("Harbor", "Song"), screen("Harbor - Audio playing", "Song")) == ["", ""])
        // Little by little everything in it can become another one.
        let days = (0...3).map { n in
            var day = screen("Inbox, \(n) unread", "Letter")
            for i in 0..<n * 3 { day.controls[i + 2].name = "New \(i)" }
            return (day, Double(n) * 5)
        }
        #expect(marked(days) == ["", ""])
        #expect(buttons(screen("Chapter 1"), screen("Chapter 2")) == ["to \"Chapter 1\"", ""])
        #expect(buttons(screen("Trip"), screen("Trip plans")) == ["to \"Trip\"", ""])
    }

    /// A page in a browser. Its rows are new unless `things` says otherwise.
    func page(_ title: String, _ things: String = "", address: String = "", isTyping: Bool = false, back: Bool = true) -> Screen {
        var out = screen(title, things, back: back)
        for i in out.controls.indices where out.controls[i].kind == .row { out.controls[i].isWeb = true }
        var field = Control(id: 9, kind: .field, name: "Address and search bar", value: address)
        field.part = .toolbar
        out.controls.append(field)
        if isTyping { out.focus = 9 }
        return out
    }

    @Test func aPageIsMoreThanItsTitle() {
        // Folders with nearly the same name, and nothing else that is the same in them.
        #expect(buttons(screen("Work"), screen("Bills"), screen("Bills 2024")) == ["to \"Bills\", then \"Work\"", ""])
        #expect(buttons(screen("2023", "Old bill"), screen("2024", "New bill")) == ["to \"2023\"", ""])
        let empty = ["Photos", "Photos 2023"].map { title in
            var out = screen(title)
            out.controls.removeAll { $0.part == .content }
            return out
        }
        #expect(buttons(screen("Work"), empty[0], empty[1]) == ["to \"Photos\", then \"Work\"", ""])
        // A folder in a folder of the same name. The button says that something is new, and scrolling doesn't change it.
        #expect(buttons(screen("App", "Outer", back: false), screen("App", "Inner")) == ["to \"App\"", ""])
        #expect(buttons(screen("Home"), screen("App", "Row"), screen("App", "Later row")) == ["to \"Home\"", ""])
        #expect(buttons(screen("App", "Outer", back: false), screen("App", "Inner"), screen("App", "Outer", back: false, forward: true)) == ["", "to \"App\""])
    }

    @Test func theAddressSaysWhichPageItIs() {
        let home = page("Home", address: "a.com/home")
        // The real title comes a little later.
        #expect(buttons(home, page("b.com/trip", "Gray box", address: "b.com/trip"), page("Trip", address: "b.com/trip")) == ["to \"Home\"", ""])
        #expect(buttons(home, page("b.com/trip", "Gray box", address: "b.com/trip"), page("Trip", address: "b.com/trip"), page("Day 1", address: "b.com/1")) == ["to \"Trip\", then \"Home\"", ""])
        // The second page of what was found.
        #expect(buttons(home, page("Results", "First", address: "a.com/find?p=1"), page("Results", "Second", address: "a.com/find?p=2")) == ["to \"Results\", then \"Home\"", ""])
        #expect(buttons(home, page("Results", "First", address: "a.com/find"), page("Results", "Second", address: "a.com/find")) == ["to \"Home\"", ""])
        // Nearly the same title over the same rows, and still another page.
        #expect(buttons(home, page("Chat", "Row", address: "a.com/1"), page("Chat 2", "Row", address: "a.com/2")) == ["to \"Chat\", then \"Home\"", ""])
        // What somebody types there is no address yet, and one without a page says too little.
        #expect(buttons(home, page("Home", address: "b.com/trip", isTyping: true), page("Trip", address: "b.com/trip")) == ["to \"Home\"", ""])
        #expect(buttons(page("Home", address: "a.com"), page("Trip", address: "a.com")) == ["to \"Home\"", ""])
    }

    @Test func whatIsNoPageIsLeftOut() {
        var box = screen("Save")
        box.dialog = "Do you want to save it?"
        #expect(buttons(screen("Home"), box, screen("Trip")) == ["to \"Home\"", ""])
        var bare = screen("Full screen")
        bare.controls.removeFirst(2)
        #expect(buttons(screen("Home"), bare, screen("Trip")) == ["to \"Home\"", ""])
        #expect(buttons(screen("Home"), Screen(version: 0, app: "Files"), screen(""), screen("Trip")) == ["to \"Home\"", ""])
        // Something in a browser that sends them on at once is no page they have seen. The back button leads past it.
        #expect(marked([(page("Home"), 0), (page("Wait"), 5), (page("Trip"), 5.6)]) == ["to \"Home\"", ""])
        #expect(marked([(page("Home"), 0), (page("Wait"), 5), (page("Trip"), 6.2)]) == ["to \"Wait\", then \"Home\"", ""])
        // Whoever opens two folders in a row is only quick.
        #expect(marked([(screen("Home"), 0), (screen("Work"), 5), (screen("Trip"), 5.6)]) == ["to \"Work\", then \"Home\"", ""])
        // A gray button leads nowhere.
        #expect(buttons(screen("Home"), screen("Trip", back: false)) == ["", ""])
        #expect(buttons(screen("Home", back: false), screen("Trip"), screen("Home", back: false, forward: true), screen("Home", back: false)) == ["", ""])
    }

    /// While a page is loading, it is shown before it is followed.
    /// Both buttons worked, and then they were somewhere else. It may have been either of them.
    @Test func whatIsAheadIsNotTakenForWhatIsBehind() {
        #expect(buttons(screen("Trip", forward: true), screen("Rome", forward: true)) == ["", ""])
        #expect(buttons(screen("Trip"), screen("Home", forward: true)) == ["", "to \"Trip\""])
        #expect(buttons(screen("Trip"), screen("Home", forward: true), screen("Mac", forward: true)) == ["", "to \"Home\", then \"Trip\""])
    }

    @Test func aPageItHasNotFollowedSaysNothing() {
        var trail = Trail(), next = screen("Photos")
        trail.follow(screen("Home"), at: 0)
        trail.follow(screen("Trip"), at: 5)
        trail.mark(&next)
        #expect(next == screen("Photos"))
    }

    @Test func forgetsTheWindowNobodyUsedForTheLongestTime() {
        let homes = (1...33).map { (screen("Home", id: $0), Double($0) * 5) }
        #expect(marked(homes + [(screen("Trip", id: 32), 200)]) == ["to \"Home\"", ""])
        #expect(marked(homes + [(screen("Trip", id: 1), 200)]) == ["", ""])
    }

    @Test func onlyMeansTheTwoButtonsInTheBar() {
        func names(_ first: String, _ second: String, part: Part = .toolbar) -> [String] {
            func with(_ screen: Screen) -> Screen {
                var screen = screen
                (screen.controls[0].name, screen.controls[1].name, screen.controls[0].part) = (first, second, part)
                return screen
            }
            return buttons(with(self.screen("Home")), with(self.screen("Trip")))
        }
        #expect(names("Go back", "Go forward") == ["to \"Home\"", ""] && names("Go Back (\u{2303}-)", "Go Forward") == ["to \"Home\"", ""])
        #expect(names("Backup", "forward") == ["", ""] && names("Reply", "Forward") == ["", ""] && names("Back", "Forward", part: .content) == ["", ""])
        #expect(names("Back to everything you saved in May", "Forward") == ["", ""])
        #expect(names("Back in history", "Forward in history") == ["to \"Home\"", ""] && names("Back", "Reply") == ["to \"Home\"", ""])
        #expect(names("Back Up Now", "Forward") == ["", ""] && names("Back to top", "Reply") == ["", ""])
    }

    @Test func leavesOutTheNameOfTheApp() {
        func title(_ window: String, _ app: String) -> String { Trail.title(of: screen(window, app: app)) }
        #expect(title("Parachute - Wikipedia - Google Chrome", "Google Chrome") == "Parachute - Wikipedia")
        #expect(title("Parachute - Wikipedia - Google Chrome - Sam (Work)", "Google Chrome") == "Parachute - Wikipedia")
        #expect(title("Parachute \u{2014} Mozilla Firefox", "Firefox") == "Parachute")
        #expect(title("Slack", "Slack") == "Slack" && title("Why Slack won - Reader", "Slack") == "Why Slack won - Reader" && title("Trip", "") == "Trip")
        #expect(buttons(screen("Pasta - Files"), screen("Trip - Files")) == ["to \"Pasta\"", ""])
    }
}
