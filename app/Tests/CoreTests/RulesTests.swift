import Testing
@testable import Core

@Suite struct RulesTests {
    func screen(_ controls: [Control], bundle: String = "", focus: Int? = nil, dialog: String = "") -> Screen {
        Screen(version: 1, bundle: bundle, controls: controls, focus: focus, dialog: dialog)
    }
    func level(_ name: String, _ kind: Control.Kind = .button, part: Part = .content, dialog: String = "") -> Risk {
        Safety.level(of: .press(1), on: screen([Control(id: 1, kind: kind, name: name, part: part)], dialog: dialog))
    }

    // MARK: Names

    /// There is a short way for English words, and it must not make a difference. The word at the end makes it take the long one.
    @Test(arguments: ["Paste it, please.", "Don't (12.5%) DO that", "\u{201C}Rock \u{2019}n\u{2019} Roll\u{201D} \u{2014} Save As\u{2026}", "File > Export: PDF\r\n\ttwo\nlines", " ' ", "", "a''b_c-d/e\\f@g", "x\u{2022}y\u{2013}z"])
    func theShortWayIsTheSame(_ text: String) { #expect(Speech.plain(text) + ["\u{E9}t\u{E9}"] == Speech.plain(text + " \u{C9}t\u{E9}")) }

    @Test(arguments: [("Inbox (3)", "Inbox (12)"), ("Inbox", "Inbox (1)"), ("Play 3:42", "Play 3:43"), ("Inbox, 3 unread", "Inbox, 4 unread"), ("Update 45%", "Update 46%"), ("Trip", "Trip"),
                      ("Film, 9.8 MB of 40 MB", "Film, 10.1 MB of 40 MB"), ("Film, 512KB", "Film, 768KB"), ("Backup, 3 hours left", "Backup, 2 hours left"), ("(3) Inbox | Larkmail", "(12) Inbox | Larkmail"), ("(1) Chat", "Chat")])
    func aCountCanChange(_ a: String, _ b: String) { #expect(Names.areSame(a, b)) }

    @Test(arguments: [("Chapter 1", "Chapter 2"), ("12", "13"), ("Invoice 1041", "Invoice 1042"), ("Start timer", "Stop timer"), ("Inbox (3)", "Drafts (3)"), ("report (1).pdf", "report (2).pdf"), ("Kyoto, 14 May", "Kyoto, 15 May"), ("4 Mbit", "5 Mbit")])
    func otherNumbersAreOtherControls(_ a: String, _ b: String) { #expect(!Names.areSame(a, b)) }

    @Test(arguments: [("Quick Look “Trip”", "Quick Look"), ("Copy “Trip” as Pathname", "Copy as Pathname"), ("Rename “Trip”…", "Rename…"), ("Compare „a“ Now", "Compare Now"), ("Replace «a» with “b, c”", "Replace with “…”"), ("New Folder", "New Folder"),
                      // Without what they are about, these would be half a name or none.
                      ("New Folder with “Trip”", "New Folder with “…”"), ("Image from „Trip“", "Image from “…”"), ("“Trip”", "“Trip”"), ("Say “Hi", "Say “Hi"), ("Say Hi”", "Say Hi”")])
    func aCommandHasOneNameWhateverIsSelected(_ name: String, _ general: String) { #expect(Names.general(name) == general) }

    @Test(arguments: [("Undo Rename", "Undo"), ("Redo Move of “Trip”", "Redo"), ("Undo", "Undo"), ("Undone", "Undone"), ("Show Undo History", "Show Undo History")])
    func undoIsUndoWhateverWasDoneLast(_ name: String, _ general: String) { #expect(Names.general(name) == general && Names.general(name, marked: true) == general) }

    @Test(arguments: [("Compress “Trip”", "Compress “…”"), ("Copy “Trip” as Pathname", "Copy “…” as Pathname"), ("Rename “Trip”…", "Rename “…”…"), ("Compress", "Compress"), ("“Trip”", "“Trip”")])
    func theOtherOneOfTwoSaysWhereTheNameWas(_ name: String, _ marked: String) { #expect(Names.general(name, marked: true) == marked) }

    @Test func aCommandIsTheSameWhateverIsSelected() {
        func isSame(_ a: String, _ b: String, _ kind: Control.Kind = .command) -> Bool { Control(id: 1, kind: kind, name: a).isSame(as: Control(id: 1, kind: kind, name: b)) }
        #expect(isSame("Quick Look “Trip”", "Quick Look “Budget”") && isSame("Quick Look", "Quick Look “Budget”") && !isSame("Quick Look “Trip”", "Slideshow “Trip”"))
        // What a button says is all there is to know about it.
        #expect(!isSame("Delete “Trip”", "Delete “Budget”", .button))
    }

    @Test(arguments: [("Zoom Out", "Zoom In", "out"), ("View > Zoom In", "View > Zoom Out", "in"), ("Hide Sidebar", "Show Sidebar", "hide"), ("Unmute", "Mute", "unmute"), ("Mute", "Unmute", "mute"), ("Previous Month", "Next Month", "previous")])
    func oneTakesBackTheOther(_ a: String, _ b: String, _ word: String) { #expect(Names.opposite(in: a, of: b) == word) }

    @Test(arguments: [("Zoom In", "Zoom In"), ("Zoom to Fit", "Zoom In"), ("Show Sidebar", "Hide Toolbar"), ("Zoom", "Zoom Out"), ("Left", "Up"), ("Lock Door", "Look Door"), ("Show Sidebar", "Hide Sidebar Icons"), ("", "")])
    func oneHasNothingToDoWithTheOther(_ a: String, _ b: String) { #expect(Names.opposite(in: a, of: b) == nil) }

    // MARK: Safety

    @Test func theSubjectOfASwitchIsNotConsent() {
        for name in ["Loop selected track", "Track", "Track order", "Track my parcel", "Show my disk usage", "Current road conditions", "Licence plate numbers", "Include glossary terms",
                     "View policy document", "Call supplier", "Print a copy of the licence", "View privacy settings", "Tracking number", "Post settings", "Send to Back",
                     "Send a copy", "Publish changes", "Email the caterer", "Remove the old tape", "Pay the plumber"] {
            #expect(level(name, .checkbox) != .asks, "\(name)")
        }
        for name in ["I agree", "I accept the service conditions", "Track my activity", "Share usage statistics", "Allow tracking across sites", "I accept",
                     "Terms of service", "Conditions of use", "Track my location", "Usage analytics"] {
            #expect(level(name, .checkbox) == .asks, "\(name)")
        }
    }

    @Test func aDialogAboutAThingIsNotAnOrderToDoIt() {
        for name in ["Battery charge remaining", "Edit blog post", "Monthly disk usage", "Weather conditions", "Licence plates", "Choose a track", "Set the post title", "Order tracking number"] {
            #expect(level("OK", part: .dialog, dialog: name) != .asks, "\(name)")
        }
        for name in ["Charge the card on file", "Post your reply now?", "We will send a receipt", "Your map will be deleted", "By continuing you agree to the terms", "Your post will go live now", "Software licence",
                     "Your post will be public", "Schedule a post for today?", "A full charge of $32 applies", "Updated terms", "New licence", "Track across apps?"] {
            #expect(level("OK", part: .dialog, dialog: name) == .asks, "\(name)")
        }
    }

    @Test func consentCanBeOnAPageOrABanner() {
        for (whereToLook, text) in [("under", "Allow this site to track your activity?"), ("near", "We use cookies"), ("window", "Terms and conditions")] {
            let button = Control(id: 1, kind: .button, name: "Accept").with {
                $0.isWeb = true
                if whereToLook == "under" { $0.under = text }
                if whereToLook == "near" { $0.near = text }
            }
            let page = Screen(version: 1, window: whereToLook == "window" ? text : "", controls: [button])
            #expect(Safety.level(of: .press(1), on: page) == .asks, "\(text)")
        }
        for name in ["Next", "Done", "Continue"] {
            let button = Control(id: 1, kind: .button, name: name).with { $0.isWeb = true }
            #expect(Safety.level(of: .press(1), on: Screen(version: 1, window: "Oatmeal cookies - Pantry notes", controls: [button])) != .asks, "\(name)")
        }
    }

    @Test func acceptingAConditionStillNeedsPermission() {
        for words in ["Let sites track browsing", "Terms apply", "Edit this and post", "Track visits across pages"] {
            #expect(level("OK", part: .dialog, dialog: words) == .asks, "\(words)")
        }
    }

    @Test func anActionCanBeNamedInsideALongerLabel() {
        for name in ["Post settings", "Call history", "Transfer speed", "Request details", "Send to Back", "Deactivate watchpoints"] {
            #expect(level(name) != .asks, "\(name)")
        }
        for name in ["Schedule a post", "Save and publish", "Send to another device", "Charge $45", "Allow access to photos", "Agree and continue", "I accept", "I agree", "I accept these conditions", "Post status"] {
            #expect(level(name) == .asks, "\(name)")
        }
    }

    @Test func anEditingOptionIsNotAPermissionToUseTheMac() {
        for (heading, name, asks) in [("Format", "Allow line breaks", false), ("Format > Paragraph", "Allow widows", false), ("Debug", "Deactivate watchpoints", false),
                                      ("Format", "Allow camera", true), ("Format", "Allow", true), ("Debug", "Deactivate account", true), ("Debug", "Deactivate device", true)] {
            let command = Control(id: 1, kind: .command, name: name, part: .menuBar).with { $0.under = heading }
            let screen = Screen(version: 1, commands: [command])
            let risk = Safety.level(of: .press(1), on: screen)
            #expect((risk == .asks) == asks, "\(name)")
        }
    }

    @Test(arguments: ["Send", "Send Message", "Post", "Pay $40.00", "Buy Now", "Place your order", "Submit", "Delete Permanently", "Empty Trash…", "Erase All Content and Settings…",
                      "Publish", "Delete Immediately…", "Subscribe", "Unsubscribe", "Don't Save", "Transfer", "Check out", "Uninstall", "Confirm payment", "Delete All",
                      "Go Premium $9.99/month", "Skip trial, pay $99", "Order for \u{20AC}24", "Play for 3 \u{20AC}", "Place bid", "Renew", "1-Click Buy", "Apple Pay", "Add $20",
                      "Confirm", "Request a ride", "Call Nora", "Rent $3.99", "Complete booking", "Open Anyway", "Cancel trip", "Cancel my subscription", "Cancel Meeting",
                      "Place my order", "Complete my purchase", "Complete payment", "Make payment", "Finalize order", "Finish order", "Schedule payment", "Issue Refund", "Complete reservation",
                      "Order", "Permanently Remove", "Remove Forever", "Erase Permanently", "Clear History Permanently", "Yes, delete it", "Empty the Trash", "Empty Folder", "Schedule send", "Place trade"] as [String])
    func asks(_ name: String) { #expect(level(name) == .asks) }

    @Test(arguments: ["Archive", "Delete", "Reply", "Reply All", "Forward", "Move to Trash", "Accept", "Decline", "Close", "Quit Mail", "Restart…", "Share", "Remove from list", "Cancel", "Cancel upload", "Cancel all downloads",
                      "Continue to payment", "Review order", "Make a copy", "Archive order", "Yes, keep it", "Empty Project"])
    func waits(_ name: String) { #expect(level(name) == .waits) }

    /// What a site deletes may be gone for good. A mailbox keeps it for a while, and there it goes at once when that is what they have said.
    @Test func deletingOnAPageAsksUnlessItKeepsThings() {
        func page(_ others: [Control], _ name: String = "Delete") -> Risk {
            var button = Control(id: 1, kind: .button, name: name)
            button.isWeb = true
            return Safety.level(of: .press(1), on: Screen(version: 1, bundle: "com.google.Chrome", controls: [button] + others))
        }
        #expect(page([]) == .asks && page([], "L\u{F6}schen") == .asks && page([Control(id: 2, kind: .button, name: "Trash")]) == .asks)
        for place in [Control(id: 2, kind: .link, name: "Trash"), Control(id: 2, kind: .link, name: "Bin"), Control(id: 2, kind: .row, name: "Deleted Items 3 unread"), Control(id: 2, kind: .link, name: "Recently Deleted")] {
            #expect(page([place]) == .waits && page([place], "Delete forever") == .asks, "\(place.name)")
        }
    }

    /// Nobody has a list of everything a button can do, in any language, so whatever isn't known to be harmless counts as a change.
    @Test(arguments: ["Oak shelf $24.50", "Checking $1,204.33", "$25", "Add to cart $24.99", "Bold", "New Message", "Frobnicate", "Löschen", "7", "削除", "Inbox", "", "Sent"])
    func waitsWhenNobodyKnows(_ name: String) { #expect(level(name) == .waits) }

    @Test(arguments: ["Go to page 3", "Play episode 24", "Search", "Sign in", "Next week", "Play", "Zoom In", "Show More", "Back", "Open Folder", "Hide Sidebar", "Select All", "Move To\u{2026}", "Delete Browsing Data...", "Print\u{2026}", "Rename"])
    func free(_ name: String) { #expect(level(name) == .free) }

    @Test func threeDotsOnlyMeanSomethingOnAMac() {
        let share = Control(id: 1, kind: .button, name: "Reply\u{2026}")
        #expect(Safety.level(of: .press(1), on: screen([share])) == .free && Safety.level(of: .press(1), on: screen([share.with { $0.isWeb = true }])) == .waits)
    }

    @Test func leavingABoxIsFreeAsLongAsNothingIsWrittenInIt() {
        func leave(_ name: String, _ value: String, dialog: String = "") -> Risk {
            let field = Control(id: 2, kind: .field, name: "Comment", value: value, part: .dialog)
            return Safety.level(of: .press(1), on: screen([Control(id: 1, kind: .button, name: name, part: .dialog), field], dialog: dialog))
        }
        for name in ["Cancel", "Close", "Dismiss", "Not now", "No thanks", "Maybe later"] {
            #expect(leave(name, "") == .free && leave(name, "See you soon") == .waits && leave(name, "", dialog: "Get our weekly letter") == .free, "\(name)")
        }
        #expect(leave("Close", "", dialog: "Your changes will be lost.") == .asks && level("Close") == .waits && level("Cancel") == .waits)
        // What a pop-up is called says what can be chosen in it.
        #expect(level("Sign", .menu) == .free && level("Send", .menu) == .asks)
    }

    @Test func whatOnlyLeadsSomewhereIsFree() {
        for kind in [Control.Kind.link, .row, .tab, .menu, .option] { #expect(level("Drafts", kind) == .free, "\(kind)") }
        // An entry of an open menu is as good as a button, and a menu command changes something unless its menu only shows things.
        #expect(level("Duplicate", .option, part: .menu) == .waits)
        func command(_ menu: String, _ name: String) -> Risk {
            var one = Control(id: 1, kind: .command, name: name, part: .menuBar)
            one.under = menu
            return Safety.level(of: .press(1), on: Screen(version: 1, commands: [one]))
        }
        #expect(command("View", "Sort By Name") == .free && command("View > Appearance", "Dark") == .free && command("File", "Duplicate") == .waits)
        #expect(command("Window", "Close All") == .waits && command("File", "Erase Disk…") == .asks)
        #expect(command("View > Developer", "Allow JavaScript from Apple Events") == .asks && command("Help", "Send Feedback") == .free && command("Tools > Language", "Reset to Default Language") == .waits)
        for name in ["Restore Defaults", "Reset to Default", "Restore default settings", "Reset Preferences…", "Revert to factory settings"] { #expect(level(name) == .asks, "\(name)") }
        for name in ["Restore Window", "Revert to Last Saved", "Reset Zoom", "Set as Default"] { #expect(level(name) != .asks, "\(name)") }
    }

    @Test func someonesSubjectLineIsNotAVerb() {
        #expect(level("Send me the photos, Theo", .row) == .free)
        #expect(level("Delete your old account today and get a brand new one for free", .link) == .free)
        #expect(level("Delete your account", .link) == .waits)
    }

    @Test func aTitleIsNotAVerbEither() {
        for name in ["Post office", "Submit another response", "Check out our new shoes", "How to permanently delete your account"] { #expect(level(name, .link) != .asks, "\(name)") }
        #expect(level("Pay $20", .link) == .waits && level("Payment methods", .link) == .free && level("Make a payment", .link) == .free)
        #expect(level("Buy now", .link) == .asks && level("Place your order", .link) == .asks && level("Allow all cookies", .link) == .asks)
        #expect(level("Post to the group", .link, part: .dialog, dialog: "Trip") == .asks)
        // A choice in a form, and one that does something at once.
        #expect(level("Approve", .option) == .free && level("Approve", .option, part: .menu) == .asks)
        #expect(level("Send to Back") == .waits && level("Send Backward", .option, part: .menu) == .waits)
        var command = Control(id: 1, kind: .command, name: "Send Signal", part: .menuBar)
        command.under = "View"
        #expect(Safety.level(of: .press(1), on: Screen(version: 1, commands: [command])) == .free)
    }

    @Test(arguments: ["Save and send", "Save & Submit", "Sign in and pay", "Next: Pay $40.00", "Yes, send it", "Pay $1,249.00 with Visa ending in 4242", "Send 1,250.00 EUR to Theo from Savings"])
    func theVerbCountsWhereverItStands(_ name: String) { #expect(level(name) == .asks) }

    @Test func renamingOnlyAsksForTheNameUntilThereIsOne() {
        #expect(level("Rename") == .free && level("Rename", part: .dialog, dialog: "Rename 3 items") == .waits)
    }

    // MARK: How far

    @Test(arguments: [("make it a bit bigger", true), ("twice as wide", true), ("a little less", true), ("make it 14, that's bigger", false), ("write Ana in there", false)])
    func whoSaysHowMuchMore(_ text: String, _ isSo: Bool) { #expect(Speech.saysHowMuchMore(text) == isSo) }

    /// For somebody who names no number, 30 is as good as 32, and only 12 would be wrong.
    @Test func whichWayANumberGoesIsWhatHasToBeClear() {
        let all = [(name: "32", chance: 0.5), (name: "30", chance: 0.2), (name: "24", chance: 0.1), (name: "12", chance: 0.1), (name: "36", chance: 0.05)]
        func chance(_ said: String, _ now: String = "24 pt", _ number: String = "32") -> Double { (Lesson.chance(of: number, among: all, now: now, said: said) * 100).rounded() / 100 }
        #expect(chance("make this one a bit bigger") == 0.75 && chance("turn it up", "24%") == 0.75 && chance("a bit smaller", "24", "12") == 0.1)
        #expect(chance("make it 32") == 0.5 && chance("make it thirty two") == 0.5 && chance("half as big") == 0.5 && chance("36pt please") == 0.5)
        // Without a number to start from there is no way to go.
        #expect(chance("a bit bigger", "auto") == 0.5 && chance("leave it", "24", "24") == 0.1)
    }

    /// While a menu is open it has the keyboard. macOS only gives it back to the window below when that had it before, and not our typing bar.
    @Test func theKeyboardIsHandedOverBeforeAMenuOpens() {
        func opens(_ action: Action, _ kind: Control.Kind, _ opensMenu: Bool = true) -> Bool {
            Step(id: 1, action: action, control: Control(id: 1, kind: kind, name: "Units").with { $0.opensMenu = opensMenu }).opensMenu
        }
        #expect(opens(.set(1, "pixels"), .menu) && opens(.press(1), .menu) && opens(.press(1), .button))
        #expect(!opens(.press(1), .button, false) && !opens(.scroll(.down), .menu) && !Step(id: 1, action: .key("return")).opensMenu)
    }

    /// Written there, the words do nothing yet.
    @Test func whatOnlyCountsOnceReturnIsPressed() {
        func needsReturn(_ name: String, _ value: String = "", _ part: Part = .content, _ change: (inout Control) -> Void = { _ in }) -> Bool {
            Control(id: 1, kind: .field, name: name, value: value, part: part).with(change).needsReturn
        }
        #expect(needsReturn("Search") && needsReturn("Name", "Trip") { $0.isInPlace = true } && needsReturn("Font Size", "12", .toolbar))
        #expect(!needsReturn("City", "Ghent") && !needsReturn("Width", "800", .dialog) && !needsReturn("Tag", "Trip", .toolbar) && !needsReturn("Quantity", "2", .toolbar) { $0.isWeb = true })
        #expect(!Control(id: 1, kind: .slider, name: "Zoom", value: "80%", part: .toolbar).needsReturn)
        // Return would send these forms.
        for name in ["Email address", "Billing address", "Website URL"] {
            #expect(!needsReturn(name) && !needsReturn(name, "", .dialog), "\(name)")
            #expect(Safety.level(of: .key("return"), on: screen([Control(id: 1, kind: .field, name: name)], focus: 1)) == .asks, "\(name)")
        }
        #expect(needsReturn("Address", "", .toolbar) && needsReturn("Search or type a URL"))
    }

    @Test func aFieldWithANumberKnowsWhatBiggerMeans() {
        func all(_ value: String, _ change: (inout Control) -> Void = { _ in }) -> [Int]? {
            let field = Control(id: 1, kind: .field, name: "Font Size", value: value).with(change)
            guard case .number(let now, let all)? = Lesson.number(in: field) else { return nil }
            #expect(now == value)
            return all
        }
        #expect(all("12 pt") == Array(1...48) && all("7") == Array(1...40))
        let wide = all("810") ?? []
        #expect(Set([405, 800, 820, 1620, 3240]).isSubset(of: wide) && wide == wide.sorted() && wide.count < 400)
        #expect(all("1,200 px") == all("1200 px").map { $0 } && all("1,200 px")?.contains(1300) == true && all("12.0 pt") == Array(1...48) && all("1,000.00")?.contains(2000) == true)
        for text in ["", "Ana", "555-0142", "12:30", "0", "7 apples and pears", "10001 Main Street", "1.5", "8.250 in", "1.200 px", "2,54 cm", "1,000,000", "9,000,000,000,000,000,000"] { #expect(all(text) == nil, "\(text)") }
        #expect(all("999,999").map { $0.count < 9000 } == true)
        #expect(all("12") { $0.isText = true } == nil && all("12") { $0.isSecret = true } == nil && all("12") { $0.name = "Search" } == nil)
        // Only then it is a question of how far.
        let screen = screen([Control(id: 1, kind: .field, name: "Font Size", value: "12 pt")])
        #expect(Lesson.detail(of: .control(1), on: screen, said: "make it 14") == .words && Lesson.detail(of: .control(1), on: screen, said: "a bit bigger") == .number("12 pt", Array(1...48)))
    }

    @Test func someButtonsOnlyEndWhatSomebodyHasFilledIn() {
        func ends(_ name: String) -> Bool { Safety.onlyEnds(Control(id: 1, kind: .button, name: name, part: .dialog)) }
        for name in ["OK", "Save", "Rename", "Replace All", "Done", "Create"] { #expect(ends(name), "\(name)") }
        for name in ["Print", "Send", "Delete", "Don't Save", "Move to Trash", ""] { #expect(!ends(name), "\(name)") }
    }

    @Test func aButtonMeansWhatTheQuestionAboveItSays() {
        #expect(level("OK", part: .dialog, dialog: "Delete 40 photos? This can't be undone.") == .asks)
        #expect(level("OK", part: .dialog, dialog: "Your file was saved.") == .waits)
        #expect(level("Continue", part: .dialog, dialog: "Your card will be charged $9.99.") == .asks)
        #expect(level("Delete", part: .dialog, dialog: "Are you sure you want to permanently erase the items?") == .asks)
        #expect(level("Cancel", part: .dialog, dialog: "Delete 40 photos? This can't be undone.") != .asks)
        #expect(level("Next month") == .free)
    }

    /// The word on the button may be one that nobody has thought of. What the box says and how it asks tells more.
    @Test(arguments: [("Archive Channel", "Archive this channel? It is archived for everyone."), ("Cancel Order", "Are you sure you want to cancel your order?"), ("Close", "Close board?"), ("Stop", "Stop the backup?"),
                      ("Refund", "Refund payment. It takes 5 days to arrive."), ("Unfriend", "Remove Theo as your friend?"), ("Terminate", "Terminate the server? Its disk is deleted."), ("Leave", "Changes you made may not be saved."),
                      ("No", "Save changes to Budget before closing?"), ("Shut Down", "Are you sure you want to shut down your computer now?"), ("Start Free Trial", "Free for a month, then $9.99/month."), ("OK", "“Trip” would like to access your contacts."),
                      ("Delete and Report Spam", "This sender isn't in your contacts."), ("Forward", "Forward this message. Theo: The numbers are in"), ("Open", "“Trip” is an app downloaded from the internet. Are you sure you want to open it?"), ("Replace", "“Budget.txt” already exists. Do you want to replace it?"),
                      ("Yes, cancel", "Cancel your appointment on May 12?")] as [(String, String)])
    func aBoxTellsWhatItsButtonDoes(_ name: String, _ dialog: String) { #expect(level(name, part: .dialog, dialog: dialog) == .asks) }

    @Test(arguments: [("Save", "Do you want to save the changes you made to “Budget”? Your changes will be lost if you don't save them."), ("Save", "Do you want to keep this new document “Untitled”? You can't undo this action."),
                      ("Move to Trash", "Are you sure you want to delete “Old.txt”? You can restore it from the Trash."), ("Next", "Create new post"), ("Close", "Get 10% off your first purchase."), ("Maybe later", "Get 10% off your first purchase."),
                      ("Stop", "“Budget.txt” already exists. Do you want to replace it?"), ("Block", "Allow meet.example.com to use your camera?"), ("Keep Editing", "Discard this post?"), ("Replace All", "Find and replace. Find. Replace with"),
                      ("Continue", "Welcome back. Email. Password"), ("Got it", "You can now send photos."), ("Learn More", "You can now send photos."), ("Install Update", "Trip 2.0 is available. Would you like to download it now?"), ("Open Trip", "Open Trip? example.com wants to open this application."),
                      ("Reject all", "Want to know more? You can accept or reject all of them."), ("No thanks", "Save 10% on your first order. Prices have changes every day."), ("Only This Event", "Do you want to change only this occurrence of the event, or all future ones?"),
                      ("Continue", "Quit Pages to continue the update?"), ("Review Changes…", "Do you want to review the changes before quitting?")] as [(String, String)])
    func turningABoxDownNeverAsks(_ name: String, _ dialog: String) { #expect(level(name, part: .dialog, dialog: dialog) != .asks) }

    @Test func whichButtonIsMeantByAWarningDependsOnTheOthers() {
        func level(_ others: [Control]) -> Risk {
            Safety.level(of: .press(1), on: screen([Control(id: 1, kind: .button, name: "Copy Link", part: .dialog)] + others, dialog: "Trip. Theo: I will send you the price and the rest tomorrow"))
        }
        func button(_ id: Int, _ name: String) -> Control { Control(id: id, kind: .button, name: name, part: .dialog) }
        #expect(level([button(2, "Close")]) == .asks && level([button(2, "Close"), button(3, "Like")]) == .waits)
        let choice = Control(id: 1, kind: .option, name: "Delete the photos too", part: .dialog)
        #expect(Safety.level(of: .press(1), on: screen([choice, button(2, "OK")], dialog: "Delete this album?")) == .waits)
        // A question in a form is about the form.
        let form = [button(1, "Create"), Control(id: 2, kind: .field, name: "Title", part: .dialog)], asks = "Create board. What is a board?"
        #expect(Safety.level(of: .press(1), on: screen(form, dialog: asks)) == .waits && Safety.level(of: .press(1), on: screen([form[0]], dialog: asks)) == .asks)
    }

    @Test func returnPressesTheMainButtonOfABox() {
        func key(_ main: String, _ dialog: String) -> Risk {
            var screen = screen([Control(id: 1, kind: .button, name: main, part: .dialog)], dialog: dialog)
            screen.mainButton = 1
            return Safety.level(of: .key("return"), on: screen)
        }
        #expect(key("Send", "New message to Nora") == .asks && key("Erase", "Erase this disk?") == .asks)
        #expect(key("Save", "Do you want to save the changes? Your changes will be lost if you don't save them.") == .waits && key("Cancel", "Erase this disk?") == .waits)
        // A comment under a photo that a page shows in a box.
        var field = Control(id: 1, kind: .field, name: "Write a comment…", value: "Nice!", part: .dialog)
        field.isText = true
        #expect(Safety.level(of: .key("return"), on: screen([field], focus: 1, dialog: "Trip")) == .asks)
    }

    @Test func agreeingToBeTrackedAlwaysAsks() {
        let cookies = "We value your privacy. We need your consent so that we and our partners can store cookies on this device."
        for name in ["AGREE", "Accept", "Accept all", "OK", "Continue", "Yes, I agree"] { #expect(level(name, part: .dialog, dialog: cookies) == .asks, "\(name)") }
        for name in ["Accept all cookies", "Accept all", "Accept the terms"] { #expect(level(name) == .asks, "\(name)") }  // A banner that doesn't call itself a box.
        for name in ["MORE OPTIONS", "Reject all", "Manage preferences"] { #expect(level(name, part: .dialog, dialog: cookies) != .asks, "\(name)") }
        #expect(level("Accept", part: .dialog, dialog: "June invited you to Lunch, Friday at 12:30.") == .waits)
        #expect(level("Agree", part: .dialog, dialog: "Software License Agreement") == .asks)
    }

    @Test func returnCanSend() {
        func key(_ screen: Screen) -> Risk { Safety.level(of: .key("return"), on: screen) }
        var box = Control(id: 1, kind: .field, name: "Message", value: "See you soon")
        let search = Control(id: 1, kind: .field, name: "Search Google or type a URL", value: "cats")
        for app in ["com.apple.MobileSMS", "com.google.Chrome", "org.someones.chat"] { #expect(key(screen([box], bundle: app, focus: 1)) == .asks, "\(app)") }
        #expect(key(screen([search], focus: 1)) == .waits)
        // Something else has the keyboard, or nobody knows what.
        var other = screen([box])
        #expect(key(other) == .asks && Safety.level(of: .key("space"), on: other) == .waits)
        other.isFocusElsewhere = true
        #expect(key(other) == .waits)
        // In a document it starts a new line. In a big message box it may still send.
        box.isText = true
        var document = screen([box], focus: 1)
        #expect(key(document) == .asks)
        document.commands = [Control(id: 9, kind: .command, name: "Save…", part: .menuBar)]
        #expect(key(document) == .waits)
        // In a terminal it runs what is written there, also in one that is part of an editor.
        #expect(key(Screen(version: 1, controls: [box.with { $0.name = "Terminal 1, zsh" }], commands: document.commands, focus: 1)) == .asks)
        document.isShell = true
        #expect(key(document) == .asks)
        // It says it is empty, but some editors never say what is in them.
        #expect(key(screen([Control(id: 1, kind: .field, name: "Message")], focus: 1)) == .asks)
        // A file that is being renamed in a list.
        let row = Control(id: 2, kind: .row, name: "Notes.txt", box: Box(x: 0, y: 0, width: 200, height: 20)), name = Control(id: 1, kind: .field, name: "Notes.txt", value: "Notes 2.txt", box: Box(x: 20, y: 2, width: 100, height: 16))
        #expect(key(screen([row, name], focus: 1)) == .waits)
        #expect(key(screen([], dialog: "Erase this disk?")) == .asks)
        #expect(Safety.level(of: .key("cmd shift q"), on: screen([])) == .asks)
        #expect(Safety.level(of: .key("copy"), on: screen([])) == .waits)
    }

    /// Return and the space bar press the button that has the keyboard, so they are as risky as that button.
    @Test func aKeyIsAsRiskyAsWhatItPresses() {
        for key in ["return", "space"] {
            func risk(_ name: String, _ kind: Control.Kind = .button) -> Risk { Safety.level(of: .key(key), on: screen([Control(id: 1, kind: kind, name: name)], focus: 1)) }
            #expect(risk("Send") == .asks && risk("Delete All") == .asks && risk("Buy now", .link) == .asks && risk("Firewall", .checkbox) == .asks, "\(key)")
            #expect(risk("Cancel") == .waits && risk("Show more") == .waits && risk("Delete all my mail, Theo", .row) == .waits, "\(key)")
        }
    }

    @Test func aCommentIsSentByTheWordThatOpensIt() {
        func level(_ name: String, _ text: String, part: Part = .content, isWeb: Bool = true) -> Risk {
            let field = Control(id: 2, kind: .field, name: "Add a comment…", value: text, part: part).with { $0.isText = true }
            return Safety.level(of: .press(1), on: screen([Control(id: 1, kind: .button, name: name, part: part).with { $0.isWeb = isWeb }, field], focus: 2, dialog: part == .dialog ? "Trip" : ""))
        }
        for name in ["Comment", "Reply", "Add comment"] {
            #expect(level(name, "Nice photo!") == .asks && level(name, "Nice photo!", part: .dialog) == .asks && level(name, "") == .waits, "\(name)")
        }
        // In Mail that starts another answer.
        #expect(level("Reply", "Dear Nora", isWeb: false) == .waits && level("Bold", "Nice photo!") == .waits)
    }

    @Test func itSaysWhatWillBeHit() {
        func hits(_ kind: Control.Kind, _ name: String, called: String? = nil) -> Bool {
            let control = Control(id: 1, kind: kind, name: name)
            return Safety.hitsSelection(Step(id: 1, action: .press(1), control: control, name: called ?? name), on: screen([control]))
        }
        #expect(hits(.button, "Delete") && hits(.command, "Move to Trash", called: "File > Move to Trash") && hits(.option, "Mark as Read"))
        #expect(!hits(.button, "New Folder") && !hits(.row, "Delete me, Theo"))
        #expect(!hits(.button, "Eject", called: "Eject (Backup)"))  // That one says itself what it is about.
        let field = Control(id: 1, kind: .field, name: "Note")
        #expect(Safety.hitsSelection(Step(id: 1, action: .key("delete")), on: screen([field])) && !Safety.hitsSelection(Step(id: 1, action: .key("delete")), on: screen([field], focus: 1)))
    }

    @Test func guardsAskAndOtherSwitchesDont() {
        #expect(Safety.level(of: .set(1, "off"), on: screen([Control(id: 1, kind: .checkbox, name: "Firewall", value: "on")])) == .asks)
        #expect(Safety.level(of: .set(1, "off"), on: screen([Control(id: 1, kind: .checkbox, name: "Dark", value: "on")])) == .free)
        // Pressing a switch turns it too.
        #expect(level("Firewall", .checkbox) == .asks && level("I agree to the terms", .checkbox) == .asks && level("Show password", .checkbox) == .waits && level("Dark", .checkbox) == .free)
        #expect(Safety.level(of: .press(9), on: screen([])) == .asks)
        #expect(level("Remote Login", .checkbox) == .asks && level("Launch at login", .checkbox) == .free)
        #expect(level("Confirm", part: .dialog, dialog: "Choose your time zone.") == .waits && level("Confirm", part: .dialog, dialog: "Your card will be charged.") == .asks)
    }

    @Test func onlyTheRightWordsConfirm() {
        let step = Step(id: 1, action: .press(1), control: Control(id: 1, kind: .button, name: "Send"))
        for yes in ["Send it.", "yes, send it", "Go ahead.", "do it"] { #expect(Safety.confirms(yes, step), "\(yes)") }
        for no in ["yes", "okay", "don't send it", "no, wait", "the weather today", "do"] { #expect(!Safety.confirms(no, step), "\(no)") }
        // The verb is in there, but they want something else.
        for no in ["send it to Bob instead", "send Bob a message", "send the other one", "send all of them", "send it later", "do it tomorrow", "okay, open Safari", "press the other one"] {
            #expect(!Safety.confirms(no, step) && !Speech.agrees(no, to: Safety.names(of: step)), "\(no)")
        }
        // Asking about it is no order.
        for no in ["Did you send it?", "did I send it", "you send it", "I did send it", "okay, did you send it?", "do I press it?", "did you do it", "do you press it",
                   "okay, did it send?", "okay, do I send it?", "I send it", "the ones I send"] {
            #expect(!Safety.confirms(no, step) && !Speech.agrees(no, to: Safety.names(of: step)), "\(no)")
        }
        for yes in ["um, just do it", "go ahead and send it", "please press send", "yeah, do that", "ok click it now"] { #expect(Safety.confirms(yes, step), "\(yes)") }
        let ok = Step(id: 1, action: .press(1), control: Control(id: 1, kind: .button, name: "OK"))
        #expect(!Safety.confirms("ok", ok) && Safety.confirms("do it", ok))
        // What it happens to was in the question too.
        var delete = Step(id: 1, action: .press(1), control: Control(id: 1, kind: .button, name: "Delete Report"))
        delete.about = ["Kitchen quote", "Old draft"]
        for yes in ["delete it", "delete the kitchen quote and the old draft", "delete report", "yes, delete them please"] { #expect(Safety.confirms(yes, delete), "\(yes)") }
        for no in ["delete the other one", "delete the new draft", "kitchen quote", "delete all"] { #expect(!Safety.confirms(no, delete), "\(no)") }
    }

    /// Typed words are meant for the app, so a plain yes is enough. But it has to be only that.
    @Test func aTypedYesIsOnlyAYes() {
        for yes in ["yes", "y", "Yes please", "ok", "okay, do it", "sure", "yep, that one", "that's right", "of course", "go ahead", "yes, the kitchen quote"] { #expect(Speech.agrees(yes, to: ["Kitchen quote"]), "\(yes)") }
        for no in ["", "n", "no", "nah", "okay, don't send it", "ok wait", "okay open safari", "yes, the other one", "yes and then archive it", "the right one", "please", "kitchen quote"] {
            #expect(!Speech.agrees(no, to: ["Kitchen quote"]), "\(no)")
        }
        for yes in ["yes, thank you", "yes I did", "I want that one"] { #expect(Speech.agrees(yes, to: ["want"]), "\(yes)") }
        for no in ["do you want that one", "you want that one?", "did you want that one"] { #expect(!Speech.agrees(no, to: ["want"]), "\(no)") }
        #expect(Safety.refuses("n") && Safety.refuses("nah") && !Safety.refuses("the rock n roll one"))
    }

    @Test func peopleHearHowToSayYes() {
        func yes(_ name: String) -> String { Safety.yes(to: Step(id: 1, action: .press(1), control: Control(id: 1, kind: .button, name: name))) }
        #expect(yes("Send") == "send it" && yes("Delete All") == "delete it" && yes("OK") == "do it" && yes("Turn Off") == "do it" && yes("") == "do it" && yes("Shut Down") == "do it" && yes("Leave Page") == "do it")
        let leave = Step(id: 1, action: .press(1), control: Control(id: 1, kind: .button, name: "Leave Page"))
        #expect(!Safety.confirms("leave it", leave) && Safety.refuses("leave it") && Safety.refuses("just leave it as it is") && Safety.confirms("leave the page", leave))
        for name in ["Send", "Delete All", "OK", "Turn Off", "Place Order", "Leave Page", "Shut Down", "Reply"] {
            let step = Step(id: 1, action: .press(1), control: Control(id: 1, kind: .button, name: name))
            #expect(Safety.confirms(Safety.yes(to: step), step), "\(name)")
        }
    }

    // MARK: Names

    let mail = [Control(id: 1, kind: .button, name: "Inbox"), Control(id: 2, kind: .button, name: "Archive"), Control(id: 3, kind: .row, name: "Theo Lindqvist, Re: Saturday hike"),
                Control(id: 4, kind: .button, name: "7"), Control(id: 5, kind: .button, name: "add"), Control(id: 6, kind: .button, name: "Reply"), Control(id: 7, kind: .button, name: "Reply All")]

    /// Every word is about the thing itself, or about nothing in particular.
    @Test(arguments: [("open the snapshots one", "Snapshots, Today at 9:41, --, Folder", true), ("can you open up my packing list please", "Packing list.txt", true), ("show the path bar", "Show Path Bar", true),
                      ("go to the tickets folder", "Tickets", true), ("open the snapshots as a list", "Snapshots", false), ("rename snapshots", "Snapshots", false), ("put the snapshots", "Snapshots", false),
                      ("open the first one", "Snapshots", false), ("open the one", "One", false), ("open today", "Snapshots, Today at 9:41, --, Folder", false), ("snapshots", "Snapshots", false)])
    func thereIsNothingElseInWhatTheySay(_ said: String, _ name: String, _ isAll: Bool) { #expect(Names.isAll(said, name) == isAll) }

    /// Whoever counts to something says just as much about it as somebody who reads out its name.
    @Test(arguments: [("open the third one", "the third one", true), ("okay, play the second song please", "the second song", true), ("open number 3", "number 3", true), ("click on the last snapshots one", "the last one", true),
                      ("open the third one as a list", "the third one", false), ("rename the third one", "the third one", false), ("open the third one", "the second one", false)])
    func countingToItIsAsGoodAsItsName(_ said: String, _ words: String, _ isAll: Bool) { #expect(Names.isAll(said, "Snapshots, Today at 9:41, --, Folder", counted: [words]) == isAll) }

    @Test(arguments: [("call that one Bills", ["call", "bills"]), ("please select the receipts folder", ["select"]), ("hmm the receipts one, name it Bills please", ["name", "bills"]), ("receipts", []), ("get rid of it", ["get", "rid"])] as [(String, [String])])
    func whatElseTheySay(_ said: String, _ rest: [String]) { #expect(Names.rest(of: said, besides: "Receipts, Today at 9:41, --, Folder") == rest) }

    @Test func plainCodeKnowsTheObviousOnes() {
        let here = Screen(version: 1, controls: mail, commands: [Control(id: 20, kind: .command, name: "New Folder"), Control(id: 21, kind: .command, name: "Export as PDF…")])
        func instant(_ text: String) -> Action? { Names.instant(text, on: here, apps: ["Safari", "Google Chrome", "System Settings", "Notes"]) }
        #expect(instant("Archive.") == .press(2))
        #expect(instant("press the archive button") == .press(2))
        #expect(instant("hey, can you open my inbox please") == .press(1))
        #expect(instant("open the inbox") == .press(1))
        #expect(instant("seven") == .press(4))
        #expect(instant("plus") == .press(5))
        #expect(instant("reply") == .press(6))
        #expect(instant("Reply all.") == .press(7))
        #expect(instant("Open Safari.") == .open(app: "Safari"))
        #expect(instant("can you open Chrome") == .open(app: "Google Chrome"))
        #expect(instant("open settings") == .open(app: "System Settings"))
        #expect(instant("scroll down please") == .scroll(.down))
        #expect(instant("scroll all the way up") == .scroll(.top))
        #expect(instant("press enter") == .key("return"))
        #expect(instant("paste it here") == .key("paste"))
        #expect(instant("new folder") == .press(20))
        #expect(instant("export as pdf") == .press(21))
        // One word too many may be the one that matters, and a row may be meant to be opened or only to be selected.
        for unclear in ["open", "the", "archive the second one", "archive this", "archive it", "open the inbox folder", "inbox of Theo", "seven hundred", "Theo said hello", "Theo Lindqvist", "", "open sesame"] {
            #expect(instant(unclear) == nil, "\(unclear)")
        }
    }

    /// "It" and "to the" only point at what is there. When the other words are the whole name, that's what they have said.
    @Test func wordsThatOnlyPointChangeNothing() {
        let commands = ["Rotate Left", "Rotate Right", "Move to Trash", "Send to Back", "Hide Toolbar", "Show in Enclosing Folder", "Save As…", "Duplicate"]
        let here = Screen(version: 1, controls: [Control(id: 1, kind: .button, name: "Add to Favorites"), Control(id: 2, kind: .button, name: "Rotate"), Control(id: 3, kind: .checkbox, name: "Repeat Song")],
                          commands: commands.enumerated().map { Control(id: 20 + $0.offset, kind: .command, name: $0.element) })
        for (said, id) in [("rotate it to the left", 20), ("Rotate this to the right, please.", 21), ("can you move that to the trash", 22), ("send it to the back", 23), ("hide that toolbar", 24),
                           ("show me this in the enclosing folder", 25), ("add it to my favorites", 1)] {
            #expect(Names.instant(said, on: here) == .press(id), "\(said)")
        }
        // The rest has to be the whole name and nothing else, "save this as" is waiting for more, and one word is too little to go by.
        for unclear in ["rotate it", "duplicate this", "rotate it to the left a bit", "don't move it to the trash", "send it to the back office", "save this as", "to the left", "repeat this song"] {
            #expect(Names.instant(unclear, on: here) == nil, "\(unclear)")
        }
        // A button in the window comes before a command in the menus, as it does with an exact name. Of two there's something to decide, and what is grayed out can't be pressed.
        #expect(Names.instant("rotate it to the left", on: here.after { $0.controls.append(Control(id: 4, kind: .button, name: "Rotate Left")) }) == .press(4))
        #expect(Names.instant("move it to the trash", on: here.after { $0.commands.append(Control(id: 30, kind: .command, name: "Move That to the Trash")) }) == nil)
        #expect(Names.instant("rotate it to the left", on: here.after { $0[20].isEnabled = false }) == nil)
    }

    @Test func makingSomethingNewGoesByItsWholeName() {
        let here = Screen(version: 1, controls: [Control(id: 1, kind: .button, name: "New Note"), Control(id: 2, kind: .button, name: "New Event")],
                          commands: [Control(id: 3, kind: .command, name: "New Folder"), Control(id: 4, kind: .command, name: "New Window"), Control(id: 5, kind: .command, name: "New Drawing Layer")])
        for (said, name) in [("Make a new tab.", "new tab"), ("create a new folder", "new folder"), ("start a new note", "new note"), ("add a new event", "new event"),
                             ("make me a new window", "new window"), ("could you begin us another new drawing layer please", "new drawing layer"), ("create new note", "new note")] {
            let action = Names.instant(name, on: here)
            #expect(action != nil && Names.instant(said, on: here) == action, "\(said)")
        }
        for said in ["make a new folder called Trips", "make it new", "start new", "add new", "make a folder", "add a note", "create the event", "make a new tab and close it"] {
            #expect(Names.instant(said, on: here) == nil, "\(said)")
        }
        #expect(Names.instant("make a new tab", on: here.after { $0.dialog = "Save?" }) == nil)
        #expect(Names.instant("create a new folder", on: here.after { $0[3].isEnabled = false }) == nil)
        #expect(Names.instant("add a new event", on: here.after { $0.controls.append(Control(id: 6, like: $0[2])) }) == nil)
        let literal = here.after { $0.controls.append(Control(id: 7, kind: .button, name: "Make a New Tab")) }
        #expect(Names.instant("make a new tab", on: literal) == .press(7))
        #expect(Names.instant("make a new tab", on: literal.after { $0[7].isEnabled = false }) == nil)
        #expect(Names.instant("start a new tab", on: here, apps: ["New Tab"]) == .open(app: "New Tab"))
    }

    @Test func onlyACountedControlOfTheKindTheySayIsPressed() {
        let tabs = ["Tracks", "Rivers", "Bridges"].enumerated().map { i, name in Control(id: i + 1, kind: .tab, name: name, part: .tabs) }
        let buttons = [Control(id: 4, kind: .button, name: "Glide"), Control(id: 5, kind: .button, name: "Turn")]
        let window = screen(tabs + buttons)
        for (said, id) in [("Go to the first tab.", 1), ("open the last tab", 3), ("switch to tab three", 3), ("switch to tab 2", 2),
                           ("click the second button", 5), ("please press the last button", 5), ("tap on the 2nd tab", 2), ("open the second to last tab", 2)] {
            #expect(Names.instant(said, on: window) == .press(id), "\(said)")
        }
        for said in ["close the first tab", "move the second tab", "delete the third tab", "the first tab", "go to the first tab about trains",
                     "open the last tab again", "click the second button and go back", "open the first tab and the last tab", "open tab four", "press the third button",
                     "switch to tab three and close it", "click the one above the second button", "go to the first one", "open the second result"] {
            #expect(Names.instant(said, on: window) == nil, "\(said)")
        }
        let choices = screen([Control(id: 6, kind: .option, name: "Dawn"), Control(id: 7, kind: .option, name: "Dusk")])
        #expect(Names.instant("press the second option", on: choices) == .press(7))
        #expect(Names.instant("open the last choice", on: choices) == nil)
        let rows = screen([Control(id: 8, kind: .row, name: "Top"), Control(id: 9, kind: .row, name: "Bottom")])
        for said in ["open the first row", "open the second one", "click the first result"] { #expect(Names.instant(said, on: rows) == nil) }
        let literal = window.after { $0.controls.append(Control(id: 10, kind: .tab, name: "First Tab", part: .tabs)) }
        #expect(Names.instant("open the first tab", on: literal) == .press(10))
    }

    @Test func countingNeedsOneCompleteList() {
        let tabs = [Control(id: 1, kind: .tab, name: "Slate", part: .tabs), Control(id: 2, kind: .tab, name: "Pine", part: .tabs)]
        let window = screen(tabs)
        for uncertain in [window.after { $0.isPartial = true }, window.after { $0.isLoading = true }, window.after { $0.version = 0 },
                          window.after { $0[1].isEnabled = false }, window.after { $0.dialog = "Keep changes?" },
                          window.after { $0[2].isWeb = true }, window.after { $0[2].list = 9 }, window.after { $0[2].under = "Later" }] {
            #expect(Names.instant("go to the first tab", on: uncertain) == nil)
        }
        let pair = [Control(id: 3, kind: .button, name: "Slower"), Control(id: 4, kind: .button, name: "Faster")]
        let others = [Control(id: 5, kind: .button, name: "Larger"), Control(id: 6, kind: .button, name: "Smaller")]
        for other in [others.map { $0.with { $0.part = .toolbar } }, others.map { $0.with { $0.under = "Size" } }, others.map { $0.with { $0.list = 12 } }] {
            #expect(Names.instant("click the second button", on: screen(pair + other)) == nil)
        }
        func links(_ x: Double, _ width: Double, from id: Int) -> [Control] {
            (0...2).map { i in Control(id: id + i, kind: .link, name: "Wing \(id + i)", box: Box(x: x, y: Double(i) * 40, width: width, height: 20)).with { ($0.list, $0.isWeb) = (8, true) } }
        }
        let titles = links(10, 250, from: 10)
        #expect(Names.instant("open the first link", on: screen(titles)) == .press(10))
        #expect(Names.instant("open the first link", on: screen(titles + links(300, 60, from: 20))) == nil)
    }

    @Test func backToSomethingNamedGoesThere() {
        let apps = ["Pineglass"], back = Control(id: 1, kind: .button, name: "Back"), shelf = Control(id: 2, kind: .tab, name: "Tide Shelf")
        let window = screen([back, shelf, Control(id: 3, kind: .button, name: "Previous")])
        for start in ["go back to", "switch back to", "get back to", "take me back to", "return to", "take me to"] {
            #expect(Names.instant(start + " Pineglass.", on: window, apps: apps) == .open(app: "Pineglass"), "\(start)")
            #expect(Names.instant("please " + start + " the tide shelf", on: window, apps: apps) == .press(2), "\(start)")
        }
        #expect(Names.instant("go back", on: window) == .press(1))
        #expect(Names.instant("go back", on: screen([])) == .key("back"))
        for said in ["go back to the previous page", "go back to where I was", "go back to the top", "go back to Pineglass later", "send it back to Pineglass", "take the shelf to Pineglass"] {
            #expect(Names.instant(said, on: window, apps: apps) == nil, "\(said)")
        }
        let literal = Control(id: 4, kind: .button, name: "Back to Pineglass")
        #expect(Names.instant("go back to Pineglass", on: screen([literal]), apps: apps) == .press(4))
        #expect(Names.instant("go back to tide shelf", on: screen([shelf, Control(id: 5, like: shelf)])) == nil)
        #expect(Names.instant("go back to tide shelf", on: screen([shelf.with { $0.isEnabled = false }]), apps: [shelf.name]) == nil)
        #expect(Names.instant("go back to the previous page", on: screen([]), apps: ["Previous Page"]) == nil)
        #expect(Names.instant("go back to Last Light", on: window, apps: ["Last Light"]) == .open(app: "Last Light"))
        #expect(Names.instant("return to the first tab", on: screen([shelf.with { $0.part = .tabs }]).after { $0.isPartial = true }) == nil)
    }

    @Test func withSomethingInFrontTheWindowIsNotTheirsToUse() {
        let window = Screen(version: 1, controls: [Control(id: 1, kind: .button, name: "Reload")])
        var covered = window
        covered.behind = [Control(id: 2, kind: .button, name: "Sidebar")]
        for text in ["go back", "close tab", "close the window", "save it"] { #expect(Names.instant(text, on: window) != nil && Names.instant(text, on: covered) == nil, "\(text)") }
        #expect(Names.instant("scroll down", on: covered) == .scroll(.down) && Names.instant("press escape", on: covered) == .key("escape"))
    }

    @Test func twoControlsWithOneNameNeedMoreWords() {
        let two = [Control(id: 1, kind: .button, name: "Reply"), Control(id: 2, kind: .button, name: "Reply")]
        #expect(Names.instant("reply", on: Screen(version: 1, controls: two)) == nil)
        // The small link at the bottom of a shop only has the name. Whoever points at it with "click" wants just that.
        var link = Control(id: 1, kind: .link, name: "Facebook")
        (link.isWeb, link.isAbroad) = (true, true)
        for text in ["open Facebook", "go to facebook", "take me to Facebook"] { #expect(Names.instant(text, on: Screen(version: 1, controls: [link])) == nil, "\(text)") }
        #expect(Names.instant("click Facebook", on: Screen(version: 1, controls: [link])) == .press(1))
        link.isAbroad = false
        #expect(Names.instant("open Facebook", on: Screen(version: 1, controls: [link])) == .press(1))
        // A page, a section, a button: whatever they call it, only one thing goes by that name.
        let news = Control(id: 5, kind: .link, name: "News"), sport = Control(id: 6, kind: .link, name: "Sport"), site = Screen(version: 1, controls: [news, sport])
        for text in ["open the sport page", "go to the sport section", "press the sport button", "take me to the sport page please"] { #expect(Names.instant(text, on: site) == .press(6), "\(text)") }
        for text in ["open the sport tab", "open the sports car page", "open the page"] { #expect(Names.instant(text, on: site) == nil, "\(text)") }
        #expect(Names.instant("open the sport page", on: Screen(version: 1, controls: [sport, Control(id: 7, kind: .button, name: "Sport")])) == nil)
        let folder = [Control(id: 1, kind: .row, name: "docs, (Directory)"), Control(id: 2, kind: .link, name: "Docs")]
        #expect(Names.instant("open the docs folder", on: Screen(version: 1, controls: folder)) == nil)
        // A place in the sidebar and a folder in the list, both called Photos. Only the person knows which one.
        let place = Control(id: 1, kind: .row, name: "Photos", part: .sidebar), list = Control(id: 2, kind: .row, name: "Photos, Today at 6:15 PM, --, Folder")
        for text in ["photos", "open the photos folder"] {
            #expect(Names.instant(text, on: Screen(version: 1, controls: [place])) == .press(1), "\(text)")
            for all in [[place, list], [list]] { #expect(Names.instant(text, on: Screen(version: 1, controls: all), apps: ["Photos"]) == nil, "\(text)") }
        }
        // The app of that name is only meant when nothing here is.
        #expect(Names.instant("open the photos app", on: Screen(version: 1, controls: [place, list]), apps: ["Photos"]) == .open(app: "Photos"))
        var covered = Screen(version: 1)
        covered.behind = [place]
        #expect(Names.instant("open photos", on: covered, apps: ["Photos"]) == nil)
        #expect(Names.instant("sign in", on: Screen(version: 1, controls: [Control(id: 1, kind: .button, name: "Sign up")])) == nil)
    }

    @Test func whatIsGrayOrASwitchNeedsAnotherLook() {
        var back = Control(id: 1, kind: .button, name: "Back"), bold = Control(id: 2, kind: .checkbox, name: "Bold"), command = Control(id: 3, kind: .command, name: "Bold")
        func instant(_ text: String) -> Action? { Names.instant(text, on: Screen(version: 1, controls: [back, bold], commands: [command])) }
        #expect(instant("go back") == .press(1) && instant("bold") == .press(3))
        // There may be another way back, and pressing keys that do nothing isn't one.
        back.isEnabled = false
        command.isEnabled = false
        #expect(instant("go back") == nil && instant("bold") == nil)
        command.isEnabled = true
        bold.isEnabled = false
        #expect(instant("bold") == nil)
    }

    /// Whoever says which switch and which way has said all of it, so nobody has to think about that.
    @Test func aSwitchCalledByItsNameNeedsNoModel() {
        let lamp = Control(id: 1, kind: .checkbox, name: "Lamp", value: "off"), quiet = Control(id: 2, kind: .checkbox, name: "Do Not Disturb", value: "on"), lights = Control(id: 3, kind: .button, name: "Lights")
        func instant(_ text: String, _ controls: [Control]) -> Action? { Names.instant(text, on: Screen(version: 1, controls: controls)) }
        for said in ["Turn on the lamp.", "turn the lamp on", "switch on the lamp", "could you switch the lamp on please", "um, turn on the lamp"] { #expect(instant(said, [lamp, quiet, lights]) == .set(1, "on"), "\(said)") }
        for said in ["turn off do not disturb", "Switch Do Not Disturb off."] { #expect(instant(said, [lamp, quiet, lights]) == .set(2, "off"), "\(said)") }
        // A word too many, no way, no name, another kind of thing.
        for unclear in ["turn on the lamp and make it green", "turn on the desk lamp", "turn the lamp", "turn on", "turn it on", "turn on the lights", "turn up the lamp", "turn on and off"] { #expect(instant(unclear, [lamp, quiet, lights]) == nil, "\(unclear)") }
        // Two of that name, a gray one, and one behind a box in front.
        #expect(instant("turn on the lamp", [lamp, Control(id: 4, kind: .button, name: "Lamp")]) == nil)
        var gray = lamp, covered = Screen(version: 1)
        gray.isEnabled = false
        covered.behind = [lamp]
        #expect(instant("turn on the lamp", [gray]) == nil && Names.instant("turn on the lamp", on: covered) == nil)
    }

    // MARK: Speech

    @Test func unfinishedWords() {
        for text in ["open the", "Reply to", "um", "archive this and", "uhh", ""] { #expect(Speech.isUnfinished(text), "\(text)") }
        for text in ["open the inbox", "Reply.", "umbrella", "archive it"] { #expect(!Speech.isUnfinished(text), "\(text)") }
    }

    @Test func whichOneTheyMean() {
        let mail = ["Drafts", "Old drafts", "Priya, Dinner on Friday"]
        for (said, n) in [("drafts", 0), ("the old ones", nil), ("old drafts", 1), ("old", 1), ("Priya's", 2), ("the one about dinner", nil), ("dinner on Friday", 2), ("the second one", 1), ("two", 1), ("3", 2),
                          ("number one", 0), ("the last one", 2), ("yes", nil), ("the first", 0), ("I mean the one from Priya", 2), ("no", nil), ("not drafts", nil), ("one", nil), ("", nil)] as [(String, Int?)] {
            #expect(Speech.choice(said, among: mail) == n, "\(said)")
        }
        #expect(Speech.choice("yes", among: ["Drafts"]) == 0 && Speech.choice("yeah that one", among: ["Drafts"]) == 0 && Speech.choice("the last one", among: ["Drafts"]) == nil)
        #expect(Speech.choice("the fourth one", among: mail) == nil && Speech.choice("the third one", among: ["A", "B"]) == nil)
        #expect(Speech.choice("yes the second one", among: mail) == 1 && Speech.choice("okay", among: ["Cancel", "OK"]) == nil && Speech.choice("ok", among: ["Cancel", "OK"]) == 1)
        #expect(Speech.choice("the last one", among: ["Last Week", "Today"]) == 0)
    }

    /// Whatever somebody mumbles, it must never take the app down. The words are the ones these rules look for, in any order.
    @Test func noSentenceBringsItDown() {
        let words = "no wait stop oh um okay please sorry actually never mind don't not forget it scratch that hold on i meant the third one Theo and then open archive this to from red blue, no. wait, Oh, 5 fifteen instead but \u{2026} , é".split(separator: " ")
        var seed: UInt64 = 7
        func next(_ count: Int) -> Int {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int(seed >> 33) % count
        }
        for _ in 0..<5_000 {
            let said = (0..<next(9)).map { _ in String(words[next(words.count)]) }.joined(separator: " "), wish = Speech.wish(in: said)
            // What they want and what they took back are always their own words.
            #expect(Set(Speech.plain(wish.words + " " + wish.withdrawn)).isSubset(of: Speech.plain(said)), "\(said)")
            _ = (Speech.ends(said), Speech.afterCorrection(said), Speech.isCorrection(said), Speech.choice(said, among: ["Theo", "Archive"]), Safety.refuses(said))
        }
    }

    @Test func correctionsAndEndings() {
        #expect(Speech.isCorrection("No, drafts.") && Speech.isCorrection("um, actually the other one") && !Speech.isCorrection("notes") && !Speech.isCorrection("now open drafts"))
        // What is left of an answer without the no.
        for (said, rest) in [("No, wait, play Northbound", "play Northbound"), ("never mind, open drafts", "open drafts"), ("not that, open drafts", "open drafts"), ("not the second one", "not the second one"),
                             ("Don't delete Budget.pdf", ""), ("no, please don't", ""), ("Do not delete Budget.pdf.", ""), ("never delete that", ""), ("not delete it", ""), ("no, don't do that", ""),
                             ("Don't send it, open drafts", "open drafts"), ("no. Don't. Open drafts.", "Open drafts."), ("don't send it but save it", "save it"), ("don't open drafts instead", ""),
                             ("no thanks", ""), ("No, thank you.", ""), ("not now", ""), ("not yet", ""), ("no, not right now", ""), ("no, today", "today")] {
            #expect(Speech.afterCorrection(said) == rest, "\(said)")
        }
        for stop in ["wait", "stop", "hold on", "stop it", "Wait a second.", "Okay, stop, please."] { #expect(Speech.ends(stop) == .request, "\(stop)") }
        for no in ["no", "No, wait!", "don't", "please don't", "no, don't do that", "no, stop", "never mind", "Oh, forget it.", "scratch that", "maybe not"] { #expect(Speech.ends(no) == .step, "\(no)") }
        for no in ["no, the other one", "on", "do it", "wait for me", "don't forget the milk", ""] { #expect(Speech.ends(no) == nil, "\(no)") }
        #expect(Speech.ends("Stop listening.") == .session && Speech.ends("stop the music") == nil)
        #expect(Speech.asksNothing("Okay, thank you.") && !Speech.asksNothing("thank you card"))
    }

    @Test(arguments: [("open the first one and archive it", true), ("Drafts. The first one.", true), ("zoom in, then out", true), ("so close this and open that", true), ("Okay, close it, open the other one", true), ("wait, did it send?  No? Send it", true),
                      ("go back", false), ("Go back, please.", false), ("Ok, go back. Thank you!", false), ("open the first one and", true), ("open the first one, then", true), ("okay and now back out again", false), ("no wait, the other one", false), ("um, yeah, so, close it!", false), ("Hey - actually - mute", false), ("okay", false), ("", false)])
    func whetherTheyCouldWantTwoThings(_ text: String, _ isSo: Bool) { #expect(Speech.couldHoldMore(text) == isSo) }

    // MARK: Changes of mind

    private func left(_ said: String) -> [String] { let wish = Speech.wish(in: said); return [wish.words, wish.withdrawn] }

    @Test func nothingIsLeftOfWhatTheyTakeBack() {
        for (said, withdrawn) in [("Archive this, no wait.", "Archive this,"), ("delete the second one. Never mind.", "delete the second one."), ("open drafts no forget it", "open drafts"),
                                  ("close this window, actually, don't", "close this window,"), ("print it, uh, hold on", "print it,"), ("Copy that. Scratch what I said.", "Copy that."),
                                  ("show my photos, never mind, I don't need it anymore", "show my photos,"), ("archive this, no, leave it", "archive this,"), ("mute this, maybe later", "mute this,"),
                                  ("close the tab, I'm sorry, I changed my mind", "close the tab,"), ("play some jazz, oh, ignore that last part", "play some jazz,")] {
            #expect(left(said) == ["", withdrawn], "\(said)")
        }
    }

    @Test func somethingElseTakesThePlaceOfWhatTheyTakeBack() {
        for joint in [", no wait, ", ", never mind, ", " no actually ", ". Sorry, I mean ", ", hmm, or rather, ", ", that's not what I meant, ", ". Oh, you know what, forget it, ", ", wait a second, ", ", how about "] {
            #expect(left("open drafts" + joint + "archive this") == ["archive this", "open drafts" + (joint.first == " " ? "" : String(joint.first!))], "\(joint)")
        }
        // Whoever changes their mind twice wants the last one.
        #expect(left("open drafts, no wait, archive this, no, mute it") == ["mute it", "archive this,"])
        #expect(left("open drafts, no wait, archive this, never mind") == ["", "archive this,"])
        #expect(left("archive this, never mind. Forget it.") == ["", "archive this,"])
        for leave in ["leave it open", "leave them", "keep it as it was", "leave them the way they are", "keep it light", "leave them closed, please"] { #expect(left("close this, no, \(leave)") == ["", "close this,"], "\(leave)") }
        // "Forget it" is about all of it, and not only about the last part.
        #expect(left("mute this and open drafts, forget it, open the letter") == ["open the letter", "mute this and open drafts,"])
        #expect(left("show me December twelfth, sorry, the thirteenth") == ["show me December thirteenth", ""])
        #expect(left("Show me December 12th. Sorry, the 13th.") == ["Show me December 13th.", ""])
        // "Keep it light" says how it stays, and this says what else to do.
        #expect(left("close this, no, keep it and print the list") == ["keep it and print the list", "close this,"])
        #expect(left("close this, no, leave that group") == ["leave that group", "close this,"])
        #expect(left("give the dog the red bowl, no, the blue bowl") == ["give the dog the blue bowl", ""])
        // The same verb in the middle of another sentence has nothing to do with it.
        #expect(left("show me where the old files go, no wait, go to drafts") == ["go to drafts", "show me where the old files go,"])
    }

    /// A correction stands for as much as it says itself. Everything they have said around that still counts.
    @Test func whatTheyDidNotCorrectStillCounts() {
        for (said, meant) in [("work out twelve times fifteen on the calculator, no sorry, I mean times sixteen", "work out twelve times sixteen on the calculator"),
                              ("set an alarm for seven in the morning, no, eight", "set an alarm for eight in the morning"), ("Make it fifteen percent bigger. No, twenty.", "Make it twenty percent bigger"),
                              ("go to the second page of the letter, no, the third", "go to the third page of the letter"), ("remind me on Friday to call the bank, no, Saturday", "remind me on Saturday to call the bank"),
                              ("send a mail to Priya about the invoice, no, Theo", "send a mail to Theo about the invoice"), ("open the second page and zoom in, no, out", "open the second page and zoom out")] {
            #expect(left(said) == [meant, ""], "\(said)")
        }
        for (said, meant) in [("work out twelve times fifteen on the calculator, no, twelve times sixteen", "work out twelve times sixteen on the calculator"),
                              ("order four shelves instead of three, no, four tables", "order four tables instead of three"), ("send Priya the invoice, no, Theo", "send Theo the invoice"),
                              ("send Priya Nair the invoice from May, no, Theo", "send Theo the invoice from May")] {
            #expect(left(said) == [meant, ""], "\(said)")
        }
        // Whoever starts all over again has said everything that counts.
        #expect(left("make that four shelves instead of three, no wait, make it five") == ["make it five", "make that four shelves instead of three,"])
        // More than one word of a kind.
        #expect(left("book a table for two at eight, no, nine") == ["book a table for two at eight, no, nine", ""])
        #expect(left("show the photos from June, no, photos of the lake") == ["photos of the lake", "show the photos from June,"])
    }

    /// When only the words have changed that were written, nothing else has to be thought about again.
    @Test func onlyWhatWasWrittenIsDifferent() {
        func new(_ words: String, _ old: String, _ new: String) -> String? { Speech.rewritten(words, from: old, to: new) }
        #expect(new("swimming goggles", "add swimming goggles because I forget those", "add two pairs of swimming goggles because I forget those") == "two pairs of swimming goggles")
        #expect(new("dinner at seven", "Write dinner at seven.", "Write dinner at eight.") == "dinner at eight" && new("See you at seven.", "write See you at seven.", "write See you at eight.") == "See you at eight.")
        #expect(new("Hello, Theo", "write hello, Theo, please", "write Hello, Nora, please") == "Hello, Nora" && new("milk", "add milk please", "add oat milk please") == "oat milk")
        // What was added at the end can also be about the place.
        #expect(new("dinner at seven", "write dinner at seven", "write dinner at eight in the title") == nil && new("milk", "add milk", "add milk and eggs") == nil && new("milk", "add milk please", "add milk to the second list please") == nil)
        // Something else has changed as well, or it can't be told which one it was, or nothing is left of it.
        #expect(new("milk", "add milk after eggs", "add ham after bread") == nil && new("milk", "add milk", "delete ham") == nil && new("no", "write no and no", "write no and yes") == nil)
        #expect(new("milk", "add milk", "add milk") == nil && new("milk", "add milk please", "add please") == nil && new("butter", "add milk", "add ham") == nil && new("", "add milk", "add ham") == nil)
    }

    /// "Actually, make that Thursday" is the same as "no, Thursday".
    @Test func makeThatIsAChangeOfMindToo() {
        for (said, meant) in [("tell Theo that Wednesday works for me but keep it short, actually make that Thursday", "tell Theo that Thursday works for me but keep it short"),
                              ("set the timer to ten minutes, no wait, make it twelve, please", "set the timer to twelve minutes"), ("Go to the second page. Sorry, make that the third.", "Go to the third page"),
                              ("add three lemons and save it, oh actually make those four", "add four lemons and save it"), ("make the title red, no, make it blue", "make the title blue")] {
            #expect(left(said) == [meant, ""], "\(said)")
        }
        // It doesn't take an "actually".
        #expect(left("Tell Theo that Wednesday works. Make that Thursday.") == ["Tell Theo that Thursday works", ""] && left("add four lemons, make those five") == ["add five lemons", ""])
        #expect(left("turn the volume to forty, make it fifty")[0] == "turn the volume to forty, make it fifty" && left("ask who can make that Thursday")[0] == "ask who can make that Thursday")
        // Several of a kind, and things that aren't there yet.
        for rest in ["make it five", "make that bold", "make it a bit bigger", "make that two pairs", "make it quick and close this"] {
            let said = "order four shelves instead of three, no wait, " + rest
            #expect(left(said) == [said, ""] && !Speech.wish(in: said).isCertain, "\(rest)")
        }
        // After a request that was done already, only when it is certain.
        #expect(Speech.wish(in: "Actually make that Thursday.", after: "tell Theo that Wednesday works").map { [$0.words, "\($0.isCertain)", "\($0.corrects)"] } == ["tell Theo that Thursday works", "true", "true"])
        #expect(Speech.wish(in: "Sorry, make it bigger", after: "open the list") == nil && Speech.wish(in: "make it Thursday", after: "tell Theo that Wednesday works") == nil)
        #expect(Speech.wish(in: "open the letter. Make that Thursday", after: "tell Theo that Wednesday works") == nil)
    }

    /// How many of what they have just written: it is one sentence in the end, and all of it gets written again.
    @Test func makeThatTwoIsAboutWhatWasJustWritten() {
        func left(_ text: String, _ rest: String) -> String { Speech.wish(in: "Open the list and add \(text) because I always forget. Actually make that \(rest)", wrote: ["note", text]).words }
        for (text, rest, all) in [("swimming goggles", "two pairs.", "two pairs of swimming goggles"), ("swimming goggles", "two", "two swimming goggles"), ("a beach towel", "two", "two beach towels"), ("a beach towel", "three towels", "three beach towels"),
                                  ("a pair of socks", "four pairs please", "four pairs of socks"), ("sunscreen", "a bottle", "a bottle of sunscreen"), ("some berries", "two boxes", "two boxes of berries"), ("eggs", "a dozen", "a dozen eggs"),
                                  ("one box of tea", "3 boxes", "3 boxes of tea"), ("a brush", "two", "two brushes"), ("a berry", "two", "two berries"), ("a knife", "two", "two knives"), ("2 maps", "3", "3 maps")] {
            #expect(left(text, rest) == "Open the list and add \(all) because I always forget", "\(text), \(rest)")
        }
        // A question of looks, another thing, and something that isn't a thing. The model has to know what "that" is.
        for (text, rest) in [("sunscreen", "bold"), ("sunscreen", "two columns"), ("sunscreen", "a headline"), ("we need milk", "two bottles"), ("milk and eggs", "two boxes"), ("sunscreen", "two bottles and save it")] {
            #expect(left(text, rest) == "Open the list and add \(text) because I always forget. Actually make that \(rest)", "\(text), \(rest)")
        }
        // It stays that way once it has been written, and they may change their mind again.
        let said = "add swimming goggles. Actually make that two pairs."
        #expect(Speech.wish(in: said, wrote: ["swimming goggles", "two pairs of swimming goggles"]).words == "add two pairs of swimming goggles")
        #expect(Speech.wish(in: said + " No, make it three.", wrote: ["swimming goggles", "two pairs of swimming goggles"]).words == "add three pairs of swimming goggles")
        #expect(Speech.wish(in: "Oh, make that two pairs", after: "add swimming goggles", wrote: ["swimming goggles"])?.words == "add two pairs of swimming goggles")
    }

    /// When it is all said in one go, nothing has been written yet. Then it is about what is going to be.
    @Test func makeThatTwoIsAlsoAboutWhatIsNotWrittenYet() {
        func left(_ first: String, _ rest: String) -> String { Speech.wish(in: "\(first). Actually, make that \(rest).").words }
        for (first, rest, all) in [("Open the packing list and add swimming goggles because I always forget those", "two pairs", "Open the packing list and add two pairs of swimming goggles because I always forget those"),
                                   ("add sunscreen to the list", "a bottle", "add a bottle of sunscreen to the list"), ("write down a beach towel", "two", "write down two beach towels"),
                                   ("put eggs on the shopping list", "a dozen", "put a dozen eggs on the shopping list"), ("add a pair of socks and save it", "three pairs", "add three pairs of socks and save it"),
                                   ("add milk, and then add rice at the end", "two bags", "add milk, and then add two bags of rice at the end"), ("jot down batteries for the lamp", "two packs", "jot down two packs of batteries for the lamp")] {
            #expect(left(first, rest) == all, "\(first)")
        }
        // What is there already isn't what they want written, a name can't be there twice, and looks are something else.
        for (first, rest) in [("add the towels to the list", "two"), ("add Nora to the list", "two"), ("open the shelves", "two pairs"), ("add sunscreen to the list", "bold"), ("add a", "two pairs"), ("add", "two pairs"), ("find swimming goggles", "two pairs"), ("open the note called groceries", "two")] {
            #expect(left(first, rest) == "\(first). Actually, make that \(rest).", "\(first)")
        }
    }

    /// New words take the place of the only ones like them. How many there are of something only counts for what there can be two of. Everything else is for the model.
    @Test func makeThatEightIsNotAlwaysAboutHowMany() {
        func left(_ text: String, _ rest: String) -> String { Speech.wish(in: "write \(text) below that. Make that \(rest).", wrote: [text]).words }
        for (text, rest, all) in [("dinner at 7 PM", "8 PM", "dinner at 8 PM"), ("dinner at 7 PM", "7:30", "dinner at 7:30 PM"), ("dinner at 7pm", "8pm", "dinner at 8pm"), ("lunch at 11 AM", "1 PM", "lunch at 1 PM"), ("dentist at 10:30", "11:15", "dentist at 11:15"),
                                  ("table for 4 at 7 PM", "8 PM", "table for 4 at 8 PM"), ("dinner on Friday at 7", "Saturday at 8", "dinner on Saturday at 8"), ("due May 5", "June 6", "due June 6"), ("rent 1,200", "1,300", "rent 1,300"), ("see you at 1 PM", "2", "see you at 2 PM"),
                                  ("lunch 20 dollars", "25", "lunch 25 dollars"), ("lunch 20 dollars", "25 dollars", "lunch 25 dollars"), ("call me in ten minutes", "fifteen minutes", "call me in fifteen minutes"), ("a 5 minute timer", "10", "a 10 minute timer"),
                                  ("a bottle of wine", "two", "two bottles of wine"), ("a bottle of wine", "two cases", "two cases of wine"), ("one teaspoon of salt", "two teaspoons", "two teaspoons of salt"), ("one egg", "three", "three eggs"), ("some lemons", "three", "three lemons"),
                                  ("some lemons", "six lemons", "six lemons"), ("sixteen chairs", "twenty", "twenty chairs"), ("twenty five candles", "thirty", "thirty candles"), ("dinner at seven thirty", "eight", "dinner at eight"), ("two hundred and fifty dollars", "300 dollars", "300 dollars"),
                                  ("a hundred and ten dollars", "120", "120 dollars"), ("one and a half hours", "two hours", "two hours"), ("a dozen eggs", "two dozen", "two dozen eggs"), ("two apples and a melon", "two melons", "two apples and two melons"), ("a photo of the lake", "two photos", "two photos of the lake"),
                                  ("party on June 3rd", "the 4th", "party on June 4th"), ("15% off", "20%", "20% off"), ("see you at two tomorrow", "one", "see you at one tomorrow"), ("a 20 percent discount", "30", "a 30 percent discount"), ("Two tickets", "three", "Three tickets")] {
            #expect(left(text, rest) == "write \(all) below that", "\(text), \(rest)")
        }
        for (text, rest) in [("lunch at noon", "1"), ("table for 4 at 7", "5"), ("yoga from 6 to 7", "8"), ("call the bank", "9"), ("Shopping list", "14"), ("buy stamps", "ten"), ("bring snacks", "two bags"), ("two towels", "one"),
                             ("a 9 volt battery", "two"), ("nine volt batteries", "two"), ("60 watt bulbs", "four"), ("half a pound of ham", "one pound"), ("2 cups flour", "3 bags"), ("a couple of lemons", "three"),
                             ("10 pushups", "3 sets"), ("a glass vase", "two glasses"), ("an apple pie", "two apples"), ("Big plans", "bigger"), ("Meeting notes", "24"), ("a quarter past 7 PM", "8 PM"), ("7 up", "two"), ("dinner with Nora", "Helvetica"), ("half a dozen eggs", "a dozen"), ("a dozen eggs", "ten eggs"),
                             ("lunch on Friday, not Monday", "Saturday")] {
            #expect(left(text, rest) == "write \(text) below that. Make that \(rest).", "\(text), \(rest)")
        }
    }

    /// They say a part of a text again, and the rest of it stays.
    @Test func whatComesAfterTheCorrectedPartStays() {
        for (text, rest, all) in [("I will be 10 minutes late", "15 minutes", "I will be 15 minutes late"), ("the red door is broken", "the blue door", "the blue door is broken"), ("we have one dog", "two dogs", "we have two dogs"),
                                  ("dinner at 7 PM", "8 PM", "dinner at 8 PM"), ("dinner at 7 PM with Nora", "8 PM", "dinner at 8 PM with Nora"), ("turn left at the bridge", "right at the church", "turn right at the church"),
                                  ("two tickets for Saturday", "three for Sunday", "three tickets for Sunday"), ("the red door is broken", "the blue one", "the blue door is broken"), ("please bring the big tent", "the small one", "please bring the small tent"),
                                  ("Nora and Theo are coming to dinner", "Nora and Maya", "Nora and Maya are coming to dinner"), ("see you on Friday, Theo", "Saturday", "see you on Saturday, Theo"), ("Dear Nora, thank you for the book", "Maya", "Dear Maya, thank you for the book"), ("the red door is broken", "the window", "the window is broken"), ("open from 9 to 5", "to 6", "open from 9 to 6"), ("cake for Theo's birthday", "Maya", "cake for Maya's birthday"), ("cake for Theo's birthday", "Maya's", "cake for Maya's birthday"), ("the first one is mine", "the second", "the second one is mine")] {
            #expect(Speech.wish(in: "no, " + rest, after: "write " + text, wrote: [text])?.words == "write " + all, "\(text), \(rest)")
        }
        // Something would get lost, or be wrong, or it could be about either of them.
        for (text, rest) in [("two tickets for Saturday", "one"), ("two bottles of milk", "one"), ("we have one dog", "two"), ("one day we will go back", "two"), ("the one from Theo", "two"),
                             ("we may go to the lake", "June"), ("I can't make it on Monday", "I can"), ("Nora and Theo are coming to dinner", "Maya"), ("at first I liked it", "the second"), ("it is ten to seven", "eight")] {
            #expect(Speech.wish(in: "no, " + rest, after: "write " + text, wrote: [text]).map { $0.isCertain && $0.withdrawn.isEmpty } != true, "\(text), \(rest)")
        }
        // The same with what is to be done.
        for (said, all) in [("put the red one in the trash, no, the blue one", "put the blue one in the trash"), ("put a red one in the trash, no, a blue one", "put a blue one in the trash"), ("open the second page of the letter, no, the third page", "open the third page of the letter"), ("move the meeting on Monday to June, no, the meeting on Friday", "move the meeting on Friday to June"),
                            ("open the first one and archive it, no, the second one", "open the second one and archive it"), ("open the big folder, no, the small one", "open the small folder"), ("add two apples and three pears, no, four apples", "add four apples and three pears"),
                            ("book a table for two on Friday at seven, no, for three at eight", "book a table for three on Friday at eight")] {
            #expect(Speech.wish(in: said).words == all, "\(said)")
        }
    }

    /// Another hearing can write "7 30" as "7:30", and that is still the same time.
    @Test func aWordThatGoesOnIsAnotherOne() {
        for (said, old, goesOn) in [("write dinner at 7:30", "write dinner at 7", false), ("lunch is 12.50", "lunch is 12", false), ("write dinner at 7:30 and open the notes", "write dinner at 7 30", true), ("e-mail Theo", "e mail", true),
                                    ("see you on Friday night", "see you on Friday", true), ("see you on Saturday", "see you on Friday", false), ("write it", "write it", true), ("write", "write it", false)] {
            #expect(Speech.goesOn(said, from: old) == goesOn, "\(said), \(old)")
        }
    }

    /// Signs, titles, the "'s" of somebody, and whether something is or are: whoever corrects one word doesn't say those again.
    @Test func onlyThePartThatWasWrongChanges() {
        for (text, rest, all) in [("tickets are $20 each", "25", "tickets are $25 each"), ("tickets are $20 each", "$25", "tickets are $25 each"), ("tickets are $20 each", "twenty five", "tickets are $25 each"), ("give them a 15% tip", "20", "give them a 20% tip"),
                                  ("we are in room #12", "14", "we are in room #14"), ("see you on Friday", "tomorrow", "see you tomorrow"), ("see you next Friday at noon", "this Friday", "see you this Friday at noon"), ("see you on Friday morning", "Saturday", "see you on Saturday morning"),
                                  ("call Dr. Patel tomorrow", "Dr. Lee", "call Dr. Lee tomorrow"), ("call Dr. Patel tomorrow", "Lee", "call Dr. Lee tomorrow"), ("send Mrs. Delgado the photos", "Miss Delgado", "send Miss Delgado the photos"),
                                  ("it is Theo's birthday today", "Maya's", "it is Maya's birthday today"), ("Sarah Miller starts on Monday", "Sarah Walker", "Sarah Walker starts on Monday"), ("Aunt Nora is visiting", "Aunt Priya", "Aunt Priya is visiting"),
                                  ("meet me at Oakwood Primary", "Oakfield", "meet me at Oakfield Primary"), ("there is a problem with the printer", "two problems", "there are two problems with the printer"), ("one of the shelves is broken", "two of them", "two of them are broken"),
                                  ("my dog is sick", "my dogs", "my dogs are sick"), ("two adults and one child", "two children", "two adults and two children"), ("two coffees and a tea please", "two teas", "two coffees and two teas please"),
                                  ("the keys to the van are on the table", "the keys to the office", "the keys to the office are on the table"), ("call me when you get home", "when you get there", "call me when you get there"), ("Nora can't make it", "Nora and Theo", "Nora and Theo can't make it"), ("one of us will come", "two", "two of us will come"), ("Call Theo at noon", "Nora", "Call Nora at noon"), ("Meet Theo at noon", "Sarah Miller", "Meet Sarah Miller at noon"),
                                  ("the meeting is at 10 am with 3 friends", "at 11", "the meeting is at 11 am with 3 friends"), ("bring the white shirt again", "the striped one", "bring the striped shirt again")] {
            let wish = Speech.wish(in: "no, " + rest, after: "write " + text, wrote: [text])
            #expect(wish?.words == "write " + all && wish?.isCertain == true, "\(text), \(rest): \(wish?.words ?? "")")
        }
        #expect(Speech.wish(in: "add one beach towel. Make that three.", wrote: ["one beach towel"]).words == "add three beach towels")
        #expect(Speech.wish(in: "add one loaf of bread. Make that two.", wrote: ["one loaf of bread"]).words == "add two loaves of bread")
    }

    /// Whenever it can be read in two ways, or something would be left over, nothing is written before the model has looked at it.
    @Test func whatCanBeReadInTwoWaysIsForTheModel() {
        for (text, rest) in [("we need 2 or 3 chairs", "4"), ("the code is 4 5 2 1", "3"), ("see you at seven thirty", "forty five"), ("my knee hurts", "my ankle"), ("two apples and three pears", "four"), ("notes on the interview", "the other font"),
                             ("party on the 3rd of June", "July 4th"), ("I can't make it", "I can"), ("see you soon", "see you tomorrow"), ("call me when you get home", "text me"), ("sorry I missed your call", "message"), ("turn left and then right", "left again"),
                             ("Nora and Theo are coming", "Maya"), ("Monday is a holiday, see you Tuesday", "Wednesday"), ("Easter lunch with my parents", "Theo"), ("see you every Friday", "tomorrow"), ("2 percent milk", "the red one"), ("my sister called", "my brother"), ("Invite Theo for Monday", "Nora"),
                             ("see you at noon", "don't send it yet")] {
            let wish = Speech.wish(in: "no, " + rest, after: "write " + text, wrote: [text])
            #expect(wish.map { !$0.isCertain && $0.withdrawn.isEmpty && $0.words.hasPrefix("write " + text) } == true, "\(text), \(rest): \(wish.map { "\($0)" } ?? "")")
        }
        // A new request is one of its own, also when it says all of it once more, and what they don't want written is gone.
        for (rest, words) in [("open the calculator", "open the calculator"), ("write see you at one", "write see you at one"), ("type noon", "type noon"), ("don't write that", ""), ("delete that", ""), ("undo that", "")] {
            let wish = Speech.wish(in: "no, " + rest, after: "write see you at noon", wrote: ["see you at noon"])
            #expect(wish?.words == words && wish?.withdrawn == "write see you at noon" && wish?.isCertain == true, "\(rest)")
        }
    }

    /// People also write to each other like that. Only when something is to be done, "how about" means something else instead.
    @Test func whatTheyDictateCanSoundLikeAChangeOfMind() {
        for said in ["write sorry about Friday, how about Saturday", "write I'd rather go on Friday, how about you", "tell Nora the red one is sold out, how about the blue one", "write bring 2 blankets, no, really, bring them"] {
            #expect(Speech.wish(in: said) == .init(words: said), "\(said)")
        }
        #expect(Speech.wish(in: "open the first one, how about the second one").words == "open the second one")
        #expect(Speech.wish(in: "how about Saturday", after: "write sorry about Friday", wrote: ["sorry about Friday"]).map { $0.words == "write sorry about Saturday" || !$0.isCertain } != false)
    }

    /// What was done already is only put back when it is certain that they want something else.
    @Test func itKnowsWhenSomebodyWantsSomethingElse() {
        for (rest, isCertain) in [("no, open drafts", true), ("no, can you please open drafts", true), ("no, I said drafts", false), ("no, keep it light", true), ("no, say maybe", true), ("no wait", true), ("never mind", true),
                                  ("no, that's fine", false), ("no, I'm on the phone", false), ("no, what's that", false), ("stop", false), ("hold on a second", false)] {
            #expect(Speech.wish(in: "archive this, " + rest).isCertain == isCertain, "\(rest)")
            #expect((Speech.wish(in: rest, after: "archive this")?.isCertain ?? false) == isCertain, "\(rest)")
        }
    }

    /// "Go back" after a no is about the step that was just done. It isn't a second step back.
    @Test func whoeverTakesItBackSaysSoTwice() {
        for rest in ["no, go back", "no go back", "no, undo that", "no wait, undo", "no, take it back", "never mind, go back", "oh no, put them back"] {
            #expect(Speech.wish(in: rest, after: "archive this").map { $0.words.isEmpty && $0.isCertain && $0.since == 0 } == true, "\(rest)")
            #expect(left("archive this, \(rest)")[0] == "", "\(rest)")
        }
        for rest in ["no, go back to Trip", "no, go back up", "no, undo the last two", "no, take it back to the start"] { #expect(Speech.wish(in: rest, after: "archive this")?.words.isEmpty == false, "\(rest)") }
    }

    /// People stop after "and", too. What follows it can also just be the rest of the request.
    @Test func aSentenceCanBreakOffAfterAnAnd() {
        for no in ["no wait", "um no wait", "never mind", "uh actually no", "um scratch that"] {
            #expect(left("play the next song and \(no)") == ["", "play the next song and"], "\(no)")
            #expect(left("play the next song and \(no) open the calendar") == ["open the calendar", "play the next song and"], "\(no)")
        }
        for (said, meant) in [("open the first one and no the second one", "open the second one"), ("go to drafts and no open the calendar", "open the calendar"), ("go to drafts but no open the calendar", "open the calendar"),
                              ("go to drafts and uh sorry open the calendar", "open the calendar"), ("go to drafts and then never mind", "")] { #expect(Speech.wish(in: said).words == meant, "\(said)") }
        for said in ["play it and stop", "play the film and no sound", "add the cheese and no onions", "close the letter and don't save it", "open the letter and actually print it", "write yes and no", "play the video and then wait",
                     "open the menu and cancel that meeting", "search for salt and never mind", "turn on the lamp and stop the music"] { #expect(left(said) == [said, ""], "\(said)") }
    }

    @Test func knowsWhenSomebodyCounts() {
        func place(_ said: String) -> [String] { Speech.ranks(in: said).map { "\($0.index) \($0.words) \($0.thing)" } }
        for (said, found) in [("open the third one", "2 third one"), ("Open the second.", "1 second one"), ("click third one", "2 third one"), ("the first email please", "0 first email"), ("put the fourth in the trash", "3 fourth one"),
                              ("make the first one bigger", "0 first one"), ("open the last one", "-1 last one"), ("that last one's just selling something", "-1 last one"), ("open the bottom one", "-1 bottom one"),
                              ("open the top story", "0 top story"), ("go to the 3rd tab", "2 3rd tab"), ("play number three", "2 number 3 one"), ("open number 2 in the list", "1 number 2 one"), ("open the second to last one", "-2 second to last one"),
                              ("the third from the bottom", "-3 third from the bottom one"), ("open the first file, then close it", "0 first file"), ("the second one from the top", "1 second one"), ("remove the third one from the list", "2 third one"),
                              ("click on the third", "2 third one"), ("then tap on the second", "1 second one"), ("put it on the third one", "2 third one"), ("move it to the 2nd tab", "1 2nd tab"),
                              ("the very first email", "0 first email"), ("play the last song", "-1 last song"), ("search for shoes and open the second one", "1 second one"), ("reply to the second one", "1 second one"),
                              ("the one at the very bottom, open it", "-1 bottom one"), ("play the song right at the top", "0 top song"), ("open the one at the end of the list", "-1 last one"), ("click the link at the bottom", "-1 bottom link")] {
            #expect(place(said) == [found], "\(said)")
        }
        #expect(place("move the first one below the third one") == ["0 first one", "2 third one"])
        // Here it means something else, or the thing isn't over yet, or it is one of only some of them.
        for said in ["first open drafts", "wait a second", "take me to the third of March", "the first swim club invoice was wrong", "the first five seconds are boring", "open the last folder I was in", "the first one from Dale",
                     "find the first place where it says museum", "go to the top", "open the top menu", "scroll to the bottom", "turn to the second page", "last week's notes", "what was the last thing she said", "the first one that isn't an ad",
                     "change my last name", "open the first unread email", "read the second paragraph", "show me the last email", "the second to last photo", "write the second one is better", "tell her I like the first one",
                     "tell her the first one and the second one are ready", "open the first three", "move the dentist to the 3rd", "show me the 3rd", "remind me on the 2nd", "put it on the third", "cancel everything from the second",
                     "free me up until the fifth", "put the photo at the top", "the link at the bottom of the page", "open the menu at the top", "I want the photo at the bottom", "look at the bottom", "show one at the top", "press number 0", "press number zero", "open the 0th one"] { #expect(place(said) == [], "\(said)") }
    }

    @Test func knowsWhenThereIsMoreToLookUp() {
        for (said, isMore) in [("search for shoes and then search for hats", true), ("search for shoes, then go back and look up hats", true), ("search for shoes and open the first one", false),
                               ("search for shoes", false), ("find the email about the shoes and then look for shoes", false)] { #expect(Speech.looksUpMore(said, after: "shoes") == isMore, "\(said)") }
        #expect(!Speech.looksUpMore("search for shoes", after: "") && !Speech.looksUpMore("search for shoes", after: "hats"))
    }

    @Test func onePartOfASentenceTakesThePlaceOfAnother() {
        for (said, meant) in [("open the second, no, the third one", "open the third one"), ("turn it up no down", "turn it down"), ("set the volume to eighty no forty", "set the volume to forty"),
                              ("check off the stamps, no, the books, and close the list", "check off the books, and close the list"), ("open the letter from Marta, no, from Dale", "open the letter from Dale"),
                              ("move Priya, sorry, Theo", "move Theo"), ("open Slack no Discord", "open Discord"), ("open Slack, sorry Discord", "open Discord"), ("make the title red, uh, no, blue", "make the title blue"), ("open the first, no, the second, no wait, the third one", "open the third one"),
                              ("copy the list and print it, no, print the letter", "copy the list and print the letter"),
                              ("open the letter and close the list, no, the note", "open the letter and close the note")] {
            #expect(left(said) == [meant, ""], "\(said)")
        }
        #expect(left("copy the list and print the letter from Dale, no, print the note") == ["copy the list and print the note", ""])
        // Here something would be lost, or nobody can tell what it replaces. Then the model has to see all of it.
        for said in ["play Tin Roof, no, the live one", "move the note about the trip, no, the other one", "drag the red one over the blue one, no, the green one",
                     "open the note about the trip, no, the trip"] { #expect(left(said) == [said, ""], "\(said)") }
        // After "forget it" there is nothing left to be a part of, unless they start again at the same word.
        #expect(left("play Tin Roof, forget it, the live one") == ["the live one", "play Tin Roof,"])
    }

    @Test func whatOnlySoundsLikeAChangeOfMindIsLeftAlone() {
        for said in ["type no wait for me", "tell her no, I can't", "write that I can't come, sorry", "Play Never Mind by Nirvana", "play the song sorry", "search for hold on", "cancel that meeting", "forget this network",
                     "don't open it", "no, drafts", "no wait, open drafts", "the answer is no", "open the one called wait", "stop the timer", "turn off do not disturb", "is it on or off", "make it stop",
                     "there is no sound", "I actually want the second one", "start the timer and stop it", "leave it", "find out what sorry means", "drop that file here", "find the trip, not the hike",
                     "turn it off, please don't turn it on again", "close this, don't save it", "close this, I'm sorry", "play the one from Queen, that's right, the live one", "make it quiet, no rush", "open the second one, not that one",
                     "play never mind", "play the song never mind", "if it asks again, click on no", "if it asks again, tell it no", "open the calendar, cancel that meeting", "turn it down, no need to shout", "turn it down, maybe not all the way"] {
            #expect(left(said) == [said, ""], "\(said)")
        }
        // What was to be written is over with its sentence.
        #expect(left("Type I'm late. No wait, open drafts.") == ["open drafts.", "Type I'm late."])
    }

    // MARK: Hearing

    @Test func soundsThatAreTheSame() {
        for (a, b) in [("weak", "week"), ("mail", "male"), ("write", "right"), ("site", "sight"), ("plane", "plain"), ("sale", "sail"), ("peace", "piece"), ("meet", "meat"), ("Nora", "Norah"), ("Maya", "Maia")] {
            #expect(Spelling.sound(of: a) == Spelling.sound(of: b), "\(a) \(Spelling.sound(of: a)), \(b) \(Spelling.sound(of: b))")
        }
        for (a, b) in [("done", "down"), ("week", "wake"), ("sent", "send"), ("month", "mouth"), ("photos", "photo"), ("same", "some"), ("mode", "mood")] {
            #expect(Spelling.sound(of: a) != Spelling.sound(of: b), "\(a), \(b): \(Spelling.sound(of: a))")
        }
        let spelling = Spelling(["Week", "Done", "Mail", "Open Mail Settings", "Site", "Cite"])
        #expect(spelling.fix("Switch to the weak view.") == "Switch to the Week view.")
        #expect(spelling.fix("scroll down") == "scroll down")
        #expect(spelling.fix("open male, please") == "open Mail, please")
        #expect(spelling.fix("the sight") == "the sight")
        #expect(spelling.fix("write I feel weak") == "write I feel weak")
    }

    @Test(arguments: [("skip two songs", true), ("press down 3 times", true), ("a couple more", true), ("I need that lots of times", true), ("keep scrolling until you find it", true), ("a bit more", false), ("make all of it bigger", false), ("the next one", false)])
    func whoWantsItMoreThanOnce(_ text: String, _ isSo: Bool) { #expect(Speech.asksForSeveral(text) == isSo) }

    @Test func aNumberInWhatWasDoneSaysNothingAboutHowOften() {
        #expect(Speech.asksForSeveral("open studio three") && !Speech.asksForSeveral("open studio three", besides: ["Studio 3"]))
        // These say when, which one or how far.
        for said in ["tell Theo that Wednesday at three works", "go to page two", "jump to line seven", "make it end at half past twelve", "turn it up to 40"] { #expect(!Speech.asksForSeveral(said), "\(said)") }
        #expect(!Speech.asksForSeveral("volume to 40", besides: ["Volume", "40"]) && Speech.asksForSeveral("skip two songs", besides: ["Next"]))
        #expect(Speech.asksForSeveral("chapter 3 twice", besides: ["Chapter 3"]) && Speech.asksForSeveral("zoom in two more") && Speech.asksForSeveral("go back three pages"))
        #expect(!Speech.asksForSeveral("go back again") && Speech.asksForSeveral("again and again"))
    }

    @Test func theSameNameInTwoPlaces() {
        #expect(Page.areTwins("Zoom In", "View > Zoom In") && Page.areTwins("Sidebar [switch]", "View > Sidebar"))
        #expect(!Page.areTwins("Eject (Backup)", "Eject (Photos)") && !Page.areTwins("View > Zoom In", "Window > Zoom") && !Page.areTwins("→", "←"))
    }

    @Test func whichWordsWereDealtWith() {
        func words(_ text: String, _ times: [Double]) -> [Word] { zip(text.split(separator: " "), times).map { Word(String($0), $1, $1 + 0.25) } }
        let taken = words("go to drafts", [0, 0.3, 0.6])
        #expect(Hearing.count(of: taken, in: words("go to drafts", [0.05, 0.4, 0.9])) == 3)
        #expect(Hearing.count(of: taken, in: words("Go to Drafts. Open it", [0, 0.3, 0.6, 0.9, 1.2])) == 3)
        #expect(Hearing.count(of: taken, in: words("open it", [2, 2.3])) == 0)
        #expect(Hearing.count(of: taken, in: words("to drafts and", [0.3, 0.6, 0.88])) == 2)
        #expect(Hearing.count(of: words("next", [0]), in: words("next next", [0, 0.35])) == 1)
        #expect(Hearing.count(of: [], in: taken) == 0 && Hearing.count(of: taken, in: []) == 0)
    }
}

@Test func slidersSpeakInPercentWhenTheyCountToOne() {
    let volume = Scale(low: 0, high: 1), size = Scale(low: 8, high: 72)
    #expect(volume.shown(0.3) == "30" && volume.value("45") == 0.45 && volume.value("300") == 1)
    #expect(size.shown(12) == "12" && size.value("40") == 40 && size.value("forty") == nil)
    // An app can say anything about where a slider is.
    for odd in [Double.infinity, -Double.infinity, Double.nan, 1e30] { #expect(size.shown(odd).isEmpty && volume.shown(odd).isEmpty) }
}

@Test(arguments: [("hunter2", "type Hunter 2 in the password field", "type \u{2022}\u{2022}\u{2022}\u{2022}\u{2022}\u{2022} in the password field"), ("hunter2", "type hunter two", "\u{2022}\u{2022}\u{2022}\u{2022}\u{2022}\u{2022}"),
                  ("a a a", "a a a a", "\u{2022}\u{2022}\u{2022}\u{2022}\u{2022}\u{2022} a"), ("password", "in the password field type password", "in the \u{2022}\u{2022}\u{2022}\u{2022}\u{2022}\u{2022} field type \u{2022}\u{2022}\u{2022}\u{2022}\u{2022}\u{2022}")])
func passwordsShowAsDots(text: String, said: String, shown: String) { #expect(Speech.hide(text, in: said) == shown) }

/// An app may say something else the second time, so it is only asked once.
@Test func everyoneIsAskedOnce() {
    var asked: [Int] = []
    let answer = [1, 2, 3, 4].firstAnswer { number -> String? in
        asked.append(number)
        return number > 1 ? "\(number)" : nil
    }
    #expect(answer == "2" && asked == [1, 2])
    #expect([1, 2].firstAnswer { _ in nil as Int? } == nil)
}

@Test(arguments: [("Sign in - Norwind", true), ("Norwind Login", true), ("Log in to Norwind / Norwind", true), ("Harbor – log in or sign up", true), ("LOGIN • Harbor", true), ("Harbor Sign-In", true),
                  ("Sign in to your account", true), ("How to log in to your account - Harbor Help", false), ("Can't log in? | Harbor", false), ("Login problems", true), ("Your sign in history", false),
                  ("My account - Quillmark Library", false), ("Design inspiration", false), ("", false)])
func pagesForSigningIn(title: String, isOne: Bool) { #expect(Safety.isForSigningIn(title) == isOne) }

@Test(arguments: [("Enter the 6-digit code", true), ("Verification code", true), ("Code", true), ("One-time password", true), ("Please enter verification code. Digit 1", true), ("Enter the code we sent to your phone", true),
                  ("Authenticator app code", true), ("Promo code", false), ("Zip code", false), ("Country code", false), ("Message", false), ("Phone number", false), ("", false)])
func fieldsForACode(name: String, isOne: Bool) { #expect(Safety.asksForCode(name) == isOne) }

@Test func onlyTheyCanSignIn() {
    func page(_ title: String, _ fields: [Control]) -> Screen { Screen(version: 1, window: title, controls: fields.map { $0.with { $0.isWeb = true } }) }
    let search = Control(id: 1, kind: .field, name: "Search"), name = Control(id: 2, kind: .field, name: "Email or phone"), secret = Control(id: 3, kind: .field, name: "Password", isSecret: true)
    #expect(Safety.signIn(on: page("Harbor", [search, name, secret]))?.id == 3)
    #expect(Safety.signIn(on: page("Log in | Harbor", [search, name]))?.id == 2 && Safety.signIn(on: page("Harbor", [search, name])) == nil && Safety.signIn(on: page("Log in | Harbor", [search])) == nil)
    // Far down there is often a field for a newsletter.
    #expect(Safety.signIn(on: page("Log in | Harbor", [name.with { $0.isSeen = false }])) == nil)
}

/// Only the end of a name says whose page it is. A copy can write whatever it wants in front of that, and behind it.
@Test(arguments: [("https://www.larkmail.com/", "larkmail.com"), ("https://login.larkmail.com/in?next=https://other.com", "larkmail.com"), ("https://larkmail.com.sign-in.xyz/larkmail.com", "sign-in.xyz"), ("https://larkmail.com@other.org:8443#larkmail.com", "other.org"),
                  ("https://shop.larkmail.co.uk", "larkmail.co.uk"), ("https://larkmail.de", "larkmail.de"), ("HTTPS://LarkMail.com", "larkmail.com"), ("http://192.168.1.20/login", "192.168.1.20"), ("https://larkmail.com\\@other.org", "larkmail.com"),
                  ("http://localhost:8123/login", nil), ("file:///Users/sam/login.html", nil), ("about:blank", nil), ("larkmail.com", nil), ("https://", nil), ("", nil)])
func whosePageItIs(address: String, site: String?) { #expect(Safety.site(of: address) == site) }

/// An ad lies over the page. What only takes it away may be pressed without a word, and what agrees to something, leads somewhere or gives something up may not.
@Test(arguments: ["Close", "Close ad", "close this dialog", "\u{D7}", "Dismiss", "No thanks", "Not now", "Maybe later", "Skip ad", "Close message", "Close subscription banner", "close-button", "Popup close",
                  "Continue to site", "No thanks, I'll pay full price", "Close (Esc)", "Close form", "Close teaser"])
func whatOnlyTakesSomethingAway(name: String) { #expect(Safety.uncovers(name)) }

@Test(arguments: ["Accept all", "OK", "Got it", "Continue", "Subscribe now", "Shop Now", "Sign up", "Close account", "Close all tabs", "Hide my posts", "Skip to checkout", "Skip to content", "Manage options", "Next",
                  "Continue to checkout", "Continue without saving", "No", "Cancel", "Cancel order", "Reject all", "Decline", "+", "",
                  // The site for posting, in a bar for sharing. An answer to a recruiter. And the way out of a plan, past an offer to stay.
                  "X", "Not interested", "No thanks, cancel my plan", "No thanks, continue to cancel"])
func whatDoesMoreThanThat(name: String) { #expect(!Safety.uncovers(name)) }

/// "Reject all" says no to cookies. In a text it throws out what others have suggested, and "Decline" can hang up on somebody.
@Test func noIsOnlySaidToCookies() {
    let cookies = ["We value your privacy", "We and our 214 partners store cookies on your device."], edits = ["3 suggested edits"], call = ["Nora is calling"]
    for name in ["Reject all", "Decline", "Only necessary cookies", "Continue without accepting"] { #expect(Safety.turnsDown(name, in: cookies) && !Safety.turnsDown(name, in: edits) && !Safety.turnsDown(name, in: call), "\(name)") }
    for name in ["Accept all", "Manage options", "OK", "Save"] { #expect(!Safety.turnsDown(name, in: cookies), "\(name)") }
}

/// What the buttons of the usual notices are called. None of them agrees to anything, and none of these others is taken for one.
@Test(arguments: [("Use necessary cookies only", true), ("Only allow essential cookies", true), ("Disagree and close", true), ("Reject All Cookies", true), ("Decline optional cookies", true), ("Reject non-essential cookies", true),
                  ("Do not consent", true), ("I do not accept", true), ("Strictly necessary only", true), ("Deny", true),
                  ("Reject and subscribe", false), ("Reject all & pay", false), ("Decline offer", false), ("Decline to sign", false), ("Accept only essential cookies", false), ("Allow selection", false), ("Only this event", false)])
func whatSaysNoToCookies(name: String, isOne: Bool) { #expect(Safety.turnsDown(name, in: ["This website uses cookies"]) == isOne) }

/// A word that is also in such notices doesn't make a notice. "Decline" would tell whoever has invited them that they aren't coming.
@Test func anInvitationIsNoNotice() {
    for texts in [["Budget tracking", "Friday, 10:00", "Nora invited you"], ["Cookies at Nora's"], ["Consent form"], ["Tracking number 4471 2231"]] { #expect(!Safety.turnsDown("Decline", in: texts), "\(texts)") }
    #expect(Safety.turnsDown("Deny", in: ["This site uses third-party website tracking technologies to provide its services."]))
}

/// The app closes at most two things for a link, and the second one can be the question whether they really want to lose the first.
@Test func whatWouldBeLostIsAskedOfThem() {
    for text in ["Close this? Your changes will be lost.", "Are you sure you want to leave?", "You have unsaved work.", "Discard your draft?"] { #expect(Safety.asksBack(["Hold on", text]), "\(text)") }
    for text in ["We use cookies.", "10% off your first order", "Lose the winter blues with our tea"] { #expect(!Safety.asksBack([text]), "\(text)") }
    // Here the cross says yes for them.
    #expect(Safety.agreesByClosing(["By closing this banner", "you agree to our use of cookies."]) && !Safety.agreesByClosing(["We use cookies.", "Closing time: 6 pm"]))
}

/// "The sport page" is the one called Sport. What they say about a page or a link isn't its name.
@Test func aKindIsNoName() {
    func page(_ name: String, _ kind: Control.Kind) -> Screen { Screen(version: 1, controls: [Control(id: 1, kind: kind, name: name)]) }
    for (said, name) in [("open the sport page", "Sport"), ("go to the next page", "Next"), ("click the archive button", "Archive"), ("the archive button", "Archive")] {
        #expect(Names.instant(said, on: page(name, .button)) == .press(1), "\(said)")
    }
    for (said, name) in [("delete the page", "Delete"), ("remove the link", "Remove"), ("open the link", "Open"), ("open link", "Open"), ("copy the link", "Copy"), ("archive the page", "Archive"), ("show the section", "Show")] {
        #expect(Names.instant(said, on: page(name, .button)) == nil, "\(said)")
    }
    #expect(Names.instant("open a new tab", on: page("New", .tab)) == .key("new tab"))
}
