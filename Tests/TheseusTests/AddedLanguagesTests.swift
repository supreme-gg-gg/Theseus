import Foundation
import XCTest
@testable import Theseus

/// The languages added after English and Chinese (French, German, Japanese, Korean, Spanish): their entries, their
/// tables of wording, and the text rules in their scripts. English and Chinese (Mandarin) are pinned in
/// LanguageTests and SessionTextTests.
final class AddedLanguagesTests: XCTestCase {
    private func language(_ name: String) -> SessionLanguage { SessionLanguage.matching(name)! }

    private func blanks(_ s: String) -> [String] {
        let r = try! NSRegularExpression(pattern: #"%(\.\d+)?[a-zA-Z@]"#)
        return r.matches(in: s, range: NSRange(s.startIndex..., in: s)).map { String(s[Range($0.range, in: s)!]) }
    }

    // MARK: The list

    func testTheListIsTheSevenOffered() {
        let all = SessionLanguage.tested
        XCTAssertEqual(all.map(\.id), ["en", "zh-Hans", "fr-FR", "de-DE", "ja-JP", "ko-KR", "es-ES"], "the order the pickers list them in")
        XCTAssertEqual(all.map(\.listName), ["English", "Chinese (Mandarin), experimental", "French, experimental", "German, experimental",
                                             "Japanese, experimental", "Korean, experimental", "Spanish, experimental"])
        XCTAssertEqual(Set(all.map(\.recognizer)).count, all.count, "one entry for each recognizer locale")
        XCTAssertEqual(all.filter { !$0.experimental }, [.english], "everything but English is marked experimental")
        for l in all {
            XCTAssertEqual(SessionLanguage.saved(l.id), l)
            XCTAssertEqual(SessionLanguage.matching(l.id), l)
            XCTAssertEqual(SessionLanguage.matching(l.recognizer), l)
            XCTAssertEqual(SessionLanguage.matching(l.name), l)
            if l != .english { XCTAssertNotNil(SessionText.wording[l.id], "\(l.name) has no table of wording") }
        }
        XCTAssertEqual(Set(all.map(\.id)).subtracting(["en"]), Set(SessionText.wording.keys), "a table no language uses")
        // A bare code or a name on the command line.
        XCTAssertEqual(["es", "de", "fr", "ja", "ko", "zh", "en", "spanish", "German"].map { language($0).id },
                       ["es-ES", "de-DE", "fr-FR", "ja-JP", "ko-KR", "zh-Hans", "en", "es-ES", "de-DE"])
        // A session saved in a language this version doesn't offer opens as English (its content is unchanged).
        XCTAssertEqual(SessionLanguage.saved("it-IT"), .english)
        XCTAssertNil(SessionLanguage.matching("it"))
    }

    func testAddedLanguagesAreNamedInThePrompts() {
        for l in SessionLanguage.tested where l != .english {
            let name = try! XCTUnwrap(l.writtenAs, l.name)
            XCTAssertTrue(Prompts.inLanguage("system", l).contains("held in \(name)"), l.name)
            XCTAssertEqual([l.wakePhrase, l.doubtPhrases, l.sumNotes, l.tellsSettled, l.cutsLongResults], [false, false, false, false, true], l.name)
        }
        XCTAssertEqual(Prompts.inLanguage("system", .english), "system", "English prompts are sent as they are")
    }

    @MainActor func testAPickerKeepsTheLanguageInUse() {
        let choices = LanguageChoices()
        XCTAssertEqual(choices.list(with: .english), [.english])
        XCTAssertEqual(choices.list(with: language("ko")), [.english, language("ko")], "a session from another device keeps its language in the list")
    }

    // MARK: The tables

    /// Every table has every string, with the same blanks to fill in as the English, and nothing invisible in it.
    func testEveryTableHasEveryString() {
        for (key, table) in SessionText.wording.sorted(by: { $0.key < $1.key }) {
            for text in SessionText.allCases {
                guard let wording = table[text] else { XCTFail("\(key) has no wording for “\(text.english)”"); continue }
                XCTAssertFalse(wording.trimmingCharacters(in: .whitespaces).isEmpty, "\(key) \(text)")
                XCTAssertEqual(blanks(wording), blanks(text.english), "\(key): “\(text.english)” and “\(wording)” take different values")
                for mark in ["\u{200B}", "\u{200C}", "\u{200D}", "\u{200E}", "\u{200F}", "\u{FEFF}", "\u{00A0}\u{00A0}", "\n"] {
                    XCTAssertFalse(wording.contains(mark), "\(key) \(text) has an invisible character")
                }
                // Words don't start or end with a space; the punctuation between pieces may, and so may a count that
                // goes into the middle of a Chinese sentence.
                if ![.comma, .listComma, .colon, .semicolon, .inBrackets, .afterQuote, .worthPickingUp, .severalEpisodes, .severalConversations].contains(text) {
                    XCTAssertEqual(wording, wording.trimmingCharacters(in: .whitespaces), "\(key) \(text)")
                }
            }
            XCTAssertEqual(table.count, SessionText.allCases.count, key)
        }
    }

    /// A table is in its own script: a table pasted under the wrong name, or left in English, fails here.
    func testEveryTableIsInItsOwnScript() {
        let scripts: [String: ClosedRange<UInt32>] = ["zh-Hans": 0x4E00...0x9FFF, "ja-JP": 0x3040...0x9FFF, "ko-KR": 0xAC00...0xD7A3]
        let latin: Set<String> = ["de-DE", "es-ES", "fr-FR"]
        XCTAssertEqual(Set(scripts.keys).union(latin), Set(SessionText.wording.keys))
        let words: [SessionText] = [.factCheck, .supported, .disputed, .agreed, .contested, .discussion, .sourcesHeading, .reasoning, .tangent]
        for (key, table) in SessionText.wording {
            for text in words {
                let wording = table[text] ?? ""
                if let script = scripts[key] {
                    XCTAssertTrue(wording.unicodeScalars.contains { script.contains($0.value) }, "\(key) \(text): “\(wording)”")
                    XCTAssertFalse(wording.unicodeScalars.contains { $0.properties.isAlphabetic && !script.contains($0.value) && $0.value > 0x7F
                        && !(0x3000...0x9FFF).contains($0.value) }, "\(key) \(text) mixes scripts: “\(wording)”")
                }
            }
            // A table in Latin letters shares some words with English (French has "Sources", "Discussion", "Question", "Point"), never most.
            if scripts[key] == nil {
                let same = SessionText.allCases.filter { table[$0] == $0.english && $0.english.contains(where: \.isLetter) }
                XCTAssertLessThan(same.count, 12, "\(key) is still English in: \(same)")
            }
        }
        // Tables that share a script differ.
        for (a, b) in [("es-ES", "fr-FR"), ("es-ES", "de-DE"), ("fr-FR", "de-DE")] {
            XCTAssertNotEqual(SessionText.wording[a], SessionText.wording[b], "\(a) and \(b)")
        }
    }

    /// A verdict says what the evidence does. The four differ, and the card's word and the recap's word agree.
    func testVerdictsDifferAndAgree() {
        for (key, table) in SessionText.wording {
            let four = [table[.supported], table[.disputed], table[.mixed], table[.unclear]]
            XCTAssertEqual(Set(four).count, 4, key)
            XCTAssertEqual([table[.verdictSupported], table[.verdictDisputed], table[.verdictMixed], table[.verdictUnclear]].map { $0?.lowercased() },
                           four.map { $0?.lowercased() }, "\(key): the recap names the verdict as the card does")
            XCTAssertNotEqual(table[.forSide], table[.against], key)
            XCTAssertNotEqual(table[.agreed], table[.contested], key)
            XCTAssertNotEqual(table[.offTrack], table[.tangent], key)
        }
    }

    /// A count keeps its number, and the wording for one and for several is used for one and for several.
    func testCountsAndNumbers() {
        for l in SessionLanguage.tested {
            for (one, several) in [(SessionText.source, SessionText.sources), (.topic, .topics), (.gap, .gaps), (.pointFoldedIn, .pointsFoldedIn),
                                   (.pointUnsettled, .pointsUnsettled), (.questionUnexplored, .questionsUnexplored)] {
                XCTAssertTrue(l.count(1, one, several).contains("1"), "\(l.name): \(l.count(1, one, several))")
                XCTAssertTrue(l.count(12, one, several).contains("12"), "\(l.name): \(l.count(12, one, several))")
                XCTAssertEqual(l.count(1, one, several), l.text(one, 1))
                XCTAssertEqual(l.count(2, one, several), l.text(several, 2))
            }
            XCTAssertTrue(l.text(.minutes, 47).contains("47"), l.name)
            XCTAssertTrue(l.text(.speaker, 3).contains("3"), l.name)
            XCTAssertTrue(l.text(.fromLine, 1280).contains("L1280"), "\(l.name): a line is named as the transcript numbers it, with no separator")
            let cost = l.text(.aboutCost, 0.5)
            XCTAssertTrue(cost.contains("0.50") || cost.contains("0,50"), "\(l.name): \(cost)")
            XCTAssertEqual(l.quoted("x").count, l.quoted("").count + 1, l.name)
        }
        // Where the language writes one and several differently, the table does.
        for name in ["de", "es", "fr"] {
            let l = language(name)
            XCTAssertNotEqual(l.text(.topic, 1).replacingOccurrences(of: "1", with: ""), l.text(.topics, 1).replacingOccurrences(of: "1", with: ""), l.name)
        }
        XCTAssertEqual(language("de").text(.aboutCost, 0.12).contains("0,12"), true, "a fraction is written the language's way")
        XCTAssertEqual(SessionLanguage.english.text(.aboutCost, 0.12), "about $0.12")
        XCTAssertEqual(SessionLanguage.chinese.text(.aboutCost, 0.12), "约 $0.12")
        XCTAssertEqual(SessionLanguage.chinese.dateLocale, Locale(identifier: "zh-CN"), "Chinese dates are written as before")
        let day = Date(timeIntervalSince1970: 1_800_000_000)
        for l in SessionLanguage.tested where l != .english {
            let written = day.formatted(l.dated(.dateTime.day().month().year()))
            XCTAssertTrue(written.contains("2027"), "\(l.name): \(written)")
        }
    }

    /// Quotation marks are the language's own.
    func testQuotationMarks() {
        XCTAssertEqual(SessionLanguage.english.quoted("rents fell"), "“rents fell”")
        XCTAssertEqual(SessionLanguage.chinese.quoted("房租降了"), "“房租降了”")
        XCTAssertEqual(language("de").quoted("Mieten"), "„Mieten“")
        XCTAssertEqual(language("fr").quoted("loyers"), "«\u{00A0}loyers\u{00A0}»")
        XCTAssertEqual(language("ja").quoted("家賃"), "「家賃」")
        XCTAssertEqual(language("ko").quoted("월세"), "“월세”")
        XCTAssertEqual(language("es").quoted("alquileres"), "“alquileres”")
        for l in SessionLanguage.tested { XCTAssertTrue(l.text(.re, "x").contains(l.quoted("x")), "\(l.name): \(l.text(.re, "x"))") }
    }

    func testWhatTheEngineSavedIsShownInTheLanguage() {
        for l in SessionLanguage.tested where l != .english {
            XCTAssertNotEqual(l.shown("Earlier topics"), "Earlier topics", l.name)
            XCTAssertNotEqual(l.shown("No reliable answer found"), "No reliable answer found", l.name)
            XCTAssertEqual(l.shown("Rent caps"), "Rent caps", "what the models wrote is left alone")
            XCTAssertNotEqual(l.speakerName("Speaker 2", names: nil), "Speaker 2", l.name)
            XCTAssertEqual(l.speakerName("Speaker 2", names: ["Speaker 2": "Ana"]), "Ana")
            XCTAssertTrue(l[.searchedNoAnswer].contains("Theseus") && l[.cantReachClaude].contains("Claude"), "\(l.name): names stay as they are")
            XCTAssertTrue(l[.keyNotAccepted].contains("Settings"), "\(l.name): the app's own screen is named as it reads")
        }
    }

    // MARK: Words, by script

    func testWordsAreCountedInEveryScript() {
        // Written with spaces: what the spaces separate, whatever the letters.
        XCTAssertEqual("저는 찬성합니다. 아이슬란드의 실험에서는 생산성이 높아졌습니다.".wordCount, 6, "Korean is wide but spaced")
        XCTAssertEqual("Die Viertagewoche senkt die Arbeitslosenversicherungsbeiträge nicht.".wordCount, 6, "a compound is one word")
        XCTAssertEqual("¿Deberían adoptarla las empresas? Creo que sí.".wordCount, 7)
        XCTAssertEqual("C'est l'expérience islandaise qui l'a montré.".wordCount, 6)
        // Written without spaces: the tokenizer's words.
        let japanese = "今日は週休3日制について話したいと思います。企業は導入すべきでしょうか。"
        XCTAssertEqual(japanese.split(whereSeparator: \.isWhitespace).count, 1)
        XCTAssertTrue((12...28).contains(japanese.wordCount), "\(japanese.wordCount) words")
        // Kana and Chinese characters join without a space; Hangul and Latin letters don't.
        for c in "あカ漢語" { XCTAssertTrue(c.isUnspaced && c.joinsUnspaced, String(c)) }
        for c in "한글aéß" { XCTAssertFalse(c.isUnspaced || c.joinsUnspaced, String(c)) }
        XCTAssertTrue(Character("한").isWide, "Hangul takes two columns")
        XCTAssertEqual("한국".columns, 4)
        XCTAssertTrue("한국".isLabel)
    }

    func testJoiningKeepsOrDropsTheSpaceByScript() {
        XCTAssertEqual(Words.join("저는", "찬성합니다"), "저는 찬성합니다", "Korean keeps its spaces")
        XCTAssertEqual(Words.join("生産性は", "変わりません"), "生産性は変わりません")
        XCTAssertEqual(Words.join("Ich bin", "dafür"), "Ich bin dafür")
        XCTAssertEqual(Words.tidy("직원 약 2500명이 근무 시간을 줄였는데"), "직원 약 2500명이 근무 시간을 줄였는데", "the recognizer's Korean comes back as it was")
        XCTAssertEqual(Words.tidy("公務員 2500人が労働時間を減らしました 。"), "公務員2500人が労働時間を減らしました。")
        XCTAssertEqual(Words.firstWords("저는 찬성합니다 정말로 그렇습니다", 2), "저는 찬성합니다")
        XCTAssertEqual(String(Words.fitting("주 4일 근무제를 도입해야 할까요", columns: 12)), "주 4일")
    }

    // MARK: Sentences, by script

    func testSentencesEndAtEachScriptsMarks() {
        func head(_ text: String) -> String? { Transcriber.sentenceEnd(in: text).map { String(text[...$0]) } }
        XCTAssertEqual(head("企業は導入すべきでしょうか。私は賛成です"), "企業は導入すべきでしょうか。")
        XCTAssertEqual(head("기업들이 도입해야 할까요? 저는 찬성합니다"), "기업들이 도입해야 할까요?")
        XCTAssertEqual(head("저는 찬성합니다. 아이슬란드의 실험에서는"), "저는 찬성합니다.")
        XCTAssertEqual(head("¿Deberían adoptarla las empresas? Creo que sí"), "¿Deberían adoptarla las empresas?")
        XCTAssertEqual(head("Ich bin dafür. In Island haben etwa 2500 Beschäftigte"), "Ich bin dafür.")
        XCTAssertEqual(head("Je suis pour. En Islande, environ 2500 agents"), "Je suis pour.")
        XCTAssertNil(head("Das sind etwa 2,5 Prozent und dann stieg es"), "a decimal comma ends nothing")
    }

    // MARK: Quotes, by script

    private func lines(_ said: [(String?, String)]) -> [TranscriptLine] {
        said.enumerated().map { TranscriptLine(n: $0.offset + 1, at: Date(), text: $0.element.1, source: .replay, speaker: $0.element.0) }
    }

    private func found(_ quote: String, in talk: [TranscriptLine]) -> Int? {
        let dto = ReasoningNoteDTO(show: true, kind: "fallacy", fallacy: "x", headline: "h", detail: "d", quote: quote, line: 0,
                                   other_quote: "", other_line: 0, hinges_on_misheard_word: false, confidence: "high", map_node_id: "")
        if case .note(let n) = ReasoningRules.note(from: dto, lines: talk, existing: [], at: Date()) { return n.line }
        return nil
    }

    /// The quote as the note keeps it.
    private func kept(_ quote: String, in talk: [TranscriptLine]) -> String? {
        let dto = ReasoningNoteDTO(show: true, kind: "fallacy", fallacy: "x", headline: "h", detail: "d", quote: quote, line: 0,
                                   other_quote: "", other_line: 0, hinges_on_misheard_word: false, confidence: "high", map_node_id: "")
        if case .note(let n) = ReasoningRules.note(from: dto, lines: talk, existing: [], at: Date()) { return n.quote }
        return nil
    }

    func testAQuoteIsFoundInEveryScript() {
        let korean = lines([("민수", "제 이웃 회사가 해 봤는데 망했습니다. 그러니까 어디에서도 안 됩니다.")])
        XCTAssertEqual(found("제 이웃 회사가 해 봤는데 망했습니다 그러니까 어디에서도 안 됩니다", in: korean), 1)
        XCTAssertNil(found("제 이웃 회사가 해 봤는데 성공했습니다 그러니까 어디에서나 됩니다", in: korean))

        let japanese = lines([("健太", "隣の会社が試して倒産しました。だからどこでもうまくいきません。")])
        XCTAssertEqual(found("隣の会社が試して倒産しました、だからどこでもうまくいきません", in: japanese), 1, "character by character, whatever the punctuation")
        XCTAssertEqual(found("「隣の会社が試して倒産しました。だからどこでもうまくいきません。」", in: japanese), 1)
        XCTAssertNil(found("隣の会社が試して成功しました。だからどこでもうまくいきます", in: japanese))

        let german = lines([("Anna", "Die Firma meines Nachbarn hat es probiert und ging pleite, also funktioniert es nirgends.")])
        XCTAssertEqual(found("die firma meines nachbarn hat es probiert und ging pleite also funktioniert es nirgends", in: german), 1)
        XCTAssertNil(found("Die Firma meines Nachbarn hat es probiert und war erfolgreich", in: german))
        XCTAssertEqual(kept("„Die Firma meines Nachbarn hat es probiert und ging pleite, also funktioniert es nirgends.“", in: german),
                       "Die Firma meines Nachbarn hat es probiert und ging pleite, also funktioniert es nirgends.", "the note keeps the words without the model's marks")

        let french = lines([("Élodie", "L’entreprise de mon voisin a essayé et a fait faillite, donc ça ne marche nulle part.")])
        XCTAssertEqual(found("l'entreprise de mon voisin a essayé et a fait faillite donc ça ne marche nulle part", in: french), 1, "either apostrophe")
        XCTAssertEqual(kept("«\u{00A0}L’entreprise de mon voisin a essayé et a fait faillite, donc ça ne marche nulle part.\u{00A0}»", in: french),
                       "L’entreprise de mon voisin a essayé et a fait faillite, donc ça ne marche nulle part.", "nor the spaces French sets inside its marks")
        XCTAssertNil(found("L’entreprise de mon voisin a essayé et a très bien réussi", in: french))

        let spanish = lines([("Diego", "La empresa de mi vecino lo probó y quebró, así que no funciona en ningún sitio.")])
        XCTAssertEqual(found("la empresa de mi vecino lo probo y quebro asi que no funciona en ningun sitio", in: spanish), 1, "with or without accents")
        XCTAssertNil(found("La empresa de mi vecino lo probó y le fue muy bien", in: spanish))
    }

    // MARK: Transcripts and outlines

    func testSpeakersAreReadInScriptsWithoutCapitals() {
        let said = ReplayText.utterances("""
        민수: 저는 찬성합니다.
        健太：賛成です。
        [ask] 지현: 포모도로 기법이 뭐예요?
        Ana María: Creo que sí.
        Élodie: Je suis pour.
        aber: das stimmt nicht.
        """)
        XCTAssertEqual(said.map(\.speaker), ["민수", "健太", "지현", "Ana María", "Élodie", nil])
        XCTAssertEqual(said.map(\.ask), [false, false, true, false, false, false])
        XCTAssertEqual(said[2].text, "포모도로 기법이 뭐예요?")
        XCTAssertEqual(ReplayText.utterances("정말 그럴까요? 네: 그렇습니다.").map(\.speaker), [nil], "a sentence is not a speaker")
    }

    func testAnOutlinesQuestionIsFoundInEveryScript() {
        XCTAssertEqual(Outline.question(in: "먼저 비용. 기업들이 도입해야 할까요? 그다음 급여."), "기업들이 도입해야 할까요?")
        XCTAssertEqual(Outline.question(in: "D’abord le prix. Les entreprises doivent-elles l’adopter ? Ensuite le salaire."), "Les entreprises doivent-elles l’adopter ?")
        XCTAssertEqual(Outline.question(in: "まず価格。企業は導入すべきでしょうか？次に給料。"), "企業は導入すべきでしょうか？")
        XCTAssertEqual(Outline.question(in: "Erst der Preis. Sollten Firmen sie einführen? Dann das Gehalt."), "Sollten Firmen sie einführen?")
        XCTAssertEqual(Outline.question(in: "Primero el precio. ¿Deberían adoptarla las empresas? Luego el sueldo."), "¿Deberían adoptarla las empresas?")
    }

    // MARK: Earlier sessions of a project

    func testTheLanguageOfATypedQuestion() {
        let asked = [
            "Was haben wir über die Mietpreisbremse gesagt?": "de-DE", "¿Qué dijimos sobre el alquiler?": "es-ES",
            "Qu’avons-nous dit sur les loyers ?": "fr-FR", "家賃について何を話しましたか": "ja-JP", "Priya 가 뭐라고 했어?": "ko-KR",
            "房租管制我们聊过什么": "zh-Hans", "What did we say about rent control?": "en",
        ]
        for (question, id) in asked { XCTAssertEqual(SessionLanguage.of(question).id, id, question) }
        for short in ["Priya?", "nuclear?", "ok", "Ben on nuclear?", "Tesla Model 3 range?"] { XCTAssertEqual(SessionLanguage.of(short), .english, short) }
    }

    func testNothingFoundInEarlierSessionsReadsAsASentence() {
        func detail(_ l: SessionLanguage, _ n: Int, podcast: Bool) -> String {
            l.text(.notAmongTopics, podcast ? l.count(n, .oneEpisode, .severalEpisodes) : l.count(n, .oneConversation, .severalConversations))
        }
        XCTAssertEqual(detail(language("de"), 3, podcast: true), "Unter den Themen und Hauptpunkten der 3 durchsuchten Folgen kommt es nicht vor.")
        XCTAssertEqual(detail(language("de"), 1, podcast: false), "Unter den Themen und Hauptpunkten des einen durchsuchten Gesprächs kommt es nicht vor.")
        XCTAssertEqual(detail(language("es"), 2, podcast: false), "No está entre los temas y puntos principales de las 2 conversaciones revisadas.")
        XCTAssertEqual(detail(language("ja"), 12, podcast: true), "調べた 12 回分の話題と主な論点の中にはありません。")
        for l in SessionLanguage.tested where l != .english {
            for n in [1, 4] {
                for podcast in [true, false] {
                    let text = detail(l, n, podcast: podcast)
                    XCTAssertFalse(text.contains("%"), "\(l.name): \(text)")
                    XCTAssertEqual(text.contains("4"), n == 4, "\(l.name): \(text)")
                }
            }
        }
    }

    func testAMomentIsNamedInTheLanguage() {
        let day = Date(timeIntervalSince1970: 1_797_000_000)
        XCTAssertEqual(Moment.name(title: "Episode 9: Rent", date: day, in: language("de")), "Folge 9")
        XCTAssertEqual(Moment.name(title: "Episode 9: Rent", date: day, in: language("ja")), "第9回")
        XCTAssertEqual(language("fr").text(.andMore, "Ép. 2, Ép. 5", 3), "Ép. 2, Ép. 5 et 3 autres")
        var reminder = Card(id: "c", createdAt: day, origin: .proactive, kind: .answer, about: "", headline: "h", detail: "", verdict: .na, confidence: .high, sources: [])
        reminder.moments = []
        XCTAssertEqual(["de", "ko"].map { reminder.kicker(in: language($0)) }, ["Von früher", "이전 대화에서"])
    }
}
