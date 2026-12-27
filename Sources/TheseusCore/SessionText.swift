import Foundation

// The fixed wording Theseus puts on a session's content: a card's kind and verdict, the tags on the map, the headings
// of the recap. It is shown in the session's language (`SessionLanguage`), not the system's, so a Chinese session reads
// in Chinese from top to bottom. The app around it (menus, toolbars, Settings, the status line, how-to hints) stays in
// English.
//
// Only what people see is translated. What is saved and what the models are told stay as they are: a card's `kind` is
// still "fact_check", the map's root is still labelled "Discussion", and `SessionLanguage.shown` swaps the words in
// when they are drawn. So a session reads the same to the engine whatever its language.
//
// To add a language, add its table to `wording` below (the newer tables are in the Wording files beside this one).
// A string a table leaves out is shown in English. `testEveryTableHasEveryString` lists what a table is missing.

/// One piece of fixed wording. `english` is what it says; `wording` has the other languages.
/// `%d` and `%@` are filled in by `SessionLanguage.text(_:_:)`.
enum SessionText: CaseIterable {
    // A card's header: its kind, or "You asked", then its verdict.
    case factCheck, data, research, news, definition, answer, youAsked
    case supported, disputed, mixed, unclear
    // Inside a card.
    case couldntVerify, noWebSearch, re, source, sources, sourcesHeading, confidence, high, medium, low, time
    // A card on its way, and the notification for one that couldn't be verified.
    case answering, researching, unverifiedCard
    // The card Theseus writes itself when a question got no answer (`Session.noAnswerCard`).
    case noReliableAnswer, couldntFinish, searchedNoAnswer, foundNoAnswer, cantReachClaude, keyNotAccepted, declined, askAgain
    // Cards that rest on earlier sessions of a project, and the answer when they have nothing on it.
    case fromEarlier, earlierSessions, episodeNumber
    case notInEpisodes, notInConversations, notFoundUnread, notAmongTopics, oneEpisode, severalEpisodes, oneConversation, severalConversations
    case couldBeMissed, partUnread, andMore
    // A topic of the map that other sessions of the project discuss too.
    case alsoIn, listComma
    // What a session came back to from the project's earlier ones, in its recap.
    case connectionsEpisodes, connectionsConversations, thisEpisode, thisConversation, inOneTheme, inThemes
    case sameSubject, samePoint, otherSide, picksUp, changeOfMind, changeOfMindAsk, lookingForConnections, notComparedYet
    // Claims worth checking, under the cards.
    case worthChecking, notCheckedYet, checking, checkedNoAnswer, checkedIn, checkedOn, check, checkNamed, checkAgain, checkAgainNamed, showAll, showFewer, toCheck
    // Reasoning notes.
    case reasoning, doesntFollow, unstatedAssumption, conflictsWithEarlier, numbersDontAddUp, earlier, now, reasoningNote
    // Where a claim or topic stands: the map's tags, the topic list and the recap.
    case agreed, contested, unresolved, notExplored, discussingNow, notDiscussedYet, offTrack, tangent
    case forSide, against, openQuestion, notRaisedYet, gap, gaps
    // Labels the engine gives map nodes itself, and the speaker label from speaker detection.
    case discussion, earlierTopics, speaker
    // The map's badges and the panel for one node.
    case cardAboutThis, claimNotChecked, supportedByEvidence, disputedByEvidence, mixedEvidence
    case firstSaid, pointFoldedIn, pointsFoldedIn, checkThisClaim, checkThisClaimQuestion
    // The iPhone's topic list.
    case currentTopic, cards, earlierTopicsHeading, points, noPointsYet, evidence, question, point, discussed
    case showAllPoints, showAllPointsCount, waitingForTalk, findingTopic, noCardsInChat, noMap, tooShortToMap
    // The recap.
    case minutes, topic, topics, checkedCount, aboutCost, pointUnsettled, pointsUnsettled, questionUnexplored, questionsUnexplored
    case worthPickingUp, plannedNotDiscussed, checkedDuringTalk, reasoningToRevisit, notExploredItem, fromLine
    case nothingMapped, noTopicsMapped
    // The recap as Markdown.
    case centralQuestion, topicsHeading, tangentLower, offTrackLower, plannedNotDiscussedLower, checkedHeading, sourceLink
    case verdictSupported, verdictDisputed, verdictMixed, verdictUnclear, verdictNone
    // Punctuation between pieces: "Ben, earlier: “…”", "Agreed: one; two", " (tangent)", "“…”. Then the detail."
    case comma, colon, semicolon, inBrackets, afterQuote
    // Something that was said, in the quotation marks of the language: “…”, „…“, « … », 「…」.
    case quoted

    var english: String {
        switch self {
        case .factCheck: "Fact check"
        case .data: "Data"
        case .research: "Research"
        case .news: "News"
        case .definition: "Definition"
        case .answer: "Answer"
        case .youAsked: "You asked"
        case .supported: "Supported"
        case .disputed: "Disputed"
        case .mixed: "Mixed"
        case .unclear: "Unclear"

        case .couldntVerify: "Couldn't verify: treat with care"
        case .noWebSearch: "Answered without a web search"
        case .re: "Re: “%@”"
        case .source: "%d source"
        case .sources: "%d sources"
        case .sourcesHeading: "Sources"
        case .confidence: "Confidence"
        case .high: "High"
        case .medium: "Medium"
        case .low: "Low"
        case .time: "Time"

        case .answering: "Answering"
        case .researching: "Researching"
        case .unverifiedCard: "Unverified: %@"

        case .noReliableAnswer: "No reliable answer found"
        case .couldntFinish: "Couldn't finish this one"
        case .searchedNoAnswer: "Theseus searched but couldn't find a trustworthy answer."
        case .foundNoAnswer: "Theseus couldn't find a trustworthy answer."
        case .cantReachClaude: "Theseus couldn't reach Claude. Check the connection, then ask again."
        case .keyNotAccepted: "Claude didn't accept the API key. Check it in Settings, then ask again."
        case .declined: "Claude declined to answer this question."
        case .askAgain: "Ask again."

        case .fromEarlier: "From earlier"
        case .earlierSessions: "Earlier Sessions"
        case .episodeNumber: "Ep %@"
        case .notInEpisodes: "Not found in earlier episodes"
        case .notInConversations: "Not found in earlier conversations"
        case .notFoundUnread: "Not found, but not everything could be read"
        case .notAmongTopics: "It isn't among the topics and main points of %@ searched."
        case .oneEpisode: "the one episode"
        case .severalEpisodes: "the %d episodes"
        case .oneConversation: "the one conversation"
        case .severalConversations: "the %d conversations"
        case .couldBeMissed: "A passing remark could be missed."
        case .partUnread: "Part of %@ couldn't be read, so it could be there."
        case .andMore: "%@ and %d more"
        case .alsoIn: "Also in %@"
        case .listComma: ", "

        case .connectionsEpisodes: "Connections to Earlier Episodes"
        case .connectionsConversations: "Connections to Earlier Conversations"
        case .thisEpisode: "This episode"
        case .thisConversation: "This conversation"
        case .inOneTheme: "Added to %d theme in %@"
        case .inThemes: "Added to %d themes in %@"
        case .sameSubject: "Same Subject"
        case .samePoint: "Same Point"
        case .otherSide: "Other Side"
        case .picksUp: "Picks Up"
        case .changeOfMind: "A Change of Mind"
        case .changeOfMindAsk: "A Change of Mind?"
        case .lookingForConnections: "Comparing this with the earlier ones…"
        case .notComparedYet: "Not compared with the earlier ones yet. Theseus tries again when you open the project."

        case .worthChecking: "Worth Checking"
        case .notCheckedYet: "Not checked yet"
        case .checking: "Checking…"
        case .checkedNoAnswer: "Checked, no clear answer"
        case .check: "Check"
        case .checkNamed: "Check: %@"
        case .checkedIn: "Checked in %@ · %@"
        case .checkedOn: "Checked on %@"
        case .checkAgain: "Check Again"
        case .checkAgainNamed: "Check again: %@"
        case .showAll: "Show All %d"
        case .showFewer: "Show Fewer"
        case .toCheck: "%d to Check"

        case .reasoning: "Reasoning"
        case .doesntFollow: "Doesn't follow"
        case .unstatedAssumption: "Unstated assumption"
        case .conflictsWithEarlier: "Conflicts with earlier"
        case .numbersDontAddUp: "Numbers don't add up"
        case .earlier: "Earlier"
        case .now: "Now"
        case .reasoningNote: "Reasoning note"

        case .agreed: "Agreed"
        case .contested: "Contested"
        case .unresolved: "Unresolved"
        case .notExplored: "Not explored"
        case .discussingNow: "Discussing now"
        case .notDiscussedYet: "Not discussed yet"
        case .offTrack: "Off track"
        case .tangent: "Tangent"
        case .forSide: "For"
        case .against: "Against"
        case .openQuestion: "Open question"
        case .notRaisedYet: "Not raised yet"
        case .gap: "%d gap"
        case .gaps: "%d gaps"

        case .discussion: "Discussion"
        case .earlierTopics: "Earlier topics"
        case .speaker: "Speaker %d"

        case .cardAboutThis: "There is a card about this"
        case .claimNotChecked: "Factual claim, not checked yet"
        case .supportedByEvidence: "Supported by evidence"
        case .disputedByEvidence: "Disputed by evidence"
        case .mixedEvidence: "Mixed evidence"
        case .firstSaid: "First said: “%@”"
        case .pointFoldedIn: "%d related point folded in"
        case .pointsFoldedIn: "%d related points folded in"
        case .checkThisClaim: "Check This Claim"
        case .checkThisClaimQuestion: "Check this claim: %@"

        case .currentTopic: "Now"
        case .cards: "Cards"
        case .earlierTopicsHeading: "Earlier Topics"
        case .points: "Points"
        case .noPointsYet: "No points yet."
        case .evidence: "Evidence"
        case .question: "Question"
        case .point: "Point"
        case .discussed: "Discussed"
        case .showAllPoints: "Show All Points"
        case .showAllPointsCount: "Show All %d Points"
        case .waitingForTalk: "Waiting for the conversation…"
        case .findingTopic: "Finding the topic…"
        case .noCardsInChat: "No cards in this chat."
        case .noMap: "No map"
        case .tooShortToMap: "This chat was too short to map."

        case .minutes: "%d min"
        case .topic: "%d topic"
        case .topics: "%d topics"
        case .checkedCount: "%d checked"
        case .aboutCost: "about $%.2f"
        case .pointUnsettled: "%d point is still unsettled"
        case .pointsUnsettled: "%d points are still unsettled"
        case .questionUnexplored: "%d question nobody explored"
        case .questionsUnexplored: "%d questions nobody explored"
        case .worthPickingUp: ": worth picking up next time."
        case .plannedNotDiscussed: "Planned but Not Discussed"
        case .checkedDuringTalk: "Checked During the Talk"
        case .reasoningToRevisit: "Reasoning to revisit"
        case .notExploredItem: "Not explored: %@"
        case .fromLine: "from L%d"
        case .nothingMapped: "Nothing was mapped in this session."
        case .noTopicsMapped: "No topics were mapped in this chat."

        case .centralQuestion: "Central question:"
        case .topicsHeading: "Topics"
        case .tangentLower: "tangent"
        case .offTrackLower: "off track"
        case .plannedNotDiscussedLower: "Planned but not discussed:"
        case .checkedHeading: "Checked"
        case .sourceLink: "source"
        case .verdictSupported: "supported"
        case .verdictDisputed: "disputed"
        case .verdictMixed: "mixed"
        case .verdictUnclear: "unclear"
        case .verdictNone: "n/a"

        case .comma: ", "
        case .colon: ": "
        case .semicolon: "; "
        case .inBrackets: " (%@)"
        case .afterQuote: ". "
        case .quoted: "“%@”"
        }
    }

    /// The other languages, by `SessionLanguage.id`. English is `english` above.
    static let wording: [String: [SessionText: String]] = [
        "zh-Hans": chinese, "fr-FR": french, "de-DE": german, "ja-JP": japanese, "ko-KR": korean, "es-ES": spanish,
    ]

    /// Simplified Chinese. Short, because most of these sit on one line of a card or a map node.
    private static let chinese: [SessionText: String] = [
        .factCheck: "事实核查", .data: "数据", .research: "研究", .news: "新闻", .definition: "定义", .answer: "回答",
        .youAsked: "你的提问",
        .supported: "证据支持", .disputed: "证据不符", .mixed: "证据不一", .unclear: "尚不明确",

        .couldntVerify: "未能核实，请谨慎参考",
        .noWebSearch: "未联网搜索，直接作答",
        .re: "关于“%@”",
        .source: "%d 个来源", .sources: "%d 个来源", .sourcesHeading: "来源",
        .confidence: "把握", .high: "高", .medium: "中", .low: "低", .time: "时间",

        .answering: "正在回答", .researching: "正在查资料", .unverifiedCard: "未核实：%@",

        .noReliableAnswer: "未找到可靠的答案",
        .couldntFinish: "这个问题没能答完",
        .searchedNoAnswer: "Theseus 搜索后仍未找到可信的答案。",
        .foundNoAnswer: "Theseus 未能找到可信的答案。",
        .cantReachClaude: "Theseus 无法连接 Claude。请检查网络后再问一次。",
        .keyNotAccepted: "Claude 未接受 API 密钥。请在设置（Settings）中检查后再问一次。",
        .declined: "Claude 拒绝回答这个问题。",
        .askAgain: "请再问一次。",

        .fromEarlier: "此前谈到", .earlierSessions: "以往的讨论", .episodeNumber: "第 %@ 集",
        .notInEpisodes: "往期节目中未找到", .notInConversations: "以往的对话中未找到",
        .notFoundUnread: "未找到，但有部分内容无法读取",
        .notAmongTopics: "已查看%@的话题和要点，没有找到。",
        .oneEpisode: "仅有的 1 期节目", .severalEpisodes: " %d 期节目", .oneConversation: "仅有的 1 次对话", .severalConversations: " %d 次对话",
        .couldBeMissed: "一带而过的内容可能会漏掉。",
        .partUnread: "%@有部分内容无法读取，也许就在其中。", .andMore: "%@等，另有 %d 次",
        .alsoIn: "%@也谈到", .listComma: "、",

        .connectionsEpisodes: "与往期节目的联系", .connectionsConversations: "与以往对话的联系",
        .thisEpisode: "本集", .thisConversation: "本次对话",
        .inOneTheme: "已加入 %d 个主题，所属项目：%@", .inThemes: "已加入 %d 个主题，所属项目：%@",
        .sameSubject: "同一话题", .samePoint: "观点相同", .otherSide: "观点相反", .picksUp: "接续此前的问题",
        .changeOfMind: "看法改变", .changeOfMindAsk: "看法改变了？",
        .lookingForConnections: "正在与以往的内容比较…", .notComparedYet: "尚未与以往的内容比较。打开项目页面时，Theseus 会再试一次。",

        .worthChecking: "值得核查", .notCheckedYet: "尚未核查", .checking: "正在核查…",
        .checkedNoAnswer: "已核查，暂无明确结论",
        .check: "核查", .checkNamed: "核查：%@", .checkedIn: "已在%@核查 · %@", .checkedOn: "已于%@核查",
        .checkAgain: "重新核查", .checkAgainNamed: "重新核查：%@", .showAll: "显示全部 %d 项", .showFewer: "收起", .toCheck: "%d 项待核查",

        .reasoning: "推理", .doesntFollow: "推论不成立", .unstatedAssumption: "隐含假设",
        .conflictsWithEarlier: "前后矛盾", .numbersDontAddUp: "数字对不上",
        .earlier: "此前", .now: "现在", .reasoningNote: "推理提示",

        .agreed: "已有共识", .contested: "有争议", .unresolved: "尚无定论", .notExplored: "未探讨",
        .discussingNow: "正在讨论", .notDiscussedYet: "尚未讨论", .offTrack: "偏题", .tangent: "题外话",
        .forSide: "支持", .against: "反对", .openQuestion: "待解答的问题", .notRaisedYet: "尚未提及",
        .gap: "%d 处未谈到", .gaps: "%d 处未谈到",

        .discussion: "讨论", .earlierTopics: "较早的话题", .speaker: "说话人 %d",

        .cardAboutThis: "有相关卡片", .claimNotChecked: "事实性说法，尚未核查",
        .supportedByEvidence: "有证据支持", .disputedByEvidence: "与证据不符", .mixedEvidence: "证据不一",
        .firstSaid: "最早提到：“%@”",
        .pointFoldedIn: "已并入 %d 个相关要点", .pointsFoldedIn: "已并入 %d 个相关要点",
        .checkThisClaim: "核查这一说法", .checkThisClaimQuestion: "核查这一说法：%@",

        .currentTopic: "当前话题", .cards: "卡片", .earlierTopicsHeading: "较早的话题",
        .points: "要点", .noPointsYet: "暂无要点。", .evidence: "证据", .question: "问题", .point: "要点", .discussed: "已讨论",
        .showAllPoints: "显示全部要点", .showAllPointsCount: "显示全部 %d 个要点",
        .waitingForTalk: "等待对话开始…", .findingTopic: "正在识别话题…",
        .noCardsInChat: "本次对话没有卡片。", .noMap: "没有话题图", .tooShortToMap: "对话太短，未能生成话题图。",

        .minutes: "%d 分钟", .topic: "%d 个话题", .topics: "%d 个话题", .checkedCount: "核查 %d 项", .aboutCost: "约 $%.2f",
        .pointUnsettled: "仍有 %d 个要点尚无定论", .pointsUnsettled: "仍有 %d 个要点尚无定论",
        .questionUnexplored: "%d 个问题无人探讨", .questionsUnexplored: "%d 个问题无人探讨",
        .worthPickingUp: "，值得下次继续讨论。",
        .plannedNotDiscussed: "计划讨论但未谈到", .checkedDuringTalk: "讨论中核查的内容",
        .reasoningToRevisit: "待推敲的推理", .notExploredItem: "未探讨：%@", .fromLine: "始于 L%d",
        .nothingMapped: "本次讨论未整理出话题。", .noTopicsMapped: "本次对话未整理出话题。",

        .centralQuestion: "核心问题：", .topicsHeading: "话题", .tangentLower: "题外话", .offTrackLower: "偏题",
        .plannedNotDiscussedLower: "计划讨论但未谈到：", .checkedHeading: "已核查", .sourceLink: "来源",
        .verdictSupported: "证据支持", .verdictDisputed: "证据不符", .verdictMixed: "证据不一", .verdictUnclear: "尚不明确",
        .verdictNone: "不适用",

        .comma: "，", .colon: "：", .semicolon: "；", .inBrackets: "（%@）", .afterQuote: "。", .quoted: "“%@”",
    ]

    /// What the engine writes into a session in English and saves: shown in the session's language, never saved in it.
    fileprivate static let saved: [String: SessionText] = Dictionary(
        [SessionText.noReliableAnswer, .couldntFinish, .searchedNoAnswer, .foundNoAnswer, .cantReachClaude, .keyNotAccepted,
         .declined, .askAgain, .discussion, .earlierTopics].map { ($0.english, $0) }, uniquingKeysWith: { a, _ in a })
}

extension SessionLanguage {
    /// A piece of fixed wording in this language, or in English when the language has none for it.
    subscript(_ text: SessionText) -> String { SessionText.wording[id]?[text] ?? text.english }

    /// The same with its number or words filled in: `text(.sources, 3)` is "3 sources". A whole number is written
    /// plainly in every language (line 1234 is "L1234", as the transcript numbers it); a fraction takes the
    /// language's decimal mark ("0,12" in German).
    func text(_ text: SessionText, _ values: CVarArg...) -> String {
        let format = self[text]
        return String(format: format, locale: format.contains("%.") ? dateLocale : nil, arguments: values)
    }

    /// Something that was said, in this language's quotation marks.
    func quoted(_ said: String) -> String { text(.quoted, said) }

    /// A count with the wording for one or for several: "1 gap", "3 gaps".
    func count(_ n: Int, _ one: SessionText, _ several: SessionText) -> String { text(n == 1 ? one : several, n) }

    /// Something saved with the session, as it is shown. The few things the engine wrote in English itself (the
    /// "No reliable answer found" card, the map's "Discussion" and "Earlier topics") come out in this language;
    /// everything else, which is all the models wrote, is returned as it is.
    func shown(_ saved: String) -> String {
        guard SessionText.wording[id] != nil, let text = SessionText.saved[saved] else { return saved }
        return self[text]
    }

    /// Dates and times beside that wording are written the same way: in this language when it has wording of its own.
    /// nil for English, whose dates stay as the system writes them.
    var dateLocale: Locale? { SessionText.wording[id] == nil ? nil : locale }

    /// A date format as it is, or in this language when the language has wording of its own.
    func dated(_ style: Date.FormatStyle) -> Date.FormatStyle { dateLocale.map { style.locale($0) } ?? style }

    /// A speaker as the transcript shows them: the name they were given, else "Speaker 2" in this language.
    func speakerName(_ raw: String, names: [String: String]?) -> String {
        if let name = names?[raw] { return name }
        guard SessionText.wording[id] != nil, let n = Session.detectedSpeaker(raw) else { return raw }
        return text(.speaker, n)
    }
}

// MARK: - The labels of cards, notes and claims, in a session's language

extension CardKind {
    func title(in l: SessionLanguage) -> String {
        switch self {
        case .factCheck: l[.factCheck]
        case .data: l[.data]
        case .research: l[.research]
        case .news: l[.news]
        case .definition: l[.definition]
        case .answer: l[.answer]
        }
    }
}

extension Verdict {
    /// The word shown on a card; "" for n/a (definitions, plain data, news).
    func label(in l: SessionLanguage) -> String {
        switch self {
        case .supported: l[.supported]
        case .disputed: l[.disputed]
        case .mixed: l[.mixed]
        case .unclear: l[.unclear]
        case .na: ""
        }
    }

    /// In the recap's Markdown, where every checked card names its verdict: "(supported)", "(n/a)".
    func word(in l: SessionLanguage) -> String {
        switch self {
        case .supported: l[.verdictSupported]
        case .disputed: l[.verdictDisputed]
        case .mixed: l[.verdictMixed]
        case .unclear: l[.verdictUnclear]
        case .na: l[.verdictNone]
        }
    }
}

extension Confidence {
    func title(in l: SessionLanguage) -> String {
        switch self {
        case .high: l[.high]
        case .medium: l[.medium]
        case .low: l[.low]
        }
    }
}

extension Card {
    /// The card's header word on both apps: "You asked" for an answer, "From earlier" for a reminder, otherwise its kind.
    func originLabel(in l: SessionLanguage) -> String { origin == .direct ? l[.youAsked] : moments != nil ? l[.fromEarlier] : kind.title(in: l) }

    /// The header line: "Fact check · Supported", or just "You asked" / the kind when there is no verdict.
    func kicker(in l: SessionLanguage) -> String {
        let verdict = verdict.label(in: l)
        return verdict.isEmpty ? originLabel(in: l) : "\(originLabel(in: l)) · \(verdict)"
    }

    /// What an unprompted card checked, in the speakers' words: "Re: “…”". Answers show the question instead.
    /// A reminder of an earlier session has none: its `about` is what was looked up, not something anyone said.
    func reLine(in l: SessionLanguage) -> String? { origin == .proactive && !about.isEmpty && moments == nil ? l.text(.re, about) : nil }
}

extension ReasoningKind {
    func title(in l: SessionLanguage) -> String {
        switch self {
        case .fallacy: l[.doesntFollow]
        case .hiddenPremise: l[.unstatedAssumption]
        case .contradiction: l[.conflictsWithEarlier]
        case .arithmetic: l[.numbersDontAddUp]
        }
    }
}

extension ReasoningNote {
    /// "Reasoning · False dilemma"
    func kicker(in l: SessionLanguage) -> String { "\(l[.reasoning]) · \(fallacy ?? kind.title(in: l))" }
}
