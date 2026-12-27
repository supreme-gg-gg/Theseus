import Foundation

// The fixed wording of a session (`SessionText`) in Japanese and Korean.
// Written by Claude and not yet read by a native speaker.

extension SessionText {
    static let japanese: [SessionText: String] = [
        .factCheck: "ファクトチェック", .data: "データ", .research: "調査", .news: "ニュース", .definition: "定義", .answer: "回答",
        .youAsked: "あなたの質問",
        .supported: "裏付けあり", .disputed: "反証あり", .mixed: "根拠が混在", .unclear: "不明確",

        .couldntVerify: "確認できず：慎重に扱ってください",
        .noWebSearch: "ウェブ検索なしで回答",
        .re: "「%@」について",
        .source: "出典 %d 件", .sources: "出典 %d 件", .sourcesHeading: "出典",
        .confidence: "確度", .high: "高", .medium: "中", .low: "低", .time: "時刻",

        .answering: "回答中", .researching: "調査中", .unverifiedCard: "未確認：%@",

        .noReliableAnswer: "信頼できる答えが見つかりませんでした",
        .couldntFinish: "この質問には答えきれませんでした",
        .searchedNoAnswer: "Theseus は検索しましたが、信頼できる答えを見つけられませんでした。",
        .foundNoAnswer: "Theseus は信頼できる答えを見つけられませんでした。",
        .cantReachClaude: "Theseus は Claude に接続できませんでした。接続を確認して、もう一度質問してください。",
        .keyNotAccepted: "Claude が API キーを受け付けませんでした。設定（Settings）で確認して、もう一度質問してください。",
        .declined: "Claude はこの質問への回答を控えました。",
        .askAgain: "もう一度質問してください。",

        // Cards that rest on earlier sessions of a project.
        .fromEarlier: "以前の話から", .earlierSessions: "以前のセッション", .episodeNumber: "第%@回",
        .notInEpisodes: "過去の回には見つかりません", .notInConversations: "過去の会話には見つかりません",
        .notFoundUnread: "見つかりませんが、読めなかった部分があります",
        .notAmongTopics: "%@の話題と主な論点の中にはありません。",
        .oneEpisode: "調べた 1 回分", .severalEpisodes: "調べた %d 回分",
        .oneConversation: "調べた 1 件の会話", .severalConversations: "調べた %d 件の会話",
        .couldBeMissed: "軽く触れただけの発言は見落とすことがあります。",
        .partUnread: "%@に読めなかった部分があるため、そこにあるかもしれません。", .andMore: "%@ほか %d 件",
        .alsoIn: "%@にも登場", .listComma: "、",

        .worthChecking: "確認する価値あり", .notCheckedYet: "未確認", .checking: "確認中…",
        .checkedNoAnswer: "確認済み、明確な答えなし",
        .check: "確認", .checkNamed: "確認：%@", .showAll: "%d 件すべて表示", .showFewer: "表示を減らす", .toCheck: "未確認 %d 件",
        .checkedIn: "%@で確認済み · %@", .checkedOn: "%@に確認済み",
        .checkAgain: "再確認", .checkAgainNamed: "再確認：%@",

        .reasoning: "推論", .doesntFollow: "結論が導けない", .unstatedAssumption: "暗黙の前提",
        .conflictsWithEarlier: "前の発言と矛盾", .numbersDontAddUp: "数字が合わない",
        .earlier: "以前", .now: "今", .reasoningNote: "推論メモ",

        .agreed: "合意", .contested: "対立", .unresolved: "未解決", .notExplored: "未検討",
        .discussingNow: "議論中", .notDiscussedYet: "まだ議論していない", .offTrack: "脱線", .tangent: "余談",
        .forSide: "賛成", .against: "反対", .openQuestion: "未解決の問い", .notRaisedYet: "まだ出ていない",
        .gap: "未言及 %d 件", .gaps: "未言及 %d 件",

        .discussion: "ディスカッション", .earlierTopics: "これまでの話題", .speaker: "話者 %d",

        .cardAboutThis: "関連するカードあり", .claimNotChecked: "事実に関する主張、未確認",
        .supportedByEvidence: "根拠による裏付けあり", .disputedByEvidence: "根拠と食い違う", .mixedEvidence: "根拠が混在",
        .firstSaid: "最初の発言：「%@」",
        .pointFoldedIn: "関連する論点 %d 件を統合", .pointsFoldedIn: "関連する論点 %d 件を統合",
        .checkThisClaim: "この主張を確認", .checkThisClaimQuestion: "この主張を確認：%@",

        .currentTopic: "現在の話題", .cards: "カード", .earlierTopicsHeading: "これまでの話題",
        .points: "論点", .noPointsYet: "論点はまだありません。", .evidence: "根拠", .question: "質問", .point: "論点",
        .discussed: "議論済み",
        .showAllPoints: "すべての論点を表示", .showAllPointsCount: "論点 %d 件をすべて表示",
        .waitingForTalk: "会話を待っています…", .findingTopic: "話題を特定中…",
        .noCardsInChat: "この会話にカードはありません。", .noMap: "マップなし",
        .tooShortToMap: "会話が短すぎてマップを作成できませんでした。",

        .minutes: "%d 分", .topic: "話題 %d 件", .topics: "話題 %d 件", .checkedCount: "確認 %d 件", .aboutCost: "約 $%.2f",
        .pointUnsettled: "論点 %d 件が未決着", .pointsUnsettled: "論点 %d 件が未決着",
        .questionUnexplored: "誰も掘り下げなかった問い %d 件", .questionsUnexplored: "誰も掘り下げなかった問い %d 件",
        .worthPickingUp: "。次回また取り上げるとよさそうです。",
        .plannedNotDiscussed: "予定していたが未議論", .checkedDuringTalk: "会話中に確認したこと",
        .reasoningToRevisit: "見直したい推論", .notExploredItem: "未検討：%@", .fromLine: "L%d から",
        .nothingMapped: "このセッションでは話題が整理されませんでした。", .noTopicsMapped: "この会話では話題が整理されませんでした。",

        .connectionsEpisodes: "過去の回とのつながり", .connectionsConversations: "過去の会話とのつながり",
        .thisEpisode: "今回", .thisConversation: "今回の会話",
        .inOneTheme: "テーマ %d 件に追加（%@）", .inThemes: "テーマ %d 件に追加（%@）",
        .sameSubject: "同じ話題", .samePoint: "同じ主張", .otherSide: "反対の立場", .picksUp: "以前の問いの続き",
        .changeOfMind: "意見の変化", .changeOfMindAsk: "意見が変わった？",
        .lookingForConnections: "過去のセッションと比較中…",
        .notComparedYet: "過去のセッションとはまだ比較していません。プロジェクトを開くと、Theseus がもう一度試します。",

        .centralQuestion: "中心となる問い：", .topicsHeading: "話題", .tangentLower: "余談", .offTrackLower: "脱線",
        .plannedNotDiscussedLower: "予定していたが未議論：", .checkedHeading: "確認済み", .sourceLink: "出典",
        .verdictSupported: "裏付けあり", .verdictDisputed: "反証あり", .verdictMixed: "根拠が混在", .verdictUnclear: "不明確",
        .verdictNone: "該当なし",

        .comma: "、", .colon: "：", .semicolon: "；", .inBrackets: "（%@）", .afterQuote: "。", .quoted: "「%@」",
    ]

    static let korean: [SessionText: String] = [
        .factCheck: "팩트체크", .data: "데이터", .research: "조사", .news: "뉴스", .definition: "정의", .answer: "답변",
        .youAsked: "내 질문",
        .supported: "근거 있음", .disputed: "반대 근거 있음", .mixed: "근거 엇갈림", .unclear: "불분명",

        .couldntVerify: "확인하지 못함: 주의해서 참고하세요",
        .noWebSearch: "웹 검색 없이 답변함",
        .re: "“%@” 관련",
        .source: "출처 %d개", .sources: "출처 %d개", .sourcesHeading: "출처",
        .confidence: "확신도", .high: "높음", .medium: "보통", .low: "낮음", .time: "시간",

        .answering: "답변 중", .researching: "조사 중", .unverifiedCard: "미확인: %@",

        .noReliableAnswer: "믿을 만한 답을 찾지 못했습니다",
        .couldntFinish: "이 질문은 끝까지 답하지 못했습니다",
        .searchedNoAnswer: "Theseus가 검색했지만 믿을 만한 답을 찾지 못했습니다.",
        .foundNoAnswer: "Theseus가 믿을 만한 답을 찾지 못했습니다.",
        .cantReachClaude: "Theseus가 Claude에 연결하지 못했습니다. 연결을 확인한 뒤 다시 질문하세요.",
        .keyNotAccepted: "Claude가 API 키를 받아들이지 않았습니다. 설정(Settings)에서 확인한 뒤 다시 질문하세요.",
        .declined: "Claude가 이 질문에 답하기를 거절했습니다.",
        .askAgain: "다시 질문하세요.",

        // Cards that rest on earlier sessions of a project.
        .fromEarlier: "이전 대화에서", .earlierSessions: "이전 세션", .episodeNumber: "%@화",
        .notInEpisodes: "이전 에피소드에서 찾지 못함", .notInConversations: "이전 대화에서 찾지 못함",
        .notFoundUnread: "찾지 못했지만 읽지 못한 부분이 있음",
        .notAmongTopics: "살펴본 %@의 주제와 주요 논점에는 없습니다.",
        .oneEpisode: "에피소드 1개", .severalEpisodes: "에피소드 %d개",
        .oneConversation: "대화 1건", .severalConversations: "대화 %d건",
        .couldBeMissed: "지나가듯 한 말은 놓칠 수 있습니다.",
        .partUnread: "%@ 중 일부를 읽지 못해 거기에 있을 수도 있습니다.", .andMore: "%@ 외 %d건",
        .alsoIn: "%@에도 다룸", .listComma: ", ",

        .worthChecking: "확인해 볼 만함", .notCheckedYet: "아직 확인 안 함", .checking: "확인 중…",
        .checkedNoAnswer: "확인했으나 명확한 답 없음",
        .check: "확인", .checkNamed: "확인: %@", .showAll: "%d개 모두 보기", .showFewer: "접기", .toCheck: "확인할 것 %d개",
        .checkedIn: "%@에서 확인함 · %@", .checkedOn: "%@에 확인함",
        .checkAgain: "다시 확인", .checkAgainNamed: "다시 확인: %@",

        .reasoning: "추론", .doesntFollow: "결론이 따라오지 않음", .unstatedAssumption: "숨은 전제",
        .conflictsWithEarlier: "앞선 말과 모순", .numbersDontAddUp: "숫자가 맞지 않음",
        .earlier: "앞서", .now: "지금", .reasoningNote: "추론 메모",

        .agreed: "합의됨", .contested: "의견 대립", .unresolved: "미해결", .notExplored: "다루지 않음",
        .discussingNow: "논의 중", .notDiscussedYet: "아직 논의 안 함", .offTrack: "주제 이탈", .tangent: "곁가지",
        .forSide: "찬성", .against: "반대", .openQuestion: "열린 질문", .notRaisedYet: "아직 나오지 않음",
        .gap: "빠진 점 %d개", .gaps: "빠진 점 %d개",

        .discussion: "토론", .earlierTopics: "이전 주제", .speaker: "화자 %d",

        .cardAboutThis: "관련 카드가 있습니다", .claimNotChecked: "사실 주장, 아직 확인 안 함",
        .supportedByEvidence: "근거가 뒷받침함", .disputedByEvidence: "근거와 어긋남", .mixedEvidence: "근거 엇갈림",
        .firstSaid: "처음 나온 말: “%@”",
        .pointFoldedIn: "관련 논점 %d개 합침", .pointsFoldedIn: "관련 논점 %d개 합침",
        .checkThisClaim: "이 주장 확인", .checkThisClaimQuestion: "이 주장 확인: %@",

        .currentTopic: "현재 주제", .cards: "카드", .earlierTopicsHeading: "이전 주제",
        .points: "논점", .noPointsYet: "아직 논점이 없습니다.", .evidence: "근거", .question: "질문", .point: "논점",
        .discussed: "논의함",
        .showAllPoints: "모든 논점 보기", .showAllPointsCount: "논점 %d개 모두 보기",
        .waitingForTalk: "대화를 기다리는 중…", .findingTopic: "주제를 찾는 중…",
        .noCardsInChat: "이 대화에는 카드가 없습니다.", .noMap: "맵 없음",
        .tooShortToMap: "대화가 너무 짧아 맵을 만들지 못했습니다.",

        .minutes: "%d분", .topic: "주제 %d개", .topics: "주제 %d개", .checkedCount: "확인 %d건", .aboutCost: "약 $%.2f",
        .pointUnsettled: "논점 %d개가 아직 정리되지 않음", .pointsUnsettled: "논점 %d개가 아직 정리되지 않음",
        .questionUnexplored: "아무도 다루지 않은 질문 %d개", .questionsUnexplored: "아무도 다루지 않은 질문 %d개",
        .worthPickingUp: ": 다음에 이어서 다뤄 볼 만합니다.",
        .plannedNotDiscussed: "계획했지만 논의하지 않음", .checkedDuringTalk: "대화 중 확인한 내용",
        .reasoningToRevisit: "다시 살펴볼 추론", .notExploredItem: "다루지 않음: %@", .fromLine: "L%d부터",
        .nothingMapped: "이 세션에서는 정리된 주제가 없습니다.", .noTopicsMapped: "이 대화에서는 정리된 주제가 없습니다.",

        .connectionsEpisodes: "이전 에피소드와의 연결", .connectionsConversations: "이전 대화와의 연결",
        .thisEpisode: "이번 에피소드", .thisConversation: "이번 대화",
        .inOneTheme: "테마 %d개에 추가됨 (%@)", .inThemes: "테마 %d개에 추가됨 (%@)",
        .sameSubject: "같은 주제", .samePoint: "같은 의견", .otherSide: "반대 의견", .picksUp: "이전 질문을 이어감",
        .changeOfMind: "생각이 바뀜", .changeOfMindAsk: "생각이 바뀌었나요?",
        .lookingForConnections: "이전 세션과 비교 중…",
        .notComparedYet: "아직 이전 세션과 비교하지 않았습니다. 프로젝트를 열면 Theseus가 다시 시도합니다.",

        .centralQuestion: "핵심 질문:", .topicsHeading: "주제", .tangentLower: "곁가지", .offTrackLower: "주제 이탈",
        .plannedNotDiscussedLower: "계획했지만 논의하지 않음:", .checkedHeading: "확인함", .sourceLink: "출처",
        .verdictSupported: "근거 있음", .verdictDisputed: "반대 근거 있음", .verdictMixed: "근거 엇갈림", .verdictUnclear: "불분명",
        .verdictNone: "해당 없음",

        .comma: ", ", .colon: ": ", .semicolon: "; ", .inBrackets: " (%@)", .afterQuote: ". ", .quoted: "“%@”",
    ]
}
