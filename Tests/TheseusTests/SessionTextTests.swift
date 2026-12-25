import Foundation
import XCTest
@testable import Theseus

/// The fixed wording on a session's content (`SessionText`): English reads exactly as it did before there were
/// languages, Chinese has every string, and nothing that is saved or sent to a model changes with the language.
final class SessionTextTests: XCTestCase {
    private let en = SessionLanguage.english, zh = SessionLanguage.chinese

    private func card(_ kind: CardKind, _ verdict: Verdict, origin: CardOrigin = .proactive, about: String = "rents fell 5%") -> Card {
        Card(id: "c", createdAt: Date(timeIntervalSince1970: 0), origin: origin, question: origin == .direct ? about : nil,
             kind: kind, about: about, headline: "Rents fell 3%, not 5%", detail: "The city's figures show 3%.",
             verdict: verdict, confidence: .high, sources: [])
    }

    private func note(_ kind: ReasoningKind, fallacy: String? = nil) -> ReasoningNote {
        ReasoningNote(id: "n", createdAt: Date(timeIntervalSince1970: 0), kind: kind, fallacy: fallacy, headline: "One city isn't every city",
                      detail: "The step from Berlin to all cities isn't argued.", quote: "it worked in Berlin so it works everywhere", line: 7)
    }

    private func recap(_ language: SessionLanguage) -> Recap {
        let rent = Recap.Topic(id: "rent", label: "Rent caps", summary: "Whether caps lower rents.", firstLine: 1, drift: .onTrack,
                               agreed: ["Supply matters"], contested: ["Caps cut building", "Berlin shows it works"],
                               open: ["What about new builds?"], gaps: ["Effect on upkeep"], checked: 1,
                               subtopics: [Recap.Topic(id: "food", label: "Lunch", summary: "", firstLine: 9, drift: .tangent,
                                                       agreed: [], contested: [], open: [], gaps: [], checked: 0)])
        let drift = Recap.Topic(id: "cars", label: "Parking", summary: "", firstLine: 14, drift: .offTrack,
                                agreed: [], contested: [], open: ["Who pays?"], gaps: [], checked: 0)
        return Recap(title: "Rent caps", date: Date(timeIntervalSince1970: 1_800_000_000), minutes: 12.4,
                     centralQuestion: "Do rent caps work?", topics: [rent, drift], notDiscussed: ["Housing benefit", "Zoning"],
                     checked: [.init(id: "c1", about: "rents fell 5%", headline: "Rents fell 3%, not 5%", verdict: .disputed, line: 4, url: "https://example.org/a"),
                               .init(id: "c2", about: "median rent", headline: "Median rent is €14 per m²", verdict: .na, line: nil, url: nil)],
                     notes: [note(.fallacy)], language: language)
    }

    // MARK: English is what it was

    /// Every label as the apps showed it before the wording moved into `SessionText`, written out here by hand.
    func testEnglishLabelsReadAsBefore() {
        XCTAssertEqual(CardKind.allCases.map { $0.title(in: en) }, ["Fact check", "Data", "Research", "News", "Definition", "Answer"])
        XCTAssertEqual(CardKind.allCases.map(\.title), CardKind.allCases.map { $0.title(in: en) })
        XCTAssertEqual(Verdict.allCases.map { $0.label(in: en) }, ["Supported", "Disputed", "Mixed", "Unclear", ""])
        XCTAssertEqual(Verdict.allCases.map { $0.word(in: en) }, Verdict.allCases.map(\.rawValue), "the recap's Markdown names the saved value")
        XCTAssertEqual(Confidence.allCases.map { $0.title(in: en) }, Confidence.allCases.map { $0.rawValue.capitalized })
        XCTAssertEqual(ReasoningKind.allCases.map { $0.title(in: en) },
                       ["Doesn't follow", "Unstated assumption", "Conflicts with earlier", "Numbers don't add up"])
        XCTAssertEqual(ClaimStatus.allCases.map { $0.title(in: en) }, ["Agreed", "Contested", "Unresolved", "Not explored"])

        XCTAssertEqual(card(.factCheck, .disputed).kicker(in: en), "Fact check · Disputed")
        XCTAssertEqual(card(.data, .na).kicker(in: en), "Data")
        XCTAssertEqual(card(.answer, .supported, origin: .direct).kicker(in: en), "You asked · Supported")
        XCTAssertEqual(card(.answer, .na, origin: .direct).kicker(in: en), "You asked")
        XCTAssertEqual(card(.factCheck, .mixed).reLine(in: en), "Re: “rents fell 5%”")
        XCTAssertNil(card(.answer, .na, origin: .direct).reLine(in: en))
        XCTAssertNil(card(.data, .na, about: "").reLine(in: en))
        XCTAssertEqual(note(.contradiction).kicker(in: en), "Reasoning · Conflicts with earlier")
        XCTAssertEqual(note(.fallacy, fallacy: "False dilemma").kicker(in: en), "Reasoning · False dilemma")

        let said: [(String, String)] = [
            (en[.couldntVerify], "Couldn't verify: treat with care"), (en[.noWebSearch], "Answered without a web search"),
            (en.count(1, .source, .sources), "1 source"), (en.count(3, .source, .sources), "3 sources"),
            (en[.sourcesHeading], "Sources"), (en[.confidence], "Confidence"), (en[.time], "Time"),
            (en[.answering], WorkStatus.answering.rawValue), (en[.researching], WorkStatus.researching.rawValue),
            (en.text(.unverifiedCard, "Rents fell"), "Unverified: Rents fell"),
            (en[.worthChecking], "Worth Checking"), (en[.notCheckedYet], "Not checked yet"), (en[.checking], "Checking…"),
            (en[.checkedNoAnswer], "Checked, no clear answer"), (en[.check], "Check"), (en.text(.checkNamed, "Rents"), "Check: Rents"),
            (en.text(.showAll, 5), "Show All 5"), (en[.showFewer], "Show Fewer"), (en.text(.toCheck, 4), "4 to Check"),
            (en[.earlier], "Earlier"), (en[.now], "Now"), (en[.comma], ", "), (en[.colon], ": "), (en[.reasoningNote], "Reasoning note"),
            (en[.discussingNow], "Discussing now"), (en[.notDiscussedYet], "Not discussed yet"), (en[.offTrack], "Off track"),
            (en[.tangent], "Tangent"), (en[.forSide], "For"), (en[.against], "Against"), (en[.openQuestion], "Open question"),
            (en[.notRaisedYet], "Not raised yet"), (en.count(1, .gap, .gaps), "1 gap"), (en.count(2, .gap, .gaps), "2 gaps"),
            (en[.cardAboutThis], "There is a card about this"), (en[.claimNotChecked], "Factual claim, not checked yet"),
            (en[.supportedByEvidence], "Supported by evidence"), (en[.disputedByEvidence], "Disputed by evidence"),
            (en[.mixedEvidence], "Mixed evidence"), (en.text(.firstSaid, "rents fell"), "First said: “rents fell”"),
            (en.count(1, .pointFoldedIn, .pointsFoldedIn), "1 related point folded in"),
            (en.count(3, .pointFoldedIn, .pointsFoldedIn), "3 related points folded in"),
            (en[.checkThisClaim], "Check This Claim"), (en.text(.checkThisClaimQuestion, "Rents fell 5%"), "Check this claim: Rents fell 5%"),
            (en[.currentTopic], "Now"), (en[.cards], "Cards"), (en[.earlierTopicsHeading], "Earlier Topics"), (en[.points], "Points"),
            (en[.noPointsYet], "No points yet."), (en[.evidence], "Evidence"), (en[.question], "Question"), (en[.point], "Point"),
            (en[.discussed], "Discussed"), (en[.showAllPoints], "Show All Points"), (en.text(.showAllPointsCount, 6), "Show All 6 Points"),
            (en[.waitingForTalk], "Waiting for the conversation…"), (en[.findingTopic], "Finding the topic…"),
            (en[.noCardsInChat], "No cards in this chat."), (en[.noMap], "No map"), (en[.tooShortToMap], "This chat was too short to map."),
            (en.text(.aboutCost, 0.126), String(format: "about $%.2f", 0.126)),
            (en[.plannedNotDiscussed], "Planned but Not Discussed"), (en[.checkedDuringTalk], "Checked During the Talk"),
            (en[.reasoningToRevisit], "Reasoning to revisit"), (en.text(.notExploredItem, "Upkeep"), "Not explored: Upkeep"),
            (en.text(.fromLine, 12), "from L12"), (en[.nothingMapped], "Nothing was mapped in this session."),
            (en[.noTopicsMapped], "No topics were mapped in this chat."),
        ]
        for (now, before) in said { XCTAssertEqual(now, before) }
    }

    /// The recap and its Markdown, character for character as the code before `SessionText` built them.
    func testTheEnglishRecapReadsAsBefore() {
        let r = recap(en)
        XCTAssertEqual(r.stats, "12 min · 3 topics · 2 checked")
        XCTAssertEqual(r.followUp, "4 points are still unsettled, 1 question nobody explored: worth picking up next time.")
        var one = r
        one.topics = [Recap.Topic(id: "t", label: "T", summary: "", firstLine: 1, drift: .onTrack, agreed: [], contested: ["a"], open: [], gaps: [], checked: 0)]
        one.checked = []
        XCTAssertEqual(one.stats, "12 min · 1 topic · 0 checked")
        XCTAssertEqual(one.followUp, "1 point is still unsettled: worth picking up next time.")
        one.topics[0].contested = []
        one.topics[0].gaps = ["a", "b"]
        XCTAssertEqual(one.followUp, "2 questions nobody explored: worth picking up next time.")

        let df = DateFormatter(); df.dateStyle = .medium; df.timeStyle = .short
        XCTAssertEqual(r.markdown, """
        # Rent caps

        \(df.string(from: r.date)) · 12 min

        **Central question:** Do rent caps work?

        ## Topics

        ### Rent caps

        Whether caps lower rents.

        - Agreed: Supply matters
        - Contested: Caps cut building; Berlin shows it works
        - Unresolved: What about new builds?
        - Not explored: Effect on upkeep

        #### Lunch (tangent)


        ### Parking (off track)

        - Unresolved: Who pays?

        **Planned but not discussed:** Housing benefit; Zoning

        ## Checked

        - **Rents fell 3%, not 5%** (disputed) · L4 · [source](https://example.org/a)
        - **Median rent is €14 per m²** (n/a)

        ## Reasoning to revisit

        - **One city isn't every city** · L7: “it worked in Berlin so it works everywhere”. The step from Berlin to all cities isn't argued.

        """)
    }

    /// English is never looked up in a table, and nothing an English session saved is reworded when it is shown.
    func testEnglishIsShownAsSaved() {
        XCTAssertNil(SessionText.wording[en.id])
        for text in SessionText.allCases { XCTAssertEqual(en[text], text.english) }
        for saved in ["No reliable answer found", "Discussion", "Earlier topics", "Speaker 2", "Rents fell 3%"] {
            XCTAssertEqual(en.shown(saved), saved)
        }
        XCTAssertEqual(en.speakerName("Speaker 2", names: nil), "Speaker 2")
        XCTAssertEqual(en.speakerName("Speaker 2", names: ["Speaker 2": "Ben"]), "Ben")
    }

    // MARK: Another language

    /// A language's table has every string, with the same blanks to fill in as the English.
    func testEveryStringHasChineseWording() throws {
        let table = try XCTUnwrap(SessionText.wording["zh-Hans"])
        func blanks(_ s: String) -> [String] {
            let r = try! NSRegularExpression(pattern: #"%(\.\d+)?[a-zA-Z@]"#)
            return r.matches(in: s, range: NSRange(s.startIndex..., in: s)).map { String(s[Range($0.range, in: s)!]) }
        }
        for text in SessionText.allCases {
            let wording = try XCTUnwrap(table[text], "no Chinese for “\(text.english)”")
            XCTAssertFalse(wording.isEmpty)
            XCTAssertEqual(blanks(wording), blanks(text.english), "“\(text.english)” and “\(wording)” take different values")
        }
    }

    func testAChineseSessionReadsInChinese() {
        XCTAssertEqual(card(.factCheck, .disputed).kicker(in: zh), "事实核查 · 证据不符")
        XCTAssertEqual(card(.answer, .na, origin: .direct).kicker(in: zh), "你的提问")
        XCTAssertEqual(card(.factCheck, .mixed, about: "房租降了 5%").reLine(in: zh), "关于“房租降了 5%”")
        XCTAssertEqual(note(.hiddenPremise).kicker(in: zh), "推理 · 隐含假设")
        XCTAssertEqual(zh.count(1, .source, .sources), "1 个来源")
        var reminder = card(.answer, .na)
        reminder.moments = []
        XCTAssertEqual([reminder.kicker(in: zh), reminder.kicker(in: en)], ["此前谈到", "From earlier"])
        XCTAssertNil(reminder.reLine(in: zh))
        XCTAssertEqual(zh.shown("Discussion"), "讨论")
        XCTAssertEqual(zh.shown("Earlier topics"), "较早的话题")
        XCTAssertEqual(zh.shown("No reliable answer found"), "未找到可靠的答案")
        XCTAssertEqual(zh.shown("房租管制有用吗？"), "房租管制有用吗？", "what the models wrote is left alone")
        XCTAssertEqual(zh.speakerName("Speaker 2", names: nil), "说话人 2")
        XCTAssertEqual(zh.speakerName("Speaker 2", names: ["Speaker 2": "小王"]), "小王")
        XCTAssertEqual(zh.speakerName("主持人", names: nil), "主持人")

        let r = recap(zh)
        XCTAssertEqual(r.stats, "12 分钟 · 3 个话题 · 核查 2 项")
        XCTAssertEqual(r.followUp, "仍有 4 个要点尚无定论，1 个问题无人探讨，值得下次继续讨论。")
        let md = r.markdown
        for line in ["**核心问题：**Do rent caps work?", "## 话题", "- 已有共识：Supply matters", "- 有争议：Caps cut building；Berlin shows it works",
                     "#### Lunch（题外话）", "### Parking（偏题）", "**计划讨论但未谈到：**Housing benefit；Zoning", "## 已核查",
                     "- **Rents fell 3%, not 5%**（证据不符） · L4 · [来源](https://example.org/a)", "## 待推敲的推理",
                     "· L7：“it worked in Berlin so it works everywhere”。The step"] {
            XCTAssertTrue(md.contains(line), "missing: \(line)\n\(md)")
        }
    }

    /// A language with no table yet, or one that lacks a string, shows English: adding a language is adding a table.
    func testALanguageWithoutWordingFallsBackToEnglish() {
        let fr = SessionLanguage(id: "fr", name: "French", recognizer: "fr-FR", writtenAs: "French")
        XCTAssertEqual(card(.factCheck, .disputed).kicker(in: fr), "Fact check · Disputed")
        XCTAssertEqual(fr.shown("Discussion"), "Discussion")
        XCTAssertEqual(fr.speakerName("Speaker 2", names: nil), "Speaker 2")
        XCTAssertEqual(recap(fr).stats, recap(en).stats)
        XCTAssertEqual(recap(fr).markdown, recap(en).markdown)
    }

    /// What is saved stays in English whatever the language: only what is drawn changes.
    @MainActor func testWhatIsSavedStaysEnglish() {
        let c = Session.noAnswerCard(question: "房价会跌吗？", finished: true, searched: true, at: Date())
        XCTAssertEqual(c.headline, "No reliable answer found")
        XCTAssertEqual(zh.shown(c.headline), "未找到可靠的答案")
        XCTAssertEqual(zh.shown(c.detail), "Theseus 搜索后仍未找到可信的答案。")
        for failure in [LLMError.Kind.network, .auth, .refusal, .api] {
            let failed = Session.noAnswerCard(question: "q", finished: false, searched: false, at: Date(), failure: failure)
            XCTAssertNotEqual(zh.shown(failed.headline), failed.headline, failed.headline)
            XCTAssertNotEqual(zh.shown(failed.detail), failed.detail, failed.detail)
        }
        XCTAssertEqual(CardKind.factCheck.rawValue, "fact_check")
        XCTAssertEqual(SessionLanguage.chinese.listName, "Chinese (Mandarin), experimental")
        XCTAssertEqual(SessionLanguage.english.listName, "English (US)")
    }
}
