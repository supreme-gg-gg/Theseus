import AVFoundation
import Foundation
import XCTest
@testable import Theseus

/// The rules that count, cut and match text in any language, and that English text comes out of them as it always did.
final class LanguageTests: XCTestCase {
    private static let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private func sample(_ name: String) throws -> [String] {
        try String(contentsOf: Self.repo.appendingPathComponent("samples/\(name)"), encoding: .utf8)
            .split(whereSeparator: \.isNewline).map(String.init)
    }

    // MARK: English stays as it was

    /// The rule every word limit used before languages: pieces between spaces.
    private func oldWordCount(_ s: String) -> Int { s.split(whereSeparator: { $0.isWhitespace }).count }

    /// The sentence rule before languages, word for word.
    private func oldSentenceEnd(in text: String) -> String.Index? {
        text.indices.last { i in
            guard ".?!".contains(text[i]) else { return false }
            let before = text[..<i], after = text[text.index(after: i)...]
            if let next = after.first, !next.isWhitespace, !"\"'”’)".contains(next) { return false }
            guard text[i] == "." else { return true }
            if after.isEmpty, before.last?.isNumber == true { return false }
            if let letter = before.last, letter.isUppercase, letter != "I", before.dropLast().last?.isLetter != true { return false }
            return true
        }
    }

    /// `THESEUS_ENGLISH_SAMPLES=<folder>` adds every .txt in it (the long transcripts in samples/external, say).
    func testEnglishWordsAndSentencesAreCountedAsBefore() throws {
        var lines = 0
        var texts = try ["sample-discussion.txt", "reasoning-test.txt", "edit-test.txt"].map(sample)
        if let extra = ProcessInfo.processInfo.environment["THESEUS_ENGLISH_SAMPLES"] {
            let folder = URL(fileURLWithPath: extra)
            for name in try FileManager.default.contentsOfDirectory(atPath: extra) where name.hasSuffix(".txt") {
                texts.append(try String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8).split(whereSeparator: \.isNewline).map(String.init))
            }
        }
        for text in texts {
            for line in text {
                lines += 1
                XCTAssertEqual(line.wordCount, oldWordCount(line), line)
                // Every place a growing line could be cut: after each word.
                let words = line.split(separator: " ")
                for n in 1...max(1, words.count) {
                    let said = words.prefix(n).joined(separator: " ")
                    XCTAssertEqual(Transcriber.sentenceEnd(in: said), oldSentenceEnd(in: said), said)
                }
                XCTAssertEqual(Words.tidy(line), line)
                let pieces = line.split(separator: " ").map(String.init)
                XCTAssertEqual(Words.split(pieces), pieces)
            }
        }
        XCTAssertGreaterThan(lines, 60)
        print("English lines counted and cut as before: \(lines)")
        XCTAssertEqual("It's U.S.-made, e.g. 9/11 and state-of-the-art".wordCount, 6)
        XCTAssertEqual(Words.join("Rents went up.", "Then they fell."), "Rents went up. Then they fell.")
        XCTAssertEqual(Words.firstWords("one two three four", 3), "one two three")
        XCTAssertNil(Words.firstWords("one two three", 3))
        // The one rule made for another recognizer's habits is off in English.
        XCTAssertFalse(SessionLanguage.english.cutsLongResults)
        XCTAssertTrue(SessionLanguage.chinese.cutsLongResults)
    }

    func testEnglishPromptsAreSentUnchanged() {
        XCTAssertEqual(Prompts.inLanguage("Be brief.", .english), "Be brief.")
        XCTAssertEqual(Prompts.inLanguage("Be brief.", .english, notes: true), "Be brief.")
        let zh = Prompts.inLanguage("Be brief.", .chinese)
        XCTAssertTrue(zh.hasPrefix("Be brief."))
        XCTAssertTrue(zh.contains("Simplified Chinese"))
        XCTAssertTrue(zh.contains("spelled by its sound"), "English terms inside Chinese speech arrive garbled")
        XCTAssertFalse(zh.contains("arithmetic"))
        XCTAssertTrue(Prompts.inLanguage("Be brief.", .chinese, notes: true).contains("never use kind \"arithmetic\""))
    }

    // MARK: Writing without spaces

    func testChineseIsCountedInWordsNotCharactersOrLines() {
        let line = "不过就算按中国现在的电力结构算，电动车整个生命周期的碳排放也比燃油车低。"
        XCTAssertEqual(oldWordCount(line), 1, "why the old rule could not stay")
        XCTAssertTrue((15...26).contains(line.wordCount), "\(line.wordCount) words")
        XCTAssertEqual("好。".wordCount, 1)
        XCTAssertEqual("。".wordCount, 1, "a piece is never less than one word")
        XCTAssertEqual("iPhone 在中国卖得很好".wordCount, 1 + "在中国卖得很好".wordCount)
        // Spoken Mandarin runs at about the same number of words a minute as English, so the limits in words carry over.
        let minute = String(repeating: "我觉得电动车比燃油车更环保，因为它开起来没有尾气。", count: 12)   // about a minute of talk
        XCTAssertTrue((110...220).contains(minute.wordCount), "\(minute.wordCount) words")
    }

    /// English terms dropped into Chinese speech: one sentence in two scripts.
    func testASentenceInTwoScriptsIsCountedAndMatched() {
        let line = "我们公司现在用Kubernetes部署模型服务，第一个token大概300毫秒就出来了。"
        let words = Words.tokens(line)
        XCTAssertTrue(words.contains("Kubernetes"), "\(words)")
        XCTAssertTrue(words.contains("token"))
        XCTAssertTrue((12...22).contains(line.wordCount), "\(line.wordCount) words")
        XCTAssertEqual("做 AI 应用要用好 prompt engineering".wordCount, 1 + 1 + "应用要用好".wordCount + 2)
        XCTAssertEqual(ReasoningRules.words("用Kubernetes部署，300毫秒"), ["用", "kubernetes", "部", "署", "300", "毫", "秒"])
        XCTAssertEqual(Words.tidy("怎么用好 prompt和 breck。光靠 prom engineering效果不稳定"), "怎么用好prompt和breck。光靠prom engineering效果不稳定")
        XCTAssertEqual(Words.join("我们用", "Kubernetes 部署"), "我们用Kubernetes 部署")
        XCTAssertEqual(Words.join("we use", "Kubernetes"), "we use Kubernetes")
        let talk = lines([("老陈", "很多场景还是得做fine tuning，光靠prompt engineering效果不稳定，所以RAG根本没用。")])
        func found(_ quote: String) -> Bool {
            if case .note = ReasoningRules.note(from: dto(quote), lines: talk, existing: [], at: Date()) { return true }
            return false
        }
        XCTAssertTrue(found("光靠 Prompt Engineering 效果不稳定，所以 RAG 根本没用"), "spaces and capitals around the English don't matter")
        XCTAssertFalse(found("光靠 fine tuning 效果不稳定"), "another term is another quote")
        XCTAssertFalse(found("prompt engineering"), "two words are too short to mean anything")
    }

    func testLengthsAreMeasuredInColumns() {
        XCTAssertEqual("rent".columns, 4)
        XCTAssertEqual("房价".columns, 4)
        XCTAssertTrue("房价".isLabel)
        XCTAssertFalse("ok".isLabel)
        XCTAssertFalse("价".isLabel)
        XCTAssertTrue(ArgumentMap.validQuestion("房价会跌吗？"))
        XCTAssertTrue(ArgumentMap.validQuestion("Should cities ban cars?"))
        XCTAssertFalse(ArgumentMap.validQuestion("Why?"))
        XCTAssertEqual(String(Words.fitting("电动车到底是不是比燃油车更环保", columns: 10)), "电动车到底")
        XCTAssertEqual(String(Words.fitting("Should cities ban cars", columns: 16)), "Should cities")
    }

    func testJoiningAddsNoSpaceInChinese() {
        XCTAssertEqual(Words.join("电动车更环保。", "我同意。"), "电动车更环保。我同意。")
        XCTAssertEqual(Words.join("渗透率已经到", "14%了"), "渗透率已经到14%了")
        XCTAssertEqual(Words.join(["", "好", "", "的"]), "好的")
        XCTAssertEqual(Words.join("", "Hello"), "Hello")
    }

    func testRecognizerSpacingIsTidied() {
        XCTAssertEqual(Words.tidy("国内卖得很好 ，2024年中国新能源车的渗透率已经到 14%了 ，"), "国内卖得很好，2024年中国新能源车的渗透率已经到14%了，")
        XCTAssertEqual(Words.tidy("我用 iPhone 15 Pro 拍的"), "我用iPhone 15 Pro拍的")
        XCTAssertEqual(Words.tidy(" Okay, so today's question"), " Okay, so today's question")
    }

    func testSentencesEndAtChineseMarksToo() {
        func head(_ text: String) -> String? { Transcriber.sentenceEnd(in: text).map { String(text[...$0]) } }
        XCTAssertEqual(head("出厂的时候确实高。但是开个两三年就追回来了"), "出厂的时候确实高。")
        XCTAssertEqual(head("电是从哪儿来的呢？中国的电大部分还是烧煤"), "电是从哪儿来的呢？")
        XCTAssertEqual(head("太夸张了！不过冬天掉个两三成是有的"), "太夸张了！")
        XCTAssertEqual(head("大概是2.5%左右。然后就涨了"), "大概是2.5%左右。")
        XCTAssertNil(head("大概是2.5%左右，然后就涨了"), "a comma or a decimal point ends nothing")
        XCTAssertEqual(head("这是真的吗?我不知道"), "这是真的吗?", "a half-width mark with no space after it, as Chinese is typed")
    }

    // MARK: Long results (the Chinese recognizer hands over 15 to 20 seconds at once)

    /// One run for each character, as the recognizer gives Chinese: each lasts `rate` s, and `|n|` is a pause of n s
    /// before the next one (the recognizer counts a pause into the character after it).
    private func heard(_ script: String, from start: Double = 0, rate: Double = 0.2) -> AttributedString {
        var out = AttributedString(), at = start, pause = 0.0
        var parts = script.split(separator: "|", omittingEmptySubsequences: false).makeIterator()
        var text = true
        while let part = parts.next() {
            if text {
                for c in part {
                    var a = AttributedString(String(c))
                    let took = c.isLetter || c.isNumber ? rate + pause : 0   // a comma takes no time of its own
                    a.audioTimeRange = CMTimeRange(start: CMTime(seconds: at, preferredTimescale: 600),
                                                   duration: CMTime(seconds: took, preferredTimescale: 600))
                    at += took
                    if took > 0 { pause = 0 }
                    out.append(a)
                }
            } else {
                pause = Double(part) ?? 0
            }
            text.toggle()
        }
        return out
    }

    @MainActor func testAFileWithoutSoundIsSaidToBeEmpty() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("empty.wav")
        _ = try AVAudioFile(forWriting: url, settings: AVAudioFormat(standardFormatWithSampleRate: 16000, channels: 1)!.settings)
        XCTAssertThrowsError(try ImportRunner(audio: url, dir: dir.appendingPathComponent("s"), date: nil, language: .english)) {
            XCTAssertEqual($0.localizedDescription, "This recording can't be read: There is no sound in it.")
        }
    }

    /// A recording's words are put with voices one by one, so a Chinese sentence can't be one long word there.
    func testARecordingsLongResultIsCutIntoTimedWords() {
        let text = heard("。可是电是从哪儿来的呢|0.3|中国的电大部分还是烧煤发出来的|0.7|这个我承认 ，现在大概还有六成")
        let long = Recording.phrases(of: text, from: 0, to: 12, .chinese)
        XCTAssertEqual(long.map { Words.join($0.map(\.text)) }, Transcriber.cutAtPauses(text).map(\.text), "the same phrases as live")
        XCTAssertEqual(long[0].count, 10, "a word for each time the recognizer gave")
        for (words, live) in zip(long, Transcriber.cutAtPauses(text)) {
            XCTAssertEqual(words[0].start, live.start, accuracy: 0.01, "without the pause before it")
            XCTAssertEqual(words.last!.end, live.end, accuracy: 0.01)
        }
        XCTAssertEqual(Recording.phrases(of: text, from: 0, to: 9, .chinese).count, 1, "a short result stays whole")
        // Two voices in one stretch: the line is cut between words, and joined without spaces.
        var voices = Voices(), cutter = LineCutter()
        for i in 0..<130 { for v in 0..<Voices.count { voices.odds.append(v == (Double(i) * Voices.frame < long[2][0].start - 0.2 ? 0 : 1) ? 0.95 : 0.03) } }
        let lines = long.flatMap { cutter.add($0, voices) } + cutter.finish()
        XCTAssertEqual(lines.map { "\($0.speaker!): \($0.text)" },
                       ["Speaker 1: 可是电是从哪儿来的呢中国的电大部分还是烧煤发出来的", "Speaker 2: 这个我承认，现在大概还有六成"])
        // English is read as it always was.
        XCTAssertEqual(Recording.phrases(of: AttributedString("So it is"), from: 0, to: 12, .english), [Transcriber.words(of: AttributedString("So it is"), from: 0, to: 12)])
    }

    func testALongResultIsCutAtItsPauses() {
        let phrases = Transcriber.cutAtPauses(heard("。可是电是从哪儿来的呢|0.3|中国的电大部分还是烧煤发出来的|0.7|这个我承认 ，现在大概还有六成"))
        XCTAssertEqual(phrases.map(\.text), ["可是电是从哪儿来的呢", "中国的电大部分还是烧煤发出来的", "这个我承认，现在大概还有六成"])
        XCTAssertEqual(phrases[1].start, 2.3, accuracy: 0.05, "its own words, after the pause")
        XCTAssertEqual(phrases[0].end, 2.0, accuracy: 0.05)
        XCTAssertEqual(Transcriber.cutAtPauses(heard("一口气说完没有停顿")).map(\.text), ["一口气说完没有停顿"])
        // A mark that took time was a pause, and stays with the words before it.
        var marked = heard("搬到了电厂")
        var stop = AttributedString("。")
        stop.audioTimeRange = CMTimeRange(start: CMTime(seconds: 1.0, preferredTimescale: 600), duration: CMTime(seconds: 0.6, preferredTimescale: 600))
        marked.append(stop)
        marked.append(heard("这个我承认", from: 1.6))
        XCTAssertEqual(Transcriber.cutAtPauses(marked).map(\.text), ["搬到了电厂。", "这个我承认"])
    }

    func testAResultsOpeningFullStopIsNotTheStartOfALine() {
        // Live, French, German and Spanish results open with the full stop of the result before.
        XCTAssertEqual(Transcriber.openingMarks(of: ". uns einig, dass ein Versuch sinnvoll ist.").marks, ".")
        XCTAssertEqual(Transcriber.openingMarks(of: ". uns einig, dass ein Versuch sinnvoll ist.").rest, "uns einig, dass ein Versuch sinnvoll ist.")
        XCTAssertEqual(Transcriber.openingMarks(of: " . Nous divergeons seulement sur le maintien du salaire.").rest, "Nous divergeons seulement sur le maintien du salaire.")
        XCTAssertEqual(Transcriber.openingMarks(of: "。可是电是从哪儿来的呢").rest, "可是电是从哪儿来的呢")
        XCTAssertEqual(Transcriber.openingMarks(of: ".").rest, "")
        // Text that opens with a word, or with a mark its language opens a sentence with, comes back as it was.
        for text in [" Dann sind wir uns einig.", "¿Quién paga si bajan las horas?", "¡Claro que sí!", "« Oui », dit-elle.", "„Ja“, sagte sie.", "「はい」と言った。", "2.5 Prozent", ""] {
            XCTAssertEqual(Transcriber.openingMarks(of: text).marks, "", text)
            XCTAssertEqual(Transcriber.openingMarks(of: text).rest, text, text)
        }
    }

    func testPhrasesBecomeOneLineForEachSpeakersTurn() {
        func phrase(_ t: String, _ a: Double, _ b: Double) -> TimedUtterance { TimedUtterance(text: t, start: a, end: b) }
        let phrases = [phrase("电池用不了几年", 0, 2), phrase("我邻居的三年就坏了", 2.5, 5), phrase("那是个别情况吧", 6, 8),
                       phrase("嗯", 8.2, 8.4), phrase("现在质保都是八年", 9, 11), phrase("再说续航", 12, 13)]
        let who: (Double, Double) -> String? = { a, _ in a == 8.2 ? nil : a < 5.5 || a >= 12 ? "Speaker 2" : "Speaker 1" }
        let lines = Transcriber.turns(phrases, maxWords: 60, who: who)
        XCTAssertEqual(lines.map(\.text), ["电池用不了几年我邻居的三年就坏了", "那是个别情况吧嗯现在质保都是八年", "再说续航"])
        XCTAssertEqual(lines[1].start, 6)
        XCTAssertEqual(lines[1].end, 11)
        // Speakers not told apart: one line, until it runs long.
        XCTAssertEqual(Transcriber.turns(phrases, maxWords: 60) { _, _ in nil }.count, 1)
        XCTAssertGreaterThan(Transcriber.turns(phrases, maxWords: 8) { _, _ in nil }.count, 2)
    }

    // MARK: Quotes in reasoning notes

    private func lines(_ said: [(String?, String)]) -> [TranscriptLine] {
        said.enumerated().map { TranscriptLine(n: $0.offset + 1, at: Date(), text: $0.element.1, source: .replay, speaker: $0.element.0) }
    }

    private func dto(_ quote: String, kind: String = "fallacy") -> ReasoningNoteDTO {
        ReasoningNoteDTO(show: true, kind: kind, fallacy: kind == "fallacy" ? "以偏概全" : "", headline: "从一个例子推到全部",
                         detail: "一辆车的情况说明不了所有电动车。", quote: quote, line: 0, other_quote: "", other_line: 0,
                         hinges_on_misheard_word: false, confidence: "high", map_node_id: "")
    }

    func testAChineseQuoteIsFoundWhateverItsPunctuationOrScript() {
        let talk = lines([("老陈", "还有电池寿命的问题。我邻居的电动车才开了三年，电池就不行了，所以电动车的电池根本用不了几年。"),
                          ("小林", "那是个别情况吧。")])
        func line(_ quote: String) -> Int? {
            if case .note(let n) = ReasoningRules.note(from: dto(quote), lines: talk, existing: [], at: Date()) { return n.line }
            return nil
        }
        XCTAssertEqual(line("我邻居的电动车才开了三年，电池就不行了"), 1)
        XCTAssertEqual(line("「我邻居的电动车才开了三年,电池就不行了」"), 1, "other quote marks and a half-width comma")
        XCTAssertEqual(line("我鄰居的電動車才開了三年，電池就不行了"), 1, "the model wrote it in Traditional characters")
        XCTAssertEqual(line("电池就不行了 所以电动车的电池根本用不了几年"), 1)
        XCTAssertNil(line("我邻居的电动车开了十年，电池还很好"), "not what was said")
        XCTAssertNil(line("电池"), "too short to mean anything")
        XCTAssertNil(line("电池就不行了那是个别情况吧"), "not across two speakers")
    }

    func testNumbersThatDontAddUpAreOnlyCheckedWhereTested() {
        let talk = lines([("A", "We sold 40 in May and 50 in June, so that's 100 in all.")])
        var d = dto("We sold 40 in May and 50 in June, so that's 100 in all", kind: "arithmetic")
        d.headline = "40 and 50 make 90, not 100"
        if case .note = ReasoningRules.note(from: d, lines: talk, existing: [], sums: false, at: Date()) { XCTFail("shown with sums off") }
        XCTAssertTrue(SessionLanguage.english.sumNotes)
        XCTAssertFalse(SessionLanguage.chinese.sumNotes)
    }

    // MARK: Transcripts and outlines

    func testAChineseTranscriptHasSpeakersAndAskedQuestions() throws {
        let said = ReplayText.utterances("小林：电动车更环保。\n老陈: 可是电是从哪儿来的呢？\n[ask] 小林：挪威的电动车占多少？\n我觉得有三点要说清楚：第一是价格。\n老陈：好。")
        XCTAssertEqual(said.map(\.speaker), ["小林", "老陈", "小林", nil, "老陈"])
        XCTAssertEqual(said.map(\.ask), [false, false, true, false, false])
        XCTAssertEqual(said[2].text, "挪威的电动车占多少？")
        XCTAssertEqual(said[3].text, "我觉得有三点要说清楚：第一是价格。", "a sentence with a colon is not a speaker")
        // The sample in the repo: every line has a speaker, two are asked.
        let sample = ReplayText.utterances(try sample("sample-discussion-zh.txt").joined(separator: "\n"))
        XCTAssertEqual(Set(sample.compactMap(\.speaker)), ["小林", "老陈"])
        XCTAssertEqual(sample.filter(\.ask).count, 2)
        XCTAssertFalse(sample.contains { $0.speaker == nil })
        // English transcripts read as before.
        let english = ReplayText.utterances("Ben Shapiro: Rents doubled.\nDestiny: Did they?\nBen Shapiro: Yes. Look: it's in the report.")
        XCTAssertEqual(english.map(\.speaker), ["Ben Shapiro", "Destiny", "Ben Shapiro"])
        XCTAssertEqual(english.map(\.ask), [false, false, false])
    }

    func testAChineseOutlineGivesTopics() {
        let outline = "1、电动车到底是不是更环保？\n2．电池回收\n- 续航\n价"
        XCTAssertEqual(Outline.lines(outline).prefix(2), ["电动车到底是不是更环保？", "电池回收"])
        XCTAssertEqual(Outline.topics(outline), ["电动车到底是不是更环保？", "电池回收", "续航"], "one character is no topic")
        XCTAssertEqual(Outline.question(in: "主要问题：电从哪儿来？"), "电从哪儿来？")
        XCTAssertEqual(Outline.question(in: "先聊价格。电动车比燃油车贵吗？然后聊续航。"), "电动车比燃油车贵吗？")
        XCTAssertEqual(Outline.question(in: "Main question: should cities ban cars?"), "Should cities ban cars?")
    }

    // MARK: The language of a session

    func testOnlyTestedLanguagesAndEnglishWhenUnknown() {
        XCTAssertEqual(SessionLanguage.saved(nil), .english)
        XCTAssertEqual(SessionLanguage.saved("zh-Hans"), .chinese)
        XCTAssertEqual(SessionLanguage.saved("tlh"), .english, "a language this version doesn't know")
        for name in ["zh", "zh-Hans", "zh-CN", "chinese", "Chinese"] { XCTAssertEqual(SessionLanguage.matching(name), .chinese, name) }
        XCTAssertEqual(SessionLanguage.matching("en"), .english)
        XCTAssertNil(SessionLanguage.matching("tlh"))
        XCTAssertEqual(Set(SessionLanguage.tested.map(\.id)).count, SessionLanguage.tested.count)
        XCTAssertEqual(SessionLanguage.tested.filter { $0.writtenAs == nil }, [.english], "only English goes without the language line")
    }

    func testAnEnglishSessionIsSavedAsBefore() throws {
        let meta = SessionMeta(id: "s", title: "t", createdAt: Date(timeIntervalSince1970: 0), outline: "", proactivity: .balanced)
        let json = String(decoding: try JSONEncoder().encode(meta), as: UTF8.self)
        XCTAssertFalse(json.contains("language"))
        let old = try JSONDecoder().decode(SessionMeta.self, from: Data(json.utf8))
        XCTAssertNil(old.language)
    }
}

/// A session in Chinese: what the engine does differently, with a stand-in for the Claude API.
final class ChineseSessionTests: SessionTestCase {
    private func system(_ call: StandInClaude.Call) -> String? {
        zip(claude.calls, claude.bodies).first { $0.0 == call }
            .flatMap { (($0.1["system"] as? [[String: Any]])?.first)?["text"] as? String }
    }

    private func chinese() -> Session {
        let s = Session.create(title: "t", dir: dir, clock: clock, config: EngineConfig(profile: .mac, splitMap: false),
                               tickInterval: nil, language: .chinese)
        s.disableMap = true
        return s
    }

    func testTheLanguageIsSavedAndFixedOnceSomethingIsSaid() throws {
        let s = chinese()
        XCTAssertEqual(s.language, .chinese)
        s.setLanguage(.english)
        XCTAssertEqual(s.language, .english, "nothing said yet")
        s.setLanguage(.chinese)
        s.addUtterance("电动车更环保。", source: .replay)
        s.setLanguage(.english)
        XCTAssertEqual(s.language, .chinese)
        let reopened = try XCTUnwrap(Session.open(dir: dir, tickInterval: nil))
        XCTAssertEqual(reopened.language, .chinese)
        XCTAssertNil(session().meta.language, "an English session has no language field")
    }

    func testOneSessionInAnotherLanguageLeavesTheDefaultAlone() throws {
        let before = UserDefaults.standard.string(forKey: SessionLanguage.defaultsKey)
        let s = session()
        s.setLanguage(.chinese)
        XCTAssertEqual(UserDefaults.standard.string(forKey: SessionLanguage.defaultsKey), before)
        XCTAssertEqual(try XCTUnwrap(Session.open(dir: s.dir, tickInterval: nil)).language, .chinese, "saved before anything was said")
    }

    func testASessionThatHasNotStartedFollowsTheDefaultUnlessItWasGivenItsOwnLanguage() {
        let french = SessionLanguage.saved("fr-FR")
        let s = session()
        s.defaultLanguageChanged(from: .english, to: french)
        XCTAssertEqual(s.language, french)
        s.setLanguage(.chinese)
        s.defaultLanguageChanged(from: french, to: .english)
        XCTAssertEqual(s.language, .chinese, "chosen for this session")
        s.addUtterance("电动车更环保。", source: .replay)
        s.defaultLanguageChanged(from: .chinese, to: .english)
        XCTAssertEqual(s.language, .chinese, "already started")
    }

    func testARecordingKeepsTheLanguageItWasImportedIn() {
        let s = chinese()
        s.meta.importedFrom = "talk.m4a"
        s.setLanguage(.english)
        s.defaultLanguageChanged(from: .chinese, to: .english)
        XCTAssertEqual(s.language, .chinese)
    }

    func testChineseTalkReachesTheLookForClaimsAndSaysItsLanguage() async {
        claude.reply[.triage] = { _ in StandInClaude.json(#"{"check": false, "claim": "", "label": "", "priority": "normal"}"#) }
        let s = chinese()
        // Two lines with no spaces in them: by the old count, two words, and never enough for a look.
        clock.set(clock.now().addingTimeInterval(40))
        s.addUtterance("不过就算按中国现在的电力结构算，电动车整个生命周期的碳排放也比燃油车低，我记得好像低百分之三四十。", source: .replay)
        s.addUtterance("我有点怀疑。造电池本身就要排很多碳，一辆电动车出厂的时候，碳排放比燃油车高得多。", source: .replay)
        s.tick()
        await settle(s)
        XCTAssertEqual(claude.count(.triage), 1)
        XCTAssertEqual(system(.triage)?.contains("held in Simplified Chinese"), true)
    }

    func testEnglishTalkSaysNothingAboutLanguage() async {
        claude.reply[.triage] = { _ in StandInClaude.json(#"{"check": false, "claim": "", "label": "", "priority": "normal"}"#) }
        let s = session()
        await talk(s)
        XCTAssertEqual(claude.count(.triage), 1)
        XCTAssertEqual(system(.triage)?.contains("Language:"), false)
    }

    func testHeyTheseusIsOnlyHeardInEnglish() async {
        claude.reply[.ask] = { _ in StandInClaude.card("Six") }
        let s = chinese()
        s.addUtterance("Hey Theseus, how many bridges cross the Danube?", source: .mic)
        await settle(s)
        XCTAssertEqual(claude.count(.ask), 0)
        XCTAssertEqual(s.lines.last?.ask, false)
        // The Ask button works in every language.
        s.addUtterance("挪威2024年的新车销量里，纯电动车占多少？", source: .replay, forceAsk: true)
        await settle(s)
        XCTAssertEqual(claude.count(.ask), 1)
        XCTAssertEqual(system(.ask)?.contains("held in Simplified Chinese"), true)
    }
}
