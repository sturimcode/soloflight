import Testing
@testable import Core

@Suite struct LoadingTests {
    /// What Chrome itself has in its window, whatever page is open.
    static let own = [
        Control(id: 1, kind: .button, name: "Back", part: .toolbar), Control(id: 2, kind: .field, name: "Address and search bar", part: .toolbar).with { $0.isSearch = true },
        Control(id: 3, kind: .menu, name: "Tab search"), Control(id: 4, kind: .button, name: "New Tab"),
    ]
    static func page(_ address: String, _ names: [String] = [], window: Int = 1, own: [Control] = Self.own) -> Screen {
        let links = names.enumerated().map { n, name in Control(id: 50 + n, kind: .link, name: name).with { $0.isWeb = true } }
        return Screen(version: 1, app: "Google Chrome", bundle: "chrome", window: "Fernwork", windowID: window, controls: own + links).after { $0.address = address }
    }
    static let empty = page("")

    /// What it says at each moment: the time, the screen, and what the page says about itself.
    private func says(_ all: [(Double, Screen, isIncomplete: Bool)]) -> [Bool] {
        var loading = Loading()
        return all.map { time, screen, isIncomplete in
            loading.follow(screen, isIncomplete: isIncomplete, at: time)
            return loading.isOn(at: time)
        }
    }

    /// The way a browser went from one site to another with a slow connection: for a moment it had nothing but its own buttons.
    @Test func aPageIsOnItsWayUntilItSaysThatItIsThere() {
        let old = Self.page("https://news.example/", ["Fernwork"]), bare = Self.page("https://fernwork.example/"), some = Self.page("https://fernwork.example/", ["Skip to the content"])
        let whole = Self.page("https://fernwork.example/", ["Home", "Messages"])
        #expect(says([(0, old, false), (0.2, Self.empty, false), (3.4, Self.empty, false), (3.5, bare, true), (4, some, true), (5, whole, true), (5.2, whole, false), (9, whole, false)])
            == [false, true, true, true, true, true, false, false])
        // The same page once more.
        #expect(says([(0, old, false), (0.2, Self.empty, false), (0.4, old, true), (0.6, old, false)]) == [false, true, true, false])
        // It goes elsewhere on the same page, or was complete right away.
        #expect(says([(0, old, false), (1, Self.page("https://news.example/#top", ["Fernwork"]), false), (2, whole, false)]) == [false, false, false])
    }

    /// Nobody waits forever for a picture, or for a page that never comes.
    @Test func itWaitsOnlySoLong() {
        let old = Self.page("https://news.example/", ["Fernwork"]), slow = Self.page("https://fernwork.example/", ["Home"]), next = Self.page("https://larkfield.example/", ["Home"])
        #expect(says([(0, slow, true), (2.9, slow, true), (3.1, slow, true), (60, slow, true)]) == [true, true, false, false])
        #expect(says([(0, old, false), (1, Self.empty, false), (10.9, Self.empty, false), (11.1, Self.empty, false)]) == [false, true, true, false])
        // The one after it gets as much time again.
        #expect(says([(0, slow, true), (5, slow, true), (6, next, true), (8.9, next, true), (9.1, next, true)]) == [true, false, true, true, false])
        #expect(says([(0, slow, true), (5, slow, true), (6, Self.empty, false), (15, Self.empty, false)]) == [true, false, true, true])
    }

    /// Not everything without a page is waiting for one.
    @Test func whatHasNoPageIsNotWaitingForOne() {
        let old = Self.page("https://news.example/", ["Fernwork"])
        // A start page of the browser's own, a window that never had one, another window, and a box on top.
        #expect(says([(0, old, false), (1, Self.page("", own: Self.own + [Control(id: 9, kind: .button, name: "Favorites")]), false), (2, Self.empty, false)]) == [false, false, false])
        #expect(says([(0, Self.empty, false), (1, Self.empty, false)]) == [false, false])
        #expect(says([(0, old, false), (1, Self.page("", window: 2), false)]) == [false, false])
        #expect(says([(0, old, false), (1, Self.empty.after { $0.dialog = "Leave this page?" }, false), (2, old, false)]) == [false, false, false])
        // A mail has something like an address as well. When it has gone, no page is missing.
        let mail = Screen(version: 1, app: "Mail", windowID: 1, controls: [Control(id: 5, kind: .row, name: "Nora Patel, Kitchen quote")]), open = mail.after { $0.address = "x-mail://17/" }
        #expect(says([(0, open, true), (1, mail, false)]) == [false, false])
        // A new tab of the browser is a page like any other.
        #expect(says([(0, Self.page("chrome://newtab/", ["Larkfield"]), false), (1, Self.empty, false)]) == [false, true])
    }

    @Test func aStepHasOnlyLedToAPageWhenSomethingStandsOnIt() {
        let link = Wait(seconds: 3, forSomethingNew: true), web = Wait(seconds: 6, forSomethingNew: true, forAPage: true), there = Self.page("https://fernwork.example/", ["Home"])
        #expect(Loading.isThere(there, for: link) && Loading.isThere(there, for: web) && !Loading.isThere(Self.page("https://fernwork.example/"), for: link))
        // Nothing but the browser itself: it depends on whether something is about to come.
        #expect(!Loading.isThere(Self.empty.after { $0.isLoading = true }, for: link) && Loading.isThere(Self.empty, for: link) && !Loading.isThere(Self.empty, for: web))
        #expect(!Loading.isThere(Screen(version: 1), for: link))
    }

    /// An ad can change on the old page while the next one is still on its way.
    @Test func thePageFromBeforeIsToldByItsAddress() {
        let old = Self.page("https://news.example/", ["Fernwork"])
        #expect(Loading.isSamePage(old, as: old) && Loading.isSamePage(Self.page("https://news.example/#top", ["An ad"]), as: old))
        #expect(!Loading.isSamePage(Self.page("https://news.example/sport", ["Fernwork"]), as: old) && !Loading.isSamePage(Self.empty, as: old) && !Loading.isSamePage(Self.empty, as: Self.empty))
    }
}
