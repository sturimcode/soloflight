import Foundation
@testable import Fetch
@testable import Supply
import Testing

struct NewestTests {
    /// What comes of it when the website answers like that, and how often it was asked.
    private func ask(_ reply: Server.Reply) async -> (answer: String, count: Int) {
        let server = Server.start { _, _ in reply }
        return (await Newest.ask(URL(string: "https://\(server)/version.json")!, settings: Server.settings).text, Server.seen(server).count)
    }
    private func page(_ text: String) -> Server.Reply { Server.Reply(body: Data(text.utf8)) }

    @Test func itFindsTheNumber() async {
        #expect(await ask(page("{ \"version\": \"1.1\" }")) == ("1.1", 1))
        #expect(await ask(page("{\"version\":\"1.10.2\",\"notes\":[1,2]}")) == ("1.10.2", 1))
    }

    @Test func anythingElseIsNoAnswer() async {
        for text in ["", "1.1", "{}", "{\"version\": 1.1}", "{\"version\": \"<b>1.1</b>\"}", "<html>Log in to the hotel</html>"] { #expect(await ask(page(text)) == ("nothing", 1)) }
        #expect(await ask(Server.Reply(status: 404, body: Data("{\"version\": \"1.1\"}".utf8))) == ("nothing", 1))
        #expect(await ask(Server.Reply(isCut: true)) == ("nobody", 1))
    }

    /// Without a connection nobody has been asked.
    @Test func thatIsSomethingElseThanNobodyBeingThere() async {
        #expect(await Newest.ask(URL(string: "https://127.0.0.1:1/version.json")!) == .nobody)
        for answer in [Version.Answer.version(Version("1.1")!), .nothing, .nobody] { #expect(Version.Answer(answer.text) == answer) }
        #expect(Version.Answer("") == .nobody && Version.Answer("<b>1.1</b>") == .nobody)
    }

    @Test func aLongPageIsNotReadToItsEnd() async {
        func long(_ count: Int) -> Server.Reply { page("{\"version\":\"1.1\"}" + String(repeating: " ", count: count - 17)) }
        #expect(await ask(long(1000)) == ("1.1", 1))
        #expect(await ask(long(1001)) == ("nothing", 1))
    }

    @Test func nobodyCanSendItElsewhere() async {
        let other = Server.start { _, _ in Server.Reply(body: Data("{\"version\": \"6.6\"}".utf8)) }
        let (answer, count) = await ask(Server.Reply(status: 302, redirect: URL(string: "https://\(other)/version.json")!))
        #expect(answer != "6.6" && count == 1)
        #expect(Server.seen(other).isEmpty)
    }

    @Test func versionsAreComparedAsNumbers() throws {
        func version(_ text: String) throws -> Version { try #require(Version(text)) }
        #expect(try version("1.9") < version("1.10") && version("1.10") < version("1.10.1") && version("1.10.1") < version("2.0") && version("0.9.9") < version("1.0"))
        #expect(try version("1.1") == version("1.1.0") && version("01.1") == version("1.1"))
        #expect(try [version("1.10"), version("1.1.0"), version("1.0.2")].map(\.description) == ["1.10", "1.1", "1.0.2"])
        for text in ["", "1", "1.", ".1", "1..1", "1.1.1.1", "v1.1", "1.1b", "+1.1", "-1.1", "1,1", " 1.1", "1.1\n", "\u{661}.\u{661}", "99999999999999999999.1"] { #expect(Version(text) == nil, "\(text)") }
    }
}
