import XCTest
@testable import Theseus

final class WholeSentencesTests: XCTestCase {
    private func lines(_ said: (String?, String)...) -> [TranscriptLine] {
        said.enumerated().map { TranscriptLine(n: $0.offset + 1, at: Date(timeIntervalSince1970: Double($0.offset)), text: $0.element.1, source: .mic, ask: false, speaker: $0.element.0) }
    }

    func testTheWholeSentenceIsShown() {
        let l = lines(("Ana", "We tried it last year. If the street is closed on Saturdays, the shops at the lower end lose the people who come by car. That was it."))
        XCTAssertEqual(WholeSentences.around("the shops at the lower end lose the people", line: 1, in: l),
                       "If the street is closed on Saturdays, the shops at the lower end lose the people who come by car.")
        XCTAssertEqual(WholeSentences.around("The shops, at the lower end", line: 1, in: l),
                       "If the street is closed on Saturdays, the shops at the lower end lose the people who come by car.", "whatever the punctuation")
        XCTAssertEqual(WholeSentences.around("nobody said this", line: 1, in: l), "nobody said this")
        XCTAssertEqual(WholeSentences.around("the shops", line: 7, in: l), "the shops")
    }

    func testAShortOneComesWithTheSentenceNextToIt() {
        let l = lines(("Ben", "You can't sell the bench."), ("Ana", "They could take the plans and build it elsewhere."), ("Ana", "Our contract forbids that."), ("Ben", "Good."))
        XCTAssertEqual(WholeSentences.around("Our contract forbids that", line: 3, in: l), "They could take the plans and build it elsewhere. Our contract forbids that.")
        XCTAssertEqual(WholeSentences.around("They could take the plans", line: 2, in: l), "They could take the plans and build it elsewhere. Our contract forbids that.",
                       "nothing of hers before it, so the one after")
        XCTAssertEqual(WholeSentences.around("Good", line: 4, in: l), "Good.", "never another person's words")
        let unnamed = lines((nil, "They could take the plans."), (nil, "Our contract forbids that."))
        XCTAssertEqual(WholeSentences.around("contract forbids", line: 2, in: unnamed), "Our contract forbids that.", "it may be somebody else")
    }

    func testItStaysShort() {
        let long = "This goes on and on " + String(repeating: "and on ", count: 60) + "until the end."
        XCTAssertEqual(WholeSentences.around("until the end", line: 1, in: lines(("Ana", long))), "…until the end")
        XCTAssertEqual(WholeSentences.around("This goes on", line: 1, in: lines(("Ana", long))), "This goes on…")
        let medium = "One sentence that takes up a good part of the room there is, since it is " + String(repeating: "rather ", count: 20) + "long."
        let shown = WholeSentences.around("It is so", line: 1, in: lines(("Ana", "It is so. " + medium)))
        XCTAssertEqual(shown, "It is so. " + medium)
        XCTAssertEqual(WholeSentences.around("It is so", line: 1, in: lines(("Ana", "It is so. " + medium + " " + medium))), "It is so. " + medium)
    }

    /// A full stop after a short number or an abbreviation doesn't end the sentence.
    func testAFullStopInsideASentence() {
        for (said, quote) in [("Der neue Mietendeckel für die Innenstadt beginnt am 3. Mai und gilt für alle Häuser, die vor 1990 gebaut wurden.", "gilt für alle Häuser"),
                              ("Wir müssen die Buslinien, z. B. die Nummer sieben, in den nächsten zwei Jahren viel öfter fahren lassen als bisher.", "viel öfter fahren lassen"),
                              ("El Sr. García vive en EE. UU. desde hace diez años y dice que allí nadie viaja en autobús entre semana.", "nadie viaja en autobús"),
                              ("En France, un trajet en bus coûte env. deux euros et la plupart des gens le prennent encore tous les matins.", "un trajet en bus")] {
            XCTAssertEqual(WholeSentences.around(quote, line: 1, in: lines(("Ana", said))), said)
        }
    }

    func testChinese() {
        let l = lines(("阿芳", "我先说我的立场，我不赞成搬。夜市搬到河边，老顾客根本不会跟过去。"), ("小林", "好。"), ("阿芳", "噪音可以管，规定十一点收摊就行，不用把整条街搬空，这是我一直的看法，也是大多数摊主的看法，你去问问他们就知道了，真的是这样。"), ("阿芳", "没有别的了。"))
        XCTAssertEqual(WholeSentences.around("老顾客根本不会", line: 1, in: l), "我先说我的立场，我不赞成搬。夜市搬到河边，老顾客根本不会跟过去。")
        XCTAssertEqual(WholeSentences.around("规定十一点收摊就行", line: 3, in: l), l[2].text)
        XCTAssertEqual(WholeSentences.around("没有别的了", line: 4, in: l), l[2].text + l[3].text)
    }
}
