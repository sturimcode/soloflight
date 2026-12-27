import Testing
@testable import Core

@Suite struct UnitsTests {
    /// A box for the size of a picture. One menu says what the width and the height are measured in, and another one belongs to the resolution.
    private func size(_ unit: String = "inches", width: String = "22.22") -> Screen {
        func box(_ x: Double, _ y: Double) -> Box { Box(x: x, y: y, width: 100, height: 20) }
        return Screen(version: 1, windowID: 1, controls: [
            Control(id: 1, kind: .field, name: "Width:", value: width, box: box(100, 100), part: .dialog), Control(id: 2, kind: .field, name: "Height:", value: "12", box: box(100, 130), part: .dialog),
            Control(id: 3, kind: .menu, name: "inches", value: unit, box: box(220, 115), part: .dialog), Control(id: 4, kind: .menu, name: "Resolution", value: "pixels/inch", box: box(220, 160), part: .dialog),
            Control(id: 5, kind: .menu, name: "Every", value: "minutes", box: box(220, 190), part: .dialog), Control(id: 6, kind: .field, name: "Wait", value: "5", box: box(100, 190), part: .dialog),
        ])
    }

    @Test(arguments: [("800", "make it 800 pixels wide", "pixels"), ("800 pixels", "make it 800 pixels wide", "pixels"), ("ten", "ten centimeters wide please", "centimeters"), ("eight hundred", "eight hundred px", "px"),
                      ("800", "800 by 600 pixels", "pixels"), ("600", "800 by 600 pixels", "pixels"), ("50%", "50% of that", "percent"), ("2", "5 inches wide and 2 cm high", "cm"), ("5", "every 5 minutes", "minutes"),
                      ("800", "put 800 in the box", nil), ("800", "800 wide", nil), ("3", "the pixels in line 3", nil), ("", "800 pixels", nil), ("7", "800 pixels", nil), ("800", "800", nil)] as [(String, String, String?)])
    func whatANumberIsMeasuredIn(number: String, said: String, unit: String?) { #expect(Units.said(with: number, in: said) == unit) }

    @Test func theMenuBesideItHasToSayTheSame() {
        func change(_ id: Int, _ number: String, _ said: String, _ screen: Screen) -> String? { Units.toChange(for: screen.control(id)!, number, in: said, on: screen).map { "\($0.control.id) \($0.unit)" } }
        #expect(change(1, "800", "make it 800 pixels wide", size()) == "3 pixels" && change(2, "10", "10 centimeters high", size()) == "3 centimeters" && change(1, "50", "50 percent of the width", size()) == "3 percent")
        // It says so already, in whatever way it is written.
        #expect(change(1, "5", "5 inches", size()) == nil && change(1, "5", "5 inches", size("in")) == nil && change(1, "5", "5 centimetres", size("cm")) == nil)
        // Another kind of thing, no unit at all, and one that is about what stands there now.
        #expect(change(1, "5", "5 megabytes", size()) == nil && change(1, "5", "5 wide", size()) == nil && change(1, "30", "30 percent smaller", size()) == nil)
        #expect(change(6, "2", "wait 2 hours", size()) == "5 hours")
        // What is gray or behind the box doesn't count.
        #expect(change(1, "800", "800 pixels", size().after { $0.controls[2].isEnabled = false }) == nil && change(1, "800", "800 pixels", size().after { $0.controls[2].part = .content }) == nil)
        #expect(Units.areSame("cm", "Centimeters") && !Units.areSame("pixels/inch", "pixels") && !Units.areSame("Custom", "Custom") && !Units.areSame("mb", "kb"))
    }

    @Test(arguments: [("800 pixels", "22.22", "make it 800 pixels wide", "800"), ("eight hundred pixels", "1600", "eight hundred pixels", "800"), ("800", "22 pt", "800 pixels", "800 px"), ("12", "22 pt", "12 points", "12"),
                      ("12", "22 pt", "make it 12", "12"), ("ten", "5.08 cm", "ten inches", "10 in"), ("5 minutes", "", "5 minutes", "5 minutes"), ("5 minutes", "10 minutes", "5 minutes", "5 minutes"),
                      ("50 percent", "22.22", "50 percent", "50"), ("two inches", "Untitled", "two inches", "two inches")] as [(String, String, String, String)])
    func theNumberIsWrittenTheWayTheFieldWantsIt(words: String, value: String, said: String, written: String) {
        #expect(Written.entry(words, into: Control(id: 1, kind: .field, name: "Width:", value: value), of: said) == written)
    }

    @Test(arguments: [("30", "make it 30 percent smaller", "100", "70"), ("30 percent", "make it 30 percent smaller", "22.22", "15.55"), ("twenty", "twenty percent bigger", "12", "14"), ("10%", "10% wider", "1600", "1760"),
                      ("10", "reduce the width by 10 percent", "1600", "1440"), ("10", "scale it up by 10 percent", "50", "55"), ("30", "scale it down to 30 percent", "100", "30"), ("30", "30 percent", "100", "30"),
                      ("100", "100 percent smaller", "50", "100"), ("4", "4 columns and 30 percent smaller", "2", "4"), ("50", "50 percent smaller", "22 pt", "11 pt"),
                      ("50", "50 percent bigger", "1,600", "50"), ("50", "50 percent bigger", "1.2.3", "50"), ("50", "50 percent bigger", "7 of 9", "50")] as [(String, String, String, String)])
    func aShareIsOfWhatStandsThere(words: String, said: String, value: String, written: String) {
        #expect(Written.entry(words, into: Control(id: 1, kind: .field, name: "Width:", value: value), of: said) == written)
    }
}
