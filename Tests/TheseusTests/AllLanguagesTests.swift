import Foundation
import XCTest
@testable import Theseus

/// Every language a session can be held in: its entry, its table of wording, and the text rules in its script.
/// English (US) and Chinese (Mandarin) are pinned in LanguageTests and SessionTextTests; these cover the rest.
final class AllLanguagesTests: XCTestCase {
    private func language(_ name: String) -> SessionLanguage { SessionLanguage.matching(name)! }

    private func blanks(_ s: String) -> [String] {
        let r = try! NSRegularExpression(pattern: #"%(\.\d+)?[a-zA-Z@]"#)
        return r.matches(in: s, range: NSRange(s.startIndex..., in: s)).map { String(s[Range($0.range, in: s)!]) }
    }

    // MARK: The list

    func testEveryEntryIsWhole() {
        let all = SessionLanguage.all
        XCTAssertEqual(Set(all.map(\.id)).count, all.count, "ids are saved with sessions and must differ")
        XCTAssertEqual(Set(all.map(\.recognizer)).count, all.count, "one entry for each recognizer locale")
        XCTAssertEqual(Set(all.map(\.name)).count, all.count)
        XCTAssertEqual(all.filter { !$0.experimental }, [.english], "everything but English (US) is marked experimental")
        for l in all {
            XCTAssertEqual(SessionLanguage.saved(l.id), l)
            XCTAssertEqual(SessionLanguage.matching(l.id), l)
            XCTAssertEqual(SessionLanguage.matching(l.recognizer), l)
            XCTAssertEqual(SessionLanguage.matching(l.name), l)
            XCTAssertEqual(l.listName, l == .english ? "English (US)" : "\(l.name), experimental")
            if let key = l.wording { XCTAssertNotNil(SessionText.wording[key], "\(l.name) names a table that isn't there: \(key)") }
        }
        XCTAssertEqual(Set(all.compactMap(\.wording)), Set(SessionText.wording.keys), "a table no language uses")
        // The ids of the first two languages are in saved sessions.
        XCTAssertEqual(SessionLanguage.english.id, "en")
        XCTAssertEqual(SessionLanguage.chinese.id, "zh-Hans")
        XCTAssertEqual(SessionLanguage.chinese.recognizer, "zh-CN")
    }

    func testABareCodeIsTheFirstOfItsFamily() {
        XCTAssertEqual(language("es").id, "es-ES")
        XCTAssertEqual(language("es-MX").name, "Spanish (Mexico)")
        XCTAssertEqual(language("spanish (mex").id, "es-MX")
        XCTAssertEqual(language("de").id, "de-DE")
        XCTAssertEqual(language("fr").id, "fr-FR")
        XCTAssertEqual(language("pt").id, "pt-BR")
        XCTAssertEqual(language("zh"), .chinese)
        XCTAssertEqual(language("en"), .english)
        XCTAssertEqual(language("ur").id, "ur-IN")
        XCTAssertEqual(language("cantonese").id, "zh-HK")
    }

    func testEnglishOfOtherRegionsIsEnglish() {
        let regions = SessionLanguage.all.filter { $0.family == "English" && $0 != .english }
        XCTAssertEqual(regions.count, 8)
        for l in regions {
            XCTAssertNil(l.writtenAs, "the prompts are sent as for English (US)")
            XCTAssertNil(l.wording)
            XCTAssertNil(l.dateLocale)
            XCTAssertEqual([l.wakePhrase, l.doubtPhrases, l.sumNotes, l.cutsLongResults], [true, true, true, false], l.name)
            XCTAssertEqual(Prompts.inLanguage("system", l), "system")
        }
    }

    func testOtherLanguagesAreNamedInThePrompts() {
        for l in SessionLanguage.all where l.family != "English" {
            let name = try! XCTUnwrap(l.writtenAs, l.name)
            XCTAssertTrue(Prompts.inLanguage("system", l).contains("held in \(name)"), l.name)
            XCTAssertEqual([l.wakePhrase, l.doubtPhrases, l.sumNotes, l.cutsLongResults], [false, false, false, true], l.name)
        }
        XCTAssertEqual(Prompts.inLanguage("system", .chinese), Prompts.inLanguage("system", SessionLanguage(id: "x", name: "x", recognizer: "zh-CN", writtenAs: "Simplified Chinese (Mandarin)")))
    }

    func testMenusGroupRegionsUnderTheirLanguage() {
        let list = SessionLanguage.grouped(SessionLanguage.all)
        XCTAssertEqual(list.settled, [.english])
        XCTAssertEqual(list.experimental.map(\.family), list.experimental.map(\.family).sorted(), "families in order of name")
        let spanish = list.experimental.first { $0.family == "Spanish" }!
        XCTAssertEqual(spanish.languages.compactMap(\.variant), ["Spain", "Chile", "Mexico", "US"], "the one a bare code means comes first")
        XCTAssertEqual(list.experimental.first { $0.family == "Chinese" }!.languages.compactMap(\.variant), ["Mandarin", "Mandarin, Taiwan"])
        XCTAssertEqual(list.experimental.first { $0.family == "English" }!.languages.count, 8)
        XCTAssertEqual(list.experimental.first { $0.family == "Urdu" }!.languages.map(\.name), ["Urdu"])
        XCTAssertNil(language("urdu").variant)
        XCTAssertEqual(list.experimental.flatMap(\.languages).count + 1, SessionLanguage.all.count)
        // A device that supports only some of them lists only those.
        let few = SessionLanguage.grouped([.english, language("ja"), language("es-MX")])
        XCTAssertEqual(few.experimental.map(\.family), ["Japanese", "Spanish"])
    }

    @MainActor func testAPickerKeepsTheLanguageInUse() {
        let choices = LanguageChoices()
        XCTAssertEqual(choices.list(with: .english), [.english])
        XCTAssertEqual(choices.list(with: language("ur")), [.english, language("ur")], "a session from another device keeps its language in the list")
    }

    func testOnlyUrduIsRightToLeft() {
        XCTAssertEqual(SessionLanguage.all.filter(\.rightToLeft).map(\.id), ["ur-IN"])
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
                if ![.comma, .colon, .semicolon, .inBrackets, .afterQuote, .worthPickingUp, .severalEpisodes, .severalConversations].contains(text) {
                    XCTAssertEqual(wording, wording.trimmingCharacters(in: .whitespaces), "\(key) \(text)")
                }
            }
            XCTAssertEqual(table.count, SessionText.allCases.count, key)
        }
    }

    /// A table is in its own script: a table pasted under the wrong name, or left in English, fails here.
    func testEveryTableIsInItsOwnScript() {
        let scripts: [String: ClosedRange<UInt32>] = [
            "zh-Hans": 0x4E00...0x9FFF, "zh-Hant": 0x4E00...0x9FFF, "yue-Hant": 0x4E00...0x9FFF, "yue-Hans": 0x4E00...0x9FFF,
            "ja": 0x3040...0x9FFF, "ko": 0xAC00...0xD7A3, "hi": 0x0900...0x097F, "mr": 0x0900...0x097F, "ne": 0x0900...0x097F,
            "bn": 0x0980...0x09FF, "pa": 0x0A00...0x0A7F, "gu": 0x0A80...0x0AFF, "ta": 0x0B80...0x0BFF, "te": 0x0C00...0x0C7F,
            "kn": 0x0C80...0x0CFF, "ml": 0x0D00...0x0D7F, "ur": 0x0600...0x06FF,
        ]
        let latin: Set<String> = ["de", "de-CH", "es", "fr", "it", "pt-BR", "pt-PT"]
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
        // Tables that share a script differ: Hindi, Marathi and Nepali; the two Portugueses; the Chineses.
        for (a, b) in [("hi", "mr"), ("hi", "ne"), ("mr", "ne"), ("pt-BR", "pt-PT"), ("zh-Hans", "zh-Hant"), ("zh-Hant", "yue-Hant"), ("es", "it")] {
            XCTAssertNotEqual(SessionText.wording[a], SessionText.wording[b], "\(a) and \(b)")
        }
        XCTAssertFalse(SessionText.wording["de-CH"]!.values.contains { $0.contains("ß") })
        XCTAssertTrue(SessionText.wording["de"]!.values.contains { $0.contains("ß") } || SessionText.wording["de"] == SessionText.wording["de-CH"])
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

    /// Numbers are filled in with the digits 0 to 9 in every language, a count keeps its number, and the wording
    /// for one and for several is used for one and for several.
    func testCountsAndNumbers() {
        for l in SessionLanguage.all {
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
        for name in ["de", "es", "fr", "it", "pt"] {
            let l = language(name)
            XCTAssertNotEqual(l.text(.topic, 1).replacingOccurrences(of: "1", with: ""), l.text(.topics, 1).replacingOccurrences(of: "1", with: ""), l.name)
        }
        XCTAssertEqual(language("de").text(.aboutCost, 0.12).contains("0,12"), true, "a fraction is written the language's way")
        XCTAssertEqual(SessionLanguage.english.text(.aboutCost, 0.12), "about $0.12")
        XCTAssertEqual(SessionLanguage.chinese.text(.aboutCost, 0.12), "约 $0.12")
        XCTAssertEqual(SessionLanguage.chinese.dateLocale, Locale(identifier: "zh-CN"), "Chinese dates are written as before")
        // Nepali's own digits are not used: the cards and the transcript have 0 to 9.
        XCTAssertEqual(language("ne").text(.aboutCost, 0.5), "लगभग $0.50")
        let day = Date(timeIntervalSince1970: 1_800_000_000)
        for l in SessionLanguage.all where l.wording != nil {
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
        XCTAssertEqual(language("ur").quoted("کرایہ"), "”کرایہ“", "nothing invisible is added around what is filled in")
        XCTAssertEqual(language("ja").quoted("家賃"), "「家賃」")
        XCTAssertEqual(language("zh-TW").quoted("房租"), "「房租」")
        for l in SessionLanguage.all { XCTAssertTrue(l.text(.re, "x").contains(l.quoted("x")), "\(l.name): \(l.text(.re, "x"))") }
    }

    /// Odia has no table: its labels are English, and the models are still told to write Odia.
    func testALanguageWithoutATableIsLabelledInEnglish() {
        let odia = language("odia")
        XCTAssertNil(odia.wording)
        XCTAssertEqual(odia[.factCheck], "Fact check")
        XCTAssertEqual(odia.text(.sources, 3), "3 sources")
        XCTAssertEqual(odia.shown("Discussion"), "Discussion")
        XCTAssertEqual(odia.speakerName("Speaker 2", names: nil), "Speaker 2")
        XCTAssertNil(odia.dateLocale)
        XCTAssertTrue(Prompts.inLanguage("system", odia).contains("held in Odia"))
        XCTAssertTrue(odia.experimental)
    }

    func testWhatTheEngineSavedIsShownInTheLanguage() {
        for l in SessionLanguage.all where l.wording != nil {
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
        XCTAssertEqual("मेरे ख़याल से हाँ। आइसलैंड छोटा देश है।".wordCount, 8)
        XCTAssertEqual("میرے خیال میں ہاں۔ آئس لینڈ چھوٹا ملک ہے۔".wordCount, 9)
        XCTAssertEqual("আমার মনে হয় হ্যাঁ।".wordCount, 4)
        XCTAssertEqual("நான் ஆதரிக்கிறேன். ஐஸ்லாந்து சிறிய நாடு.".wordCount, 5)
        XCTAssertEqual("Die Viertagewoche senkt die Arbeitslosenversicherungsbeiträge nicht.".wordCount, 6, "a compound is one word")
        XCTAssertEqual("¿Deberían adoptarla las empresas? Creo que sí.".wordCount, 7)
        XCTAssertEqual("C'est l'expérience islandaise qui l'a montré.".wordCount, 6)
        // Written without spaces: the tokenizer's words.
        let japanese = "今日は週休3日制について話したいと思います。企業は導入すべきでしょうか。"
        XCTAssertEqual(japanese.split(whereSeparator: \.isWhitespace).count, 1)
        XCTAssertTrue((12...28).contains(japanese.wordCount), "\(japanese.wordCount) words")
        let cantonese = "我覺得香港嘅樓價仲會跌，因為利息仲好高。"
        XCTAssertTrue((8...18).contains(cantonese.wordCount), "\(cantonese.wordCount) words")
        // Kana and Chinese characters join without a space; Hangul and Indian scripts don't.
        for c in "あカ漢語" { XCTAssertTrue(c.isUnspaced && c.joinsUnspaced, String(c)) }
        for c in "한글कاகతಕമગਪবa" { XCTAssertFalse(c.isUnspaced || c.joinsUnspaced, String(c)) }
        XCTAssertTrue(Character("한").isWide, "Hangul takes two columns")
        XCTAssertEqual("한국".columns, 4)
        XCTAssertEqual("हिंदी".columns, 2, "a letter with its vowel signs is one column")
        XCTAssertTrue("한국".isLabel)
        XCTAssertTrue("काम".isLabel == ("काम".columns >= 3))
    }

    func testJoiningKeepsOrDropsTheSpaceByScript() {
        XCTAssertEqual(Words.join("저는", "찬성합니다"), "저는 찬성합니다", "Korean keeps its spaces")
        XCTAssertEqual(Words.join("生産性は", "変わりません"), "生産性は変わりません")
        XCTAssertEqual(Words.join("मेरे ख़याल से", "हाँ"), "मेरे ख़याल से हाँ")
        XCTAssertEqual(Words.join("میرے خیال میں", "ہاں"), "میرے خیال میں ہاں")
        XCTAssertEqual(Words.join("Ich bin", "dafür"), "Ich bin dafür")
        XCTAssertEqual(Words.tidy("직원 약 2500명이 근무 시간을 줄였는데"), "직원 약 2500명이 근무 시간을 줄였는데", "the recognizer's Korean comes back as it was")
        XCTAssertEqual(Words.tidy("公務員 2500人が労働時間を減らしました 。"), "公務員2500人が労働時間を減らしました。")
        XCTAssertEqual(Words.tidy("लगभग 2500 कर्मचारियों ने"), "लगभग 2500 कर्मचारियों ने")
        XCTAssertEqual(Words.firstWords("저는 찬성합니다 정말로 그렇습니다", 2), "저는 찬성합니다")
        XCTAssertEqual(String(Words.fitting("주 4일 근무제를 도입해야 할까요", columns: 12)), "주 4일")
    }

    // MARK: Sentences, by script

    func testSentencesEndAtEachScriptsMarks() {
        func head(_ text: String) -> String? { Transcriber.sentenceEnd(in: text).map { String(text[...$0]) } }
        XCTAssertEqual(head("मेरे ख़याल से हाँ। आइसलैंड के एक प्रयोग में"), "मेरे ख़याल से हाँ।", "the danda of Hindi, Marathi, Nepali, Bengali and Punjabi")
        XCTAssertEqual(head("আমার মনে হয় হ্যাঁ। আইসল্যান্ডের একটি পরীক্ষায়"), "আমার মনে হয় হ্যাঁ।")
        XCTAssertEqual(head("میرے خیال میں ہاں۔ آئس لینڈ کے ایک تجربے میں"), "میرے خیال میں ہاں۔", "the Urdu full stop")
        XCTAssertEqual(head("کیا کمپنیوں کو اسے اپنانا چاہیے؟ میرے خیال میں"), "کیا کمپنیوں کو اسے اپنانا چاہیے؟", "the Urdu question mark")
        XCTAssertEqual(head("企業は導入すべきでしょうか。私は賛成です"), "企業は導入すべきでしょうか。")
        XCTAssertEqual(head("기업들이 도입해야 할까요? 저는 찬성합니다"), "기업들이 도입해야 할까요?")
        XCTAssertEqual(head("저는 찬성합니다. 아이슬란드의 실험에서는"), "저는 찬성합니다.")
        XCTAssertEqual(head("நான் ஆதரிக்கிறேன். ஐஸ்லாந்து சிறிய நாடு"), "நான் ஆதரிக்கிறேன்.")
        XCTAssertEqual(head("¿Deberían adoptarla las empresas? Creo que sí"), "¿Deberían adoptarla las empresas?")
        XCTAssertEqual(head("Ich bin dafür. In Island haben etwa 2500 Beschäftigte"), "Ich bin dafür.")
        XCTAssertNil(head("Das sind etwa 2,5 Prozent und dann stieg es"), "a decimal comma ends nothing")
        XCTAssertNil(head("लगभग 2.5 प्रतिशत और फिर बढ़ गया"), "nor a decimal point between digits")
        XCTAssertNil(head("میرے خیال میں، ہاں"), "nor the Urdu comma")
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

    func testAQuoteIsFoundInEveryScript() {
        let hindi = lines([("प्रिया", "लेकिन आइसलैंड छोटा देश है।"), ("राहुल", "मेरे पड़ोसी की कंपनी ने यह आज़माया और बंद हो गई, इसलिए यह कहीं नहीं चल सकता।")])
        XCTAssertEqual(found("मेरे पड़ोसी की कंपनी ने यह आज़माया और बंद हो गई इसलिए यह कहीं नहीं चल सकता", in: hindi), 2)
        XCTAssertEqual(found("“मेरे पड़ोसी की कंपनी ने यह आज़माया और बंद हो गई, इसलिए यह कहीं नहीं चल सकता।”", in: hindi), 2, "quote marks and the danda don't matter")
        XCTAssertNil(found("मेरे पड़ोसी की कंपनी ने यह आज़माया और बहुत सफल रही", in: hindi), "not what was said")

        let urdu = lines([("احمد", "میرے پڑوسی کی کمپنی نے یہ آزمایا اور بند ہو گئی، اس لیے یہ کہیں نہیں چل سکتا۔")])
        XCTAssertEqual(found("میرے پڑوسی کی کمپنی نے یہ آزمایا اور بند ہو گئی اس لیے یہ کہیں نہیں چل سکتا", in: urdu), 1)
        XCTAssertNil(found("میرے پڑوسی کی کمپنی نے یہ آزمایا اور کامیاب رہی", in: urdu))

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

        let tamil = lines([("அருண்", "என் பக்கத்து நிறுவனம் இதை முயன்று மூடப்பட்டது, அதனால் இது எங்கும் வேலை செய்யாது.")])
        XCTAssertEqual(found("என் பக்கத்து நிறுவனம் இதை முயன்று மூடப்பட்டது அதனால் இது எங்கும் வேலை செய்யாது", in: tamil), 1)
    }

    // MARK: Transcripts and outlines

    func testSpeakersAreReadInScriptsWithoutCapitals() {
        let said = ReplayText.utterances("""
        राहुल: मेरे ख़याल से हाँ।
        민수: 저는 찬성합니다.
        احمد: میرے خیال میں ہاں۔
        健太：賛成です。
        அருண்: ஆம்.
        [ask] فاطمہ: پومودورو تکنیک کیا ہے؟
        Ana María: Creo que sí.
        aber: das stimmt nicht.
        """)
        XCTAssertEqual(said.map(\.speaker), ["राहुल", "민수", "احمد", "健太", "அருண்", "فاطمہ", "Ana María", nil])
        XCTAssertEqual(said.map(\.ask), [false, false, false, false, false, true, false, false])
        XCTAssertEqual(said[5].text, "پومودورو تکنیک کیا ہے؟")
        XCTAssertEqual(ReplayText.utterances("क्या यह सच है? हाँ: बिल्कुल।").map(\.speaker), [nil], "a sentence is not a speaker")
    }

    func testAnOutlinesQuestionIsFoundInEveryScript() {
        XCTAssertEqual(Outline.question(in: "پہلے قیمت کی بات۔ کیا کمپنیوں کو اسے اپنانا چاہیے؟ پھر تنخواہ۔"), "کیا کمپنیوں کو اسے اپنانا چاہیے؟")
        XCTAssertEqual(Outline.question(in: "पहले दाम। क्या कंपनियों को इसे अपनाना चाहिए? फिर तनख़्वाह।"), "क्या कंपनियों को इसे अपनाना चाहिए?")
        XCTAssertEqual(Outline.question(in: "まず価格。企業は導入すべきでしょうか？次に給料。"), "企業は導入すべきでしょうか？")
        XCTAssertEqual(Outline.question(in: "Erst der Preis. Sollten Firmen sie einführen? Dann das Gehalt."), "Sollten Firmen sie einführen?")
        XCTAssertEqual(Outline.question(in: "Primero el precio. ¿Deberían adoptarla las empresas? Luego el sueldo."), "¿Deberían adoptarla las empresas?")
    }

    // MARK: Earlier sessions of a project

    func testTheLanguageOfATypedQuestion() {
        let asked = [
            "Was haben wir über die Mietpreisbremse gesagt?": "de-DE", "¿Qué dijimos sobre el alquiler?": "es-ES",
            "Qu’avons-nous dit sur les loyers ?": "fr-FR", "Cosa abbiamo detto sugli affitti?": "it-IT",
            "O que dissemos sobre aluguel?": "pt-BR", "किराये पर हमने क्या कहा था?": "hi-IN", "भाड्याबद्दल आपण काय बोललो?": "mr-IN",
            "کرائے پر ہم نے کیا کہا تھا؟": "ur-IN", "家賃について何を話しましたか": "ja-JP", "Priya 가 뭐라고 했어?": "ko-KR",
            "ভাড়া নিয়ে আমরা কী বলেছিলাম?": "bn-IN", "வாடகை பற்றி என்ன சொன்னோம்?": "ta-IN", "房租管制我們聊過什麼": "zh-TW",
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
        XCTAssertEqual(detail(language("hi"), 1, podcast: true), "खोजे गए एकमात्र एपिसोड के विषयों और मुख्य बिंदुओं में यह नहीं है।")
        for l in SessionLanguage.all where l.wording != nil {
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
        XCTAssertEqual(Moment.name(title: "Episode 9: Rent", date: day, in: language("or")), "Ep 9", "no table: as English")
        XCTAssertEqual(language("fr").text(.andMore, "Ép. 2, Ép. 5", 3), "Ép. 2, Ép. 5 et 3 autres")
        var reminder = Card(id: "c", createdAt: day, origin: .proactive, kind: .answer, about: "", headline: "h", detail: "", verdict: .na, confidence: .high, sources: [])
        reminder.moments = []
        XCTAssertEqual(["de", "ko", "ur"].map { reminder.kicker(in: language($0)) }, ["Von früher", "이전 대화에서", "پہلے کی بات"])
    }
}
