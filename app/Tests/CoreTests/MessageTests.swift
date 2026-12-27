@testable import Core
import Testing

@Suite struct MessageTests {
    @Test(arguments: ["tell June I'm late", "let them know we're here", "ask her if she can come", "write Theo that it works", "text June that I'm outside", "could you remind him to lock up",
                      "open the chat and ask him when he lands", "find out from June whether the code changed", "reply that Friday is fine", "um, just thank her for me"])
    func whatSomebodyShouldBeToldIsAMessage(_ said: String) { #expect(Message.isMeant(in: said)) }

    /// These are written down as they are.
    @Test(arguments: ["write I'll tell him tomorrow", "type please ask at the desk", "say thanks for the ride", "make the text bigger", "open the first message", "tell me when the ferry leaves",
                      "search for lentil soup", "put milk on the list", "the train is late", "ask"])
    func whatTheyDictateIsNone(_ said: String) { #expect(!Message.isMeant(in: said)) }

    @Test func twoPeopleGetTwoMessages() {
        #expect(Message.isSeveral(in: "tell June yes and ask Theo about Friday") && Message.isSeveral(in: "I want to tell June yes and to ask Theo about Friday"))
        // These are for June, all of it.
        for said in ["tell June to let me know when she lands", "tell June to check if the door is locked", "ask June to tell her mom"] { #expect(!Message.isSeveral(in: said), "\(said)") }
        #expect(!Message.isSeveral(in: "open Fernwork and tell Theo that Wednesday works, then send it"))
    }

    @Test(arguments: [("Can you bring the salad?", "ask June if she can bring the salad"), ("What time does your flight land?", "ask him what time his flight lands"),
                      ("You left your umbrella here", "tell Dale he left his umbrella here"), ("Wednesday at 3 works for me", "tell Theo that Wednesday at three works for me"),
                      ("How did your exam go?", "ask her how her exam went"), ("I'll tell him tomorrow", "say to June that I'll tell him tomorrow")])
    func itMayTurnTheSentenceAround(_ message: String, _ said: String) { #expect(Message.isTheirs(message, said: said)) }

    @Test(arguments: [("I can bring 4 chairs", "tell her I can bring 14 chairs"), ("See you on Friday", "tell her I can't come"), ("I can't come, my dentist called", "tell her I can't come"),
                      ("tell June I'm late", "tell June I'm late"), ("Please tell June that I'm late", "please tell June that I'm late"), ("", "tell June I'm late")])
    func butItSaysNothingNew(_ message: String, _ said: String) { #expect(!Message.isTheirs(message, said: said)) }

    /// One little word more or less, and it says the opposite.
    @Test(arguments: [("I can come", "tell her I can't come"), ("I can't come", "tell her I can come"), ("I will be there", "tell June I won't be there"), ("I won't be there", "tell June I'll be there"),
                      ("Bring the salad", "tell June not to bring the salad"), ("Can you bring the salad?", "tell June she doesn't have to bring the salad"), ("I love the plan", "tell him I don't love the plan"),
                      ("No", "tell June yes"), ("Yes", "tell June no"), ("Thanks", "tell June I'm late"), ("We have milk", "tell June we have no milk"), ("Start with me", "tell June to start without me"),
                      // One "not" is there, but not all of them.
                      ("Friday is fine", "tell June Friday is fine but not before ten"), ("I'm not coming because I feel well", "tell June I'm not coming because I don't feel well"),
                      ("I can come but I can't send the cake", "tell June I can come and I can send the cake"), ("Send the photos", "tell June not to send the photos")] as [(String, String)])
    func itNeverSaysTheOpposite(_ message: String, _ said: String) { #expect(!Message.isTheirs(message, said: said)) }

    /// What they only say to the Mac needn't be in there, and "don't forget" is what somebody is reminded of.
    @Test(arguments: [("The boxes are here", "say in the chat that the boxes are here, but don't send it yet"), ("The train is at six", "tell them the train is at five, no, six"), ("I can't come", "tell her I can't come"),
                      ("Don't forget to bring the key", "remind June to bring the key"), ("Don't forget the key", "tell June not to forget the key"), ("Why didn't you call?", "ask Theo why he didn't call"), ("Aren't you coming?", "ask June if she isn't coming"), ("No", "tell June no"),
                      ("I won't make it to dinner, start without me", "tell June I'm not going to make it to dinner and that she should start without me"), ("We have no milk", "tell June we have no milk"), ("No, I can't come", "tell June no, I can't come"),
                      ("Don't send the photos yet", "tell June not to send the photos yet"), ("The key is under the mat", "I can't call, so tell June the key is under the mat, and don't close the chat")])
    func aNotIsWhereTheyHaveOne(_ message: String, _ said: String) { #expect(Message.isTheirs(message, said: said)) }

    /// What they dictate is taken as they said it, up to where the message ends.
    @Test(arguments: [("See you Wednesday", "write see you Wednesday to Theo", true), ("Come whenever you like, the door is open", "Say come whenever you like, the door is open.", true),
                      ("See you on Wednesday", "write see you Wednesday to Theo", false), ("Come when you like", "say come whenever you like", false)])
    func whatTheyDictateStaysAsItIs(_ message: String, _ said: String, isRight: Bool) { #expect(Message.isTheirs(message, said: said) == isRight) }

    /// "Tell Mr. Whitfield his application is here": his name goes into the first field of the mail, and the rest further down.
    @Test func aMessageGoesWhereMessagesGo() {
        func field(_ id: Int, _ name: String, _ value: String = "", isText: Bool = false) -> Control { Control(id: id, kind: .field, name: name, value: value).with { $0.isText = isText } }
        let to = field(1, "To:"), subject = field(2, "Subject:"), body = field(3, "Message Body", isText: true), search = field(4, "Search messages"), note = field(5, "Note", isText: true)
        let mail = Screen(version: 1, controls: [to, subject, body, search]), chat = Screen(version: 1, controls: [field(6, "Aa"), search]), notes = Screen(version: 1, controls: [note])
        let told = "tell him his application is here", dictated = "write see you on Friday"
        #expect([to, subject, search].allSatisfy { !Message.goes(into: $0, on: mail, told) } && Message.goes(into: body, on: mail, told))
        // Whatever a chat calls its only field, that is where it goes.
        #expect(Message.goes(into: field(6, "Aa"), on: chat, told) && Message.goes(into: note, on: notes, told))
        #expect(!Message.goes(into: field(6, "Type something"), on: mail, told))
        // "Set the place to Harbor Hall and tell June that it moved": in a form, the first field is for something else.
        let form = Screen(version: 1, controls: [field(8, "Place"), field(9, "Guests"), search])
        #expect(!Message.goes(into: field(8, "Place"), on: form, "set the place to Harbor Hall and tell June that it moved"))
        // A line for a note has a place of its own, and so have more words for a message that has been begun.
        #expect(Message.goes(into: body, on: mail, dictated) && !Message.goes(into: note, on: notes, dictated) && !Message.goes(into: field(7, "Message", "Hi Lena,"), on: chat, dictated))
    }

    @Test func whatIsThereIsNotWrittenAgain() {
        #expect(Message.rest(of: "I'm late and I'm bringing cake", after: ["I'm late"]) == "and I'm bringing cake")
        #expect(Message.rest(of: "I'm late and I'm bringing cake and a knife", after: ["I'm late", "and I'm bringing cake"]) == "and a knife")
        #expect(Message.rest(of: "I'm sorry", after: ["I'm late"]) == "I'm sorry" && Message.rest(of: "I'm sorry", after: []) == "I'm sorry")
    }

    /// None of the examples would be thrown away by its own rules.
    @Test func theExamplesKeepToTheRules() {
        for part in Message.lesson.split(separator: Lesson.asks).dropFirst() {
            let halves = part.split(separator: Lesson.answers), said = String(halves[0].dropFirst("They say: \"".count).dropLast()), message = String(halves[1].split(separator: Lesson.ends)[0])
            #expect(!Message.isMeant(in: said) || Message.isTheirs(message, said: said), "\(said) -> \(message)")
        }
    }
}
