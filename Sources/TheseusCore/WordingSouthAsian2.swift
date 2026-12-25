import Foundation

// The fixed wording of a session (`SessionText`) in Gujarati, Kannada, Malayalam, Nepali, Punjabi, Tamil and Telugu.
// Hindi, Urdu, Bengali and Marathi are in WordingSouthAsian.swift.
// Written by Claude and not yet read by a native speaker of any of them. The rules are those of the other tables:
// short; a verdict says what the evidence does ("the evidence is for it", "against it"), not that a claim is true or
// false; where a word would have to agree with its number, the wording for one and for several is given, and one
// wording serves both where the language allows; digits are 0 to 9, as the cards and the transcript have them.
// "Settings" stays in brackets because the app's own screens are in English. Requests are in the polite form each
// language's software uses. No invisible joiners: a word that would need one is written another way.
//
// Odia has no table. Its wording could not be written to the standard of these, so an Odia session is labelled in
// English (`SessionLanguage.all`), like any string a table leaves out.

extension SessionText {
    static let gujarati: [SessionText: String] = [
        .factCheck: "તથ્ય તપાસ", .data: "આંકડા", .research: "સંશોધન", .news: "સમાચાર", .definition: "વ્યાખ્યા", .answer: "જવાબ",
        .youAsked: "તમારો પ્રશ્ન",
        .supported: "પુરાવા તરફેણમાં", .disputed: "પુરાવા વિરુદ્ધમાં", .mixed: "મિશ્ર પુરાવા", .unclear: "અસ્પષ્ટ",

        .couldntVerify: "ખાતરી થઈ શકી નથી: સાવચેતીથી લો",
        .noWebSearch: "વેબ પર શોધ્યા વિના જવાબ આપ્યો",
        .re: "સંદર્ભ: “%@”",
        .source: "%d સ્રોત", .sources: "%d સ્રોત", .sourcesHeading: "સ્રોત",
        .confidence: "ભરોસો", .high: "વધારે", .medium: "મધ્યમ", .low: "ઓછો", .time: "સમય",

        .answering: "જવાબ અપાઈ રહ્યો છે", .researching: "માહિતી શોધાઈ રહી છે", .unverifiedCard: "ચકાસ્યા વિનાનું: %@",

        .noReliableAnswer: "કોઈ ભરોસાપાત્ર જવાબ મળ્યો નથી",
        .couldntFinish: "આ જવાબ પૂરો થઈ શક્યો નથી",
        .searchedNoAnswer: "Theseus એ શોધ્યું, પણ ભરોસાપાત્ર જવાબ મળ્યો નથી.",
        .foundNoAnswer: "Theseus ને ભરોસાપાત્ર જવાબ મળ્યો નથી.",
        .cantReachClaude: "Theseus Claude સુધી પહોંચી શક્યું નથી. કનેક્શન તપાસો, પછી ફરી પૂછો.",
        .keyNotAccepted: "Claude એ API કી સ્વીકારી નથી. સેટિંગ્સ (Settings) માં તપાસો, પછી ફરી પૂછો.",
        .declined: "Claude એ આ પ્રશ્નનો જવાબ આપવાની ના પાડી.",
        .askAgain: "ફરી પૂછો.",

        // Cards that rest on earlier sessions of a project.
        .fromEarlier: "અગાઉની ચર્ચામાંથી", .earlierSessions: "અગાઉનાં સત્રો", .episodeNumber: "એપિસોડ %@",
        .notInEpisodes: "અગાઉના એપિસોડમાં મળ્યું નથી", .notInConversations: "અગાઉની વાતચીતમાં મળ્યું નથી",
        .notFoundUnread: "મળ્યું નથી, પણ બધું વાંચી શકાયું નથી",
        .notAmongTopics: "%@ વિષયો અને મુખ્ય મુદ્દાઓમાં આ નથી.",
        .oneEpisode: "તપાસેલા એકમાત્ર એપિસોડના", .severalEpisodes: "તપાસેલા %d એપિસોડના",
        .oneConversation: "તપાસેલી એકમાત્ર વાતચીતના", .severalConversations: "તપાસેલી %d વાતચીતના",
        .couldBeMissed: "અછડતો ઉલ્લેખ ચૂકી જવાઈ શકે છે.",
        .partUnread: "%@ માંથી કેટલોક ભાગ વાંચી શકાયો નથી, તેથી તે ત્યાં હોઈ શકે છે.", .andMore: "%@ અને બીજા %d",

        .worthChecking: "તપાસવા જેવું", .notCheckedYet: "હજી તપાસ્યું નથી", .checking: "તપાસ ચાલુ છે…",
        .checkedNoAnswer: "તપાસ્યું, સ્પષ્ટ જવાબ નથી",
        .check: "તપાસો", .checkNamed: "તપાસો: %@", .showAll: "બધા %d બતાવો", .showFewer: "ઓછા બતાવો", .toCheck: "%d તપાસવાના બાકી",

        .reasoning: "તર્ક", .doesntFollow: "તારણ નીકળતું નથી", .unstatedAssumption: "ન કહેલી ધારણા",
        .conflictsWithEarlier: "અગાઉની વાતથી વિરોધાભાસ", .numbersDontAddUp: "આંકડા મળતા નથી",
        .earlier: "અગાઉ", .now: "હવે", .reasoningNote: "તર્ક પર નોંધ",

        .agreed: "સહમતિ", .contested: "વિવાદિત", .unresolved: "વણઉકેલ્યું", .notExplored: "ચર્ચાયું નથી",
        .discussingNow: "હમણાં ચર્ચામાં", .notDiscussedYet: "હજી ચર્ચા થઈ નથી", .offTrack: "વિષયથી દૂર", .tangent: "વિષયાંતર",
        .forSide: "તરફેણમાં", .against: "વિરુદ્ધમાં", .openQuestion: "ખુલ્લો પ્રશ્ન", .notRaisedYet: "હજી ઊઠ્યું નથી",
        .gap: "%d વાત રહી ગઈ", .gaps: "%d વાતો રહી ગઈ",

        .discussion: "ચર્ચા", .earlierTopics: "અગાઉના વિષયો", .speaker: "વક્તા %d",

        .cardAboutThis: "આ વિશે એક કાર્ડ છે", .claimNotChecked: "હકીકતનો દાવો, હજી તપાસ્યો નથી",
        .supportedByEvidence: "પુરાવા આની તરફેણમાં છે", .disputedByEvidence: "પુરાવા આની વિરુદ્ધમાં છે",
        .mixedEvidence: "મિશ્ર પુરાવા",
        .firstSaid: "પહેલી વાર કહેવાયું: “%@”",
        .pointFoldedIn: "%d સંબંધિત મુદ્દો આમાં ઉમેર્યો", .pointsFoldedIn: "%d સંબંધિત મુદ્દા આમાં ઉમેર્યા",
        .checkThisClaim: "આ દાવો તપાસો", .checkThisClaimQuestion: "આ દાવો તપાસો: %@",

        .currentTopic: "હમણાં", .cards: "કાર્ડ", .earlierTopicsHeading: "અગાઉના વિષયો",
        .points: "મુદ્દા", .noPointsYet: "હજી કોઈ મુદ્દો નથી.", .evidence: "પુરાવા", .question: "પ્રશ્ન", .point: "મુદ્દો",
        .discussed: "ચર્ચા થઈ",
        .showAllPoints: "બધા મુદ્દા બતાવો", .showAllPointsCount: "બધા %d મુદ્દા બતાવો",
        .waitingForTalk: "વાતચીતની રાહ જોવાય છે…", .findingTopic: "વિષય ઓળખાઈ રહ્યો છે…",
        .noCardsInChat: "આ વાતચીતમાં કોઈ કાર્ડ નથી.", .noMap: "નકશો નથી",
        .tooShortToMap: "આ વાતચીત નકશો બનાવવા માટે બહુ ટૂંકી હતી.",

        .minutes: "%d મિનિટ", .topic: "%d વિષય", .topics: "%d વિષયો", .checkedCount: "%d તપાસ્યા", .aboutCost: "આશરે $%.2f",
        .pointUnsettled: "%d મુદ્દો હજી વણઉકેલ્યો છે", .pointsUnsettled: "%d મુદ્દા હજી વણઉકેલ્યા છે",
        .questionUnexplored: "%d પ્રશ્ન જેની કોઈએ ચર્ચા કરી નથી", .questionsUnexplored: "%d પ્રશ્નો જેની કોઈએ ચર્ચા કરી નથી",
        .worthPickingUp: ": આવતી વખતે આ ઉપાડવા જેવા છે.",
        .plannedNotDiscussed: "નક્કી હતું, પણ ચર્ચા થઈ નથી", .checkedDuringTalk: "વાતચીત દરમિયાન તપાસ્યું",
        .reasoningToRevisit: "ફરી વિચારવા જેવો તર્ક", .notExploredItem: "ચર્ચાયું નથી: %@", .fromLine: "L%d થી",
        .nothingMapped: "આ સત્રમાં કોઈ વિષય નોંધાયો નથી.", .noTopicsMapped: "આ વાતચીતમાં કોઈ વિષય નોંધાયો નથી.",

        .centralQuestion: "મુખ્ય પ્રશ્ન:", .topicsHeading: "વિષયો", .tangentLower: "વિષયાંતર", .offTrackLower: "વિષયથી દૂર",
        .plannedNotDiscussedLower: "નક્કી હતું, પણ ચર્ચા થઈ નથી:", .checkedHeading: "તપાસ્યું", .sourceLink: "સ્રોત",
        .verdictSupported: "પુરાવા તરફેણમાં", .verdictDisputed: "પુરાવા વિરુદ્ધમાં", .verdictMixed: "મિશ્ર પુરાવા",
        .verdictUnclear: "અસ્પષ્ટ", .verdictNone: "લાગુ નથી",

        .comma: ", ", .colon: ": ", .semicolon: "; ", .inBrackets: " (%@)", .afterQuote: ". ", .quoted: "“%@”",
    ]

    static let kannada: [SessionText: String] = [
        .factCheck: "ಸತ್ಯ ಪರಿಶೀಲನೆ", .data: "ದತ್ತಾಂಶ", .research: "ಸಂಶೋಧನೆ", .news: "ಸುದ್ದಿ", .definition: "ವ್ಯಾಖ್ಯೆ", .answer: "ಉತ್ತರ",
        .youAsked: "ನಿಮ್ಮ ಪ್ರಶ್ನೆ",
        .supported: "ಪುರಾವೆ ಪರವಾಗಿದೆ", .disputed: "ಪುರಾವೆ ವಿರುದ್ಧವಾಗಿದೆ", .mixed: "ಮಿಶ್ರ ಪುರಾವೆ", .unclear: "ಅಸ್ಪಷ್ಟ",

        .couldntVerify: "ದೃಢೀಕರಿಸಲು ಆಗಲಿಲ್ಲ: ಎಚ್ಚರಿಕೆಯಿಂದ ಪರಿಗಣಿಸಿ",
        .noWebSearch: "ವೆಬ್ ಹುಡುಕಾಟವಿಲ್ಲದೆ ಉತ್ತರಿಸಲಾಗಿದೆ",
        .re: "ಉಲ್ಲೇಖ: “%@”",
        .source: "%d ಮೂಲ", .sources: "%d ಮೂಲಗಳು", .sourcesHeading: "ಮೂಲಗಳು",
        .confidence: "ವಿಶ್ವಾಸ", .high: "ಹೆಚ್ಚು", .medium: "ಮಧ್ಯಮ", .low: "ಕಡಿಮೆ", .time: "ಸಮಯ",

        .answering: "ಉತ್ತರಿಸುತ್ತಿದೆ", .researching: "ಮಾಹಿತಿ ಹುಡುಕುತ್ತಿದೆ", .unverifiedCard: "ದೃಢೀಕರಿಸದ್ದು: %@",

        .noReliableAnswer: "ವಿಶ್ವಾಸಾರ್ಹ ಉತ್ತರ ಸಿಗಲಿಲ್ಲ",
        .couldntFinish: "ಈ ಉತ್ತರವನ್ನು ಪೂರ್ಣಗೊಳಿಸಲು ಆಗಲಿಲ್ಲ",
        .searchedNoAnswer: "Theseus ಹುಡುಕಿತು, ಆದರೆ ವಿಶ್ವಾಸಾರ್ಹ ಉತ್ತರ ಸಿಗಲಿಲ್ಲ.",
        .foundNoAnswer: "Theseus ಗೆ ವಿಶ್ವಾಸಾರ್ಹ ಉತ್ತರ ಸಿಗಲಿಲ್ಲ.",
        .cantReachClaude: "Theseus ಗೆ Claude ಅನ್ನು ಸಂಪರ್ಕಿಸಲು ಆಗಲಿಲ್ಲ. ಸಂಪರ್ಕವನ್ನು ಪರಿಶೀಲಿಸಿ, ಮತ್ತೆ ಕೇಳಿ.",
        .keyNotAccepted: "Claude API ಕೀಯನ್ನು ಸ್ವೀಕರಿಸಲಿಲ್ಲ. ಸೆಟ್ಟಿಂಗ್ಸ್ (Settings) ನಲ್ಲಿ ಪರಿಶೀಲಿಸಿ, ಮತ್ತೆ ಕೇಳಿ.",
        .declined: "ಈ ಪ್ರಶ್ನೆಗೆ ಉತ್ತರಿಸಲು Claude ನಿರಾಕರಿಸಿತು.",
        .askAgain: "ಮತ್ತೆ ಕೇಳಿ.",

        // Cards that rest on earlier sessions of a project.
        .fromEarlier: "ಹಿಂದಿನ ಚರ್ಚೆಯಿಂದ", .earlierSessions: "ಹಿಂದಿನ ಚರ್ಚೆಗಳು", .episodeNumber: "ಸಂಚಿಕೆ %@",
        .notInEpisodes: "ಹಿಂದಿನ ಸಂಚಿಕೆಗಳಲ್ಲಿ ಸಿಗಲಿಲ್ಲ", .notInConversations: "ಹಿಂದಿನ ಸಂಭಾಷಣೆಗಳಲ್ಲಿ ಸಿಗಲಿಲ್ಲ",
        .notFoundUnread: "ಸಿಗಲಿಲ್ಲ, ಆದರೆ ಎಲ್ಲವನ್ನೂ ಓದಲಾಗಲಿಲ್ಲ",
        .notAmongTopics: "ಹುಡುಕಿದ %@ ವಿಷಯಗಳು ಮತ್ತು ಮುಖ್ಯ ಅಂಶಗಳಲ್ಲಿ ಇದು ಇಲ್ಲ.",
        .oneEpisode: "ಒಂದೇ ಸಂಚಿಕೆಯ", .severalEpisodes: "%d ಸಂಚಿಕೆಗಳ",
        .oneConversation: "ಒಂದೇ ಸಂಭಾಷಣೆಯ", .severalConversations: "%d ಸಂಭಾಷಣೆಗಳ",
        .couldBeMissed: "ಪ್ರಾಸಂಗಿಕವಾಗಿ ಹೇಳಿದ ಮಾತು ತಪ್ಪಿಹೋಗಿರಬಹುದು.",
        .partUnread: "%@: ಕೆಲವು ಭಾಗವನ್ನು ಓದಲಾಗಲಿಲ್ಲ, ಹಾಗಾಗಿ ಅದು ಅಲ್ಲಿರಬಹುದು.", .andMore: "%@ ಮತ್ತು ಇನ್ನೂ %d",

        .worthChecking: "ಪರಿಶೀಲಿಸಲು ಯೋಗ್ಯ", .notCheckedYet: "ಇನ್ನೂ ಪರಿಶೀಲಿಸಿಲ್ಲ", .checking: "ಪರಿಶೀಲಿಸುತ್ತಿದೆ…",
        .checkedNoAnswer: "ಪರಿಶೀಲಿಸಲಾಗಿದೆ, ಸ್ಪಷ್ಟ ಉತ್ತರವಿಲ್ಲ",
        .check: "ಪರಿಶೀಲಿಸಿ", .checkNamed: "ಪರಿಶೀಲಿಸಿ: %@", .showAll: "ಎಲ್ಲಾ %d ತೋರಿಸಿ", .showFewer: "ಕಡಿಮೆ ತೋರಿಸಿ", .toCheck: "ಪರಿಶೀಲಿಸಲು %d ಇವೆ",

        .reasoning: "ತರ್ಕ", .doesntFollow: "ತೀರ್ಮಾನ ಹೊಂದುವುದಿಲ್ಲ", .unstatedAssumption: "ಹೇಳದ ಊಹೆ",
        .conflictsWithEarlier: "ಹಿಂದೆ ಹೇಳಿದ್ದಕ್ಕೆ ವಿರುದ್ಧ", .numbersDontAddUp: "ಸಂಖ್ಯೆಗಳು ಹೊಂದುತ್ತಿಲ್ಲ",
        .earlier: "ಹಿಂದೆ", .now: "ಈಗ", .reasoningNote: "ತರ್ಕದ ಟಿಪ್ಪಣಿ",

        .agreed: "ಒಮ್ಮತ", .contested: "ವಿವಾದಿತ", .unresolved: "ಬಗೆಹರಿದಿಲ್ಲ", .notExplored: "ಆಳವಾಗಿ ಚರ್ಚಿಸಿಲ್ಲ",
        .discussingNow: "ಈಗ ಚರ್ಚೆಯಲ್ಲಿದೆ", .notDiscussedYet: "ಇನ್ನೂ ಚರ್ಚಿಸಿಲ್ಲ", .offTrack: "ದಾರಿ ತಪ್ಪಿದೆ", .tangent: "ವಿಷಯಾಂತರ",
        .forSide: "ಪರ", .against: "ವಿರುದ್ಧ", .openQuestion: "ಮುಕ್ತ ಪ್ರಶ್ನೆ", .notRaisedYet: "ಇನ್ನೂ ಪ್ರಸ್ತಾಪವಾಗಿಲ್ಲ",
        .gap: "%d ಅಂಶ ಬಿಟ್ಟುಹೋಗಿದೆ", .gaps: "%d ಅಂಶಗಳು ಬಿಟ್ಟುಹೋಗಿವೆ",

        .discussion: "ಚರ್ಚೆ", .earlierTopics: "ಹಿಂದಿನ ವಿಷಯಗಳು", .speaker: "ಮಾತುಗಾರ %d",

        .cardAboutThis: "ಇದರ ಬಗ್ಗೆ ಒಂದು ಕಾರ್ಡ್ ಇದೆ", .claimNotChecked: "ವಾಸ್ತವದ ಹೇಳಿಕೆ, ಇನ್ನೂ ಪರಿಶೀಲಿಸಿಲ್ಲ",
        .supportedByEvidence: "ಪುರಾವೆ ಇದರ ಪರವಾಗಿದೆ", .disputedByEvidence: "ಪುರಾವೆ ಇದರ ವಿರುದ್ಧವಾಗಿದೆ",
        .mixedEvidence: "ಮಿಶ್ರ ಪುರಾವೆ",
        .firstSaid: "ಮೊದಲು ಹೇಳಿದ್ದು: “%@”",
        .pointFoldedIn: "%d ಸಂಬಂಧಿತ ಅಂಶವನ್ನು ಇದರಲ್ಲಿ ಸೇರಿಸಲಾಗಿದೆ", .pointsFoldedIn: "%d ಸಂಬಂಧಿತ ಅಂಶಗಳನ್ನು ಇದರಲ್ಲಿ ಸೇರಿಸಲಾಗಿದೆ",
        .checkThisClaim: "ಈ ಹೇಳಿಕೆಯನ್ನು ಪರಿಶೀಲಿಸಿ", .checkThisClaimQuestion: "ಈ ಹೇಳಿಕೆಯನ್ನು ಪರಿಶೀಲಿಸಿ: %@",

        .currentTopic: "ಈಗ", .cards: "ಕಾರ್ಡುಗಳು", .earlierTopicsHeading: "ಹಿಂದಿನ ವಿಷಯಗಳು",
        .points: "ಅಂಶಗಳು", .noPointsYet: "ಇನ್ನೂ ಅಂಶಗಳಿಲ್ಲ.", .evidence: "ಪುರಾವೆ", .question: "ಪ್ರಶ್ನೆ", .point: "ಅಂಶ",
        .discussed: "ಚರ್ಚಿಸಲಾಗಿದೆ",
        .showAllPoints: "ಎಲ್ಲಾ ಅಂಶಗಳನ್ನು ತೋರಿಸಿ", .showAllPointsCount: "ಎಲ್ಲಾ %d ಅಂಶಗಳನ್ನು ತೋರಿಸಿ",
        .waitingForTalk: "ಸಂಭಾಷಣೆಗಾಗಿ ಕಾಯುತ್ತಿದೆ…", .findingTopic: "ವಿಷಯವನ್ನು ಗುರುತಿಸುತ್ತಿದೆ…",
        .noCardsInChat: "ಈ ಸಂಭಾಷಣೆಯಲ್ಲಿ ಕಾರ್ಡುಗಳಿಲ್ಲ.", .noMap: "ನಕ್ಷೆ ಇಲ್ಲ",
        .tooShortToMap: "ನಕ್ಷೆ ಮಾಡಲು ಈ ಸಂಭಾಷಣೆ ತುಂಬಾ ಚಿಕ್ಕದಾಗಿತ್ತು.",

        .minutes: "%d ನಿಮಿಷ", .topic: "%d ವಿಷಯ", .topics: "%d ವಿಷಯಗಳು", .checkedCount: "%d ಪರಿಶೀಲಿಸಲಾಗಿದೆ", .aboutCost: "ಸುಮಾರು $%.2f",
        .pointUnsettled: "%d ಅಂಶ ಇನ್ನೂ ಬಗೆಹರಿದಿಲ್ಲ", .pointsUnsettled: "%d ಅಂಶಗಳು ಇನ್ನೂ ಬಗೆಹರಿದಿಲ್ಲ",
        .questionUnexplored: "ಯಾರೂ ಚರ್ಚಿಸದ %d ಪ್ರಶ್ನೆ", .questionsUnexplored: "ಯಾರೂ ಚರ್ಚಿಸದ %d ಪ್ರಶ್ನೆಗಳು",
        .worthPickingUp: ": ಮುಂದಿನ ಬಾರಿ ಇವನ್ನು ಮುಂದುವರಿಸಬಹುದು.",
        .plannedNotDiscussed: "ಯೋಜಿಸಿದ್ದರೂ ಚರ್ಚಿಸದವು", .checkedDuringTalk: "ಸಂಭಾಷಣೆಯ ವೇಳೆ ಪರಿಶೀಲಿಸಿದ್ದು",
        .reasoningToRevisit: "ಮತ್ತೆ ನೋಡಬೇಕಾದ ತರ್ಕ", .notExploredItem: "ಆಳವಾಗಿ ಚರ್ಚಿಸಿಲ್ಲ: %@", .fromLine: "L%d ರಿಂದ",
        .nothingMapped: "ಈ ಅಧಿವೇಶನದಲ್ಲಿ ಯಾವ ವಿಷಯವೂ ದಾಖಲಾಗಿಲ್ಲ.", .noTopicsMapped: "ಈ ಸಂಭಾಷಣೆಯಲ್ಲಿ ಯಾವ ವಿಷಯವೂ ದಾಖಲಾಗಿಲ್ಲ.",

        .centralQuestion: "ಮುಖ್ಯ ಪ್ರಶ್ನೆ:", .topicsHeading: "ವಿಷಯಗಳು", .tangentLower: "ವಿಷಯಾಂತರ", .offTrackLower: "ದಾರಿ ತಪ್ಪಿದೆ",
        .plannedNotDiscussedLower: "ಯೋಜಿಸಿದ್ದರೂ ಚರ್ಚಿಸದವು:", .checkedHeading: "ಪರಿಶೀಲಿಸಿದ್ದು", .sourceLink: "ಮೂಲ",
        .verdictSupported: "ಪುರಾವೆ ಪರವಾಗಿದೆ", .verdictDisputed: "ಪುರಾವೆ ವಿರುದ್ಧವಾಗಿದೆ", .verdictMixed: "ಮಿಶ್ರ ಪುರಾವೆ",
        .verdictUnclear: "ಅಸ್ಪಷ್ಟ", .verdictNone: "ಅನ್ವಯಿಸುವುದಿಲ್ಲ",

        .comma: ", ", .colon: ": ", .semicolon: "; ", .inBrackets: " (%@)", .afterQuote: ". ", .quoted: "“%@”",
    ]

    static let malayalam: [SessionText: String] = [
        .factCheck: "വസ്തുതാ പരിശോധന", .data: "ഡാറ്റ", .research: "ഗവേഷണം", .news: "വാർത്ത", .definition: "നിർവചനം", .answer: "ഉത്തരം",
        .youAsked: "നിങ്ങളുടെ ചോദ്യം",
        .supported: "തെളിവുകൾ അനുകൂലം", .disputed: "തെളിവുകൾ പ്രതികൂലം", .mixed: "സമ്മിശ്ര തെളിവുകൾ", .unclear: "അവ്യക്തം",

        .couldntVerify: "സ്ഥിരീകരിക്കാനായില്ല: ശ്രദ്ധയോടെ കാണുക",
        .noWebSearch: "വെബ് തിരയൽ ഇല്ലാതെ ഉത്തരം നൽകി",
        .re: "പരാമർശം: “%@”",
        .source: "%d ഉറവിടം", .sources: "%d ഉറവിടങ്ങൾ", .sourcesHeading: "ഉറവിടങ്ങൾ",
        .confidence: "വിശ്വാസ്യത", .high: "ഉയർന്നത്", .medium: "ഇടത്തരം", .low: "കുറവ്", .time: "സമയം",

        .answering: "ഉത്തരം നൽകുന്നു", .researching: "വിവരം തിരയുന്നു", .unverifiedCard: "സ്ഥിരീകരിക്കാത്തത്: %@",

        .noReliableAnswer: "വിശ്വസനീയമായ ഉത്തരം കിട്ടിയില്ല",
        .couldntFinish: "ഈ ഉത്തരം പൂർത്തിയാക്കാനായില്ല",
        .searchedNoAnswer: "Theseus തിരഞ്ഞു, പക്ഷേ വിശ്വസനീയമായ ഉത്തരം കിട്ടിയില്ല.",
        .foundNoAnswer: "Theseus-ന് വിശ്വസനീയമായ ഉത്തരം കിട്ടിയില്ല.",
        .cantReachClaude: "Theseus-ന് Claude-മായി ബന്ധപ്പെടാനായില്ല. കണക്ഷൻ പരിശോധിച്ച് വീണ്ടും ചോദിക്കുക.",
        .keyNotAccepted: "Claude API കീ സ്വീകരിച്ചില്ല. ക്രമീകരണങ്ങളിൽ (Settings) പരിശോധിച്ച് വീണ്ടും ചോദിക്കുക.",
        .declined: "ഈ ചോദ്യത്തിന് ഉത്തരം നൽകാൻ Claude വിസമ്മതിച്ചു.",
        .askAgain: "വീണ്ടും ചോദിക്കുക.",

        // Cards that rest on earlier sessions of a project.
        .fromEarlier: "മുമ്പത്തെ ചർച്ചയിൽനിന്ന്", .earlierSessions: "മുമ്പത്തെ ചർച്ചകൾ", .episodeNumber: "എപ്പിസോഡ് %@",
        .notInEpisodes: "മുൻ എപ്പിസോഡുകളിൽ കണ്ടെത്തിയില്ല", .notInConversations: "മുൻ സംഭാഷണങ്ങളിൽ കണ്ടെത്തിയില്ല",
        .notFoundUnread: "കണ്ടെത്തിയില്ല, പക്ഷേ എല്ലാം വായിക്കാനായില്ല",
        .notAmongTopics: "പരിശോധിച്ച %@ വിഷയങ്ങളിലും പ്രധാന പോയിന്റുകളിലും ഇത് ഇല്ല.",
        .oneEpisode: "ഒരേയൊരു എപ്പിസോഡിന്റെ", .severalEpisodes: "%d എപ്പിസോഡുകളുടെ",
        .oneConversation: "ഒരേയൊരു സംഭാഷണത്തിന്റെ", .severalConversations: "%d സംഭാഷണങ്ങളുടെ",
        .couldBeMissed: "വെറുതെ പറഞ്ഞുപോയ ഒരു കാര്യം വിട്ടുപോയിരിക്കാം.",
        .partUnread: "%@: കുറച്ചു ഭാഗം വായിക്കാനായില്ല, അതിനാൽ അത് അവിടെ ഉണ്ടായേക്കാം.", .andMore: "%@, കൂടാതെ %d എണ്ണം കൂടി",

        .worthChecking: "പരിശോധിക്കേണ്ടവ", .notCheckedYet: "ഇതുവരെ പരിശോധിച്ചിട്ടില്ല", .checking: "പരിശോധിക്കുന്നു…",
        .checkedNoAnswer: "പരിശോധിച്ചു, വ്യക്തമായ ഉത്തരമില്ല",
        .check: "പരിശോധിക്കുക", .checkNamed: "പരിശോധിക്കുക: %@", .showAll: "എല്ലാ %d-ഉം കാണിക്കുക", .showFewer: "കുറച്ച് കാണിക്കുക",
        .toCheck: "പരിശോധിക്കാൻ %d എണ്ണം",

        .reasoning: "യുക്തി", .doesntFollow: "നിഗമനം ചേരുന്നില്ല", .unstatedAssumption: "പറയാത്ത അനുമാനം",
        .conflictsWithEarlier: "നേരത്തെ പറഞ്ഞതിന് വിരുദ്ധം", .numbersDontAddUp: "സംഖ്യകൾ ഒത്തുപോകുന്നില്ല",
        .earlier: "നേരത്തെ", .now: "ഇപ്പോൾ", .reasoningNote: "യുക്തിയെക്കുറിച്ചുള്ള കുറിപ്പ്",

        .agreed: "യോജിപ്പ്", .contested: "തർക്കത്തിൽ", .unresolved: "തീർപ്പായിട്ടില്ല", .notExplored: "ആഴത്തിൽ ചർച്ച ചെയ്തിട്ടില്ല",
        .discussingNow: "ഇപ്പോൾ ചർച്ചയിൽ", .notDiscussedYet: "ഇതുവരെ ചർച്ച ചെയ്തിട്ടില്ല", .offTrack: "വഴിമാറി", .tangent: "പാർശ്വവിഷയം",
        .forSide: "അനുകൂലം", .against: "പ്രതികൂലം", .openQuestion: "തുറന്ന ചോദ്യം", .notRaisedYet: "ഇതുവരെ ഉന്നയിച്ചിട്ടില്ല",
        .gap: "%d വിടവ്", .gaps: "%d വിടവുകൾ",

        .discussion: "ചർച്ച", .earlierTopics: "മുൻ വിഷയങ്ങൾ", .speaker: "വക്താവ് %d",

        .cardAboutThis: "ഇതിനെക്കുറിച്ച് ഒരു കാർഡുണ്ട്", .claimNotChecked: "വസ്തുതാപരമായ വാദം, ഇതുവരെ പരിശോധിച്ചിട്ടില്ല",
        .supportedByEvidence: "തെളിവുകൾ ഇതിന് അനുകൂലമാണ്", .disputedByEvidence: "തെളിവുകൾ ഇതിന് പ്രതികൂലമാണ്",
        .mixedEvidence: "സമ്മിശ്ര തെളിവുകൾ",
        .firstSaid: "ആദ്യം പറഞ്ഞത്: “%@”",
        .pointFoldedIn: "ബന്ധപ്പെട്ട %d പോയിന്റ് ഇതിൽ ചേർത്തു", .pointsFoldedIn: "ബന്ധപ്പെട്ട %d പോയിന്റുകൾ ഇതിൽ ചേർത്തു",
        .checkThisClaim: "ഈ വാദം പരിശോധിക്കുക", .checkThisClaimQuestion: "ഈ വാദം പരിശോധിക്കുക: %@",

        .currentTopic: "ഇപ്പോൾ", .cards: "കാർഡുകൾ", .earlierTopicsHeading: "മുൻ വിഷയങ്ങൾ",
        .points: "പോയിന്റുകൾ", .noPointsYet: "ഇതുവരെ പോയിന്റുകളില്ല.", .evidence: "തെളിവ്", .question: "ചോദ്യം", .point: "പോയിന്റ്",
        .discussed: "ചർച്ച ചെയ്തു",
        .showAllPoints: "എല്ലാ പോയിന്റുകളും കാണിക്കുക", .showAllPointsCount: "എല്ലാ %d പോയിന്റുകളും കാണിക്കുക",
        .waitingForTalk: "സംഭാഷണത്തിനായി കാത്തിരിക്കുന്നു…", .findingTopic: "വിഷയം കണ്ടെത്തുന്നു…",
        .noCardsInChat: "ഈ സംഭാഷണത്തിൽ കാർഡുകളില്ല.", .noMap: "മാപ്പ് ഇല്ല",
        .tooShortToMap: "മാപ്പ് ഉണ്ടാക്കാൻ ഈ സംഭാഷണം തീരെ ചെറുതായിരുന്നു.",

        .minutes: "%d മിനിറ്റ്", .topic: "%d വിഷയം", .topics: "%d വിഷയങ്ങൾ", .checkedCount: "%d പരിശോധിച്ചു", .aboutCost: "ഏകദേശം $%.2f",
        .pointUnsettled: "%d പോയിന്റ് ഇനിയും തീർപ്പായിട്ടില്ല", .pointsUnsettled: "%d പോയിന്റുകൾ ഇനിയും തീർപ്പായിട്ടില്ല",
        .questionUnexplored: "ആരും ചർച്ച ചെയ്യാത്ത %d ചോദ്യം", .questionsUnexplored: "ആരും ചർച്ച ചെയ്യാത്ത %d ചോദ്യങ്ങൾ",
        .worthPickingUp: ": അടുത്ത തവണ ഇവ തുടരാം.",
        .plannedNotDiscussed: "ആസൂത്രണം ചെയ്തിട്ടും ചർച്ച ചെയ്യാത്തവ", .checkedDuringTalk: "സംഭാഷണത്തിനിടെ പരിശോധിച്ചവ",
        .reasoningToRevisit: "വീണ്ടും നോക്കേണ്ട യുക്തി", .notExploredItem: "ആഴത്തിൽ ചർച്ച ചെയ്തിട്ടില്ല: %@", .fromLine: "L%d മുതൽ",
        .nothingMapped: "ഈ സെഷനിൽ വിഷയങ്ങളൊന്നും രേഖപ്പെടുത്തിയില്ല.", .noTopicsMapped: "ഈ സംഭാഷണത്തിൽ വിഷയങ്ങളൊന്നും രേഖപ്പെടുത്തിയില്ല.",

        .centralQuestion: "പ്രധാന ചോദ്യം:", .topicsHeading: "വിഷയങ്ങൾ", .tangentLower: "പാർശ്വവിഷയം", .offTrackLower: "വഴിമാറി",
        .plannedNotDiscussedLower: "ആസൂത്രണം ചെയ്തിട്ടും ചർച്ച ചെയ്യാത്തവ:", .checkedHeading: "പരിശോധിച്ചവ", .sourceLink: "ഉറവിടം",
        .verdictSupported: "തെളിവുകൾ അനുകൂലം", .verdictDisputed: "തെളിവുകൾ പ്രതികൂലം", .verdictMixed: "സമ്മിശ്ര തെളിവുകൾ",
        .verdictUnclear: "അവ്യക്തം", .verdictNone: "ബാധകമല്ല",

        .comma: ", ", .colon: ": ", .semicolon: "; ", .inBrackets: " (%@)", .afterQuote: ". ", .quoted: "“%@”",
    ]

    static let nepali: [SessionText: String] = [
        .factCheck: "तथ्य जाँच", .data: "तथ्याङ्क", .research: "अनुसन्धान", .news: "समाचार", .definition: "परिभाषा", .answer: "उत्तर",
        .youAsked: "तपाईंको प्रश्न",
        .supported: "प्रमाण पक्षमा", .disputed: "प्रमाण विपक्षमा", .mixed: "मिश्रित प्रमाण", .unclear: "अस्पष्ट",

        .couldntVerify: "पुष्टि हुन सकेन: सावधानीपूर्वक लिनुहोस्",
        .noWebSearch: "वेब खोज नगरी उत्तर दिइएको",
        .re: "सन्दर्भ: “%@”",
        .source: "%d स्रोत", .sources: "%d स्रोत", .sourcesHeading: "स्रोतहरू",
        .confidence: "विश्वास", .high: "उच्च", .medium: "मध्यम", .low: "कम", .time: "समय",

        .answering: "उत्तर दिइँदै छ", .researching: "जानकारी खोजिँदै छ", .unverifiedCard: "अपुष्ट: %@",

        .noReliableAnswer: "भरपर्दो उत्तर भेटिएन",
        .couldntFinish: "यो उत्तर पूरा हुन सकेन",
        .searchedNoAnswer: "Theseus ले खोज्यो, तर भरपर्दो उत्तर भेटिएन।",
        .foundNoAnswer: "Theseus ले भरपर्दो उत्तर भेट्टाउन सकेन।",
        .cantReachClaude: "Theseus ले Claude सँग सम्पर्क गर्न सकेन। जडान जाँच्नुहोस्, अनि फेरि सोध्नुहोस्।",
        .keyNotAccepted: "Claude ले API कुञ्जी स्वीकार गरेन। सेटिङ (Settings) मा जाँच्नुहोस्, अनि फेरि सोध्नुहोस्।",
        .declined: "Claude ले यो प्रश्नको उत्तर दिन मानेन।",
        .askAgain: "फेरि सोध्नुहोस्।",

        // Cards that rest on earlier sessions of a project.
        .fromEarlier: "पहिलेको कुराकानीबाट", .earlierSessions: "अघिल्ला सत्रहरू", .episodeNumber: "भाग %@",
        .notInEpisodes: "अघिल्ला भागहरूमा भेटिएन", .notInConversations: "अघिल्ला कुराकानीहरूमा भेटिएन",
        .notFoundUnread: "भेटिएन, तर सबै पढ्न सकिएन",
        .notAmongTopics: "%@ विषय र मुख्य बुँदाहरूमा यो छैन।",
        .oneEpisode: "खोजिएको एक मात्र भागका", .severalEpisodes: "खोजिएका %d भागका",
        .oneConversation: "खोजिएको एक मात्र कुराकानीका", .severalConversations: "खोजिएका %d कुराकानीका",
        .couldBeMissed: "सरसर्ती भनिएको कुरा छुट्न सक्छ।",
        .partUnread: "%@ को केही भाग पढ्न सकिएन, त्यसैले यो त्यहीँ हुन सक्छ।", .andMore: "%@ र थप %d",

        .worthChecking: "जाँच्न लायक", .notCheckedYet: "अझै जाँचिएको छैन", .checking: "जाँच हुँदै छ…",
        .checkedNoAnswer: "जाँचियो, स्पष्ट उत्तर छैन",
        .check: "जाँच्नुहोस्", .checkNamed: "जाँच्नुहोस्: %@", .showAll: "सबै %d देखाउनुहोस्", .showFewer: "कम देखाउनुहोस्",
        .toCheck: "%d जाँच्न बाँकी",

        .reasoning: "तर्क", .doesntFollow: "निष्कर्ष निस्कँदैन", .unstatedAssumption: "नभनिएको मान्यता",
        .conflictsWithEarlier: "अघिको कुरासँग बाझिन्छ", .numbersDontAddUp: "अङ्कहरू मिल्दैनन्",
        .earlier: "अघि", .now: "अहिले", .reasoningNote: "तर्कबारे टिप्पणी",

        .agreed: "सहमति", .contested: "विवादित", .unresolved: "नटुङ्गिएको", .notExplored: "छलफल नभएको",
        .discussingNow: "अहिले छलफलमा", .notDiscussedYet: "अझै छलफल भएको छैन", .offTrack: "विषयबाट बाहिर", .tangent: "विषयान्तर",
        .forSide: "पक्षमा", .against: "विपक्षमा", .openQuestion: "खुला प्रश्न", .notRaisedYet: "अझै उठेको छैन",
        .gap: "%d कुरा छुटेको", .gaps: "%d कुरा छुटेको",

        .discussion: "छलफल", .earlierTopics: "अघिका विषयहरू", .speaker: "वक्ता %d",

        .cardAboutThis: "यसबारे एउटा कार्ड छ", .claimNotChecked: "तथ्यको दाबी, अझै जाँचिएको छैन",
        .supportedByEvidence: "प्रमाण यसको पक्षमा छ", .disputedByEvidence: "प्रमाण यसको विपक्षमा छ",
        .mixedEvidence: "मिश्रित प्रमाण",
        .firstSaid: "पहिलो पटक भनिएको: “%@”",
        .pointFoldedIn: "%d सम्बन्धित बुँदा यसमा गाभिएको", .pointsFoldedIn: "%d सम्बन्धित बुँदा यसमा गाभिएको",
        .checkThisClaim: "यो दाबी जाँच्नुहोस्", .checkThisClaimQuestion: "यो दाबी जाँच्नुहोस्: %@",

        .currentTopic: "अहिले", .cards: "कार्डहरू", .earlierTopicsHeading: "अघिका विषयहरू",
        .points: "बुँदाहरू", .noPointsYet: "अझै कुनै बुँदा छैन।", .evidence: "प्रमाण", .question: "प्रश्न", .point: "बुँदा",
        .discussed: "छलफल भयो",
        .showAllPoints: "सबै बुँदा देखाउनुहोस्", .showAllPointsCount: "सबै %d बुँदा देखाउनुहोस्",
        .waitingForTalk: "कुराकानी पर्खिँदै…", .findingTopic: "विषय पहिचान हुँदै छ…",
        .noCardsInChat: "यो कुराकानीमा कुनै कार्ड छैन।", .noMap: "नक्सा छैन",
        .tooShortToMap: "यो कुराकानी नक्सा बनाउन धेरै छोटो थियो।",

        .minutes: "%d मिनेट", .topic: "%d विषय", .topics: "%d विषय", .checkedCount: "%d जाँचियो", .aboutCost: "लगभग $%.2f",
        .pointUnsettled: "%d बुँदा अझै टुङ्गिएको छैन", .pointsUnsettled: "%d बुँदा अझै टुङ्गिएको छैन",
        .questionUnexplored: "%d प्रश्नमा कसैले छलफल गरेन", .questionsUnexplored: "%d प्रश्नमा कसैले छलफल गरेन",
        .worthPickingUp: ": अर्को पटक यिनलाई उठाउनु राम्रो हुन्छ।",
        .plannedNotDiscussed: "योजनामा थियो, तर छलफल भएन", .checkedDuringTalk: "कुराकानीका क्रममा जाँचिएको",
        .reasoningToRevisit: "फेरि हेर्नुपर्ने तर्क", .notExploredItem: "छलफल नभएको: %@", .fromLine: "L%d देखि",
        .nothingMapped: "यो सत्रमा कुनै विषय दर्ज भएन।", .noTopicsMapped: "यो कुराकानीमा कुनै विषय दर्ज भएन।",

        .centralQuestion: "मुख्य प्रश्न:", .topicsHeading: "विषयहरू", .tangentLower: "विषयान्तर", .offTrackLower: "विषयबाट बाहिर",
        .plannedNotDiscussedLower: "योजनामा थियो, तर छलफल भएन:", .checkedHeading: "जाँचिएको", .sourceLink: "स्रोत",
        .verdictSupported: "प्रमाण पक्षमा", .verdictDisputed: "प्रमाण विपक्षमा", .verdictMixed: "मिश्रित प्रमाण",
        .verdictUnclear: "अस्पष्ट", .verdictNone: "लागू हुँदैन",

        .comma: ", ", .colon: ": ", .semicolon: "; ", .inBrackets: " (%@)", .afterQuote: "। ", .quoted: "“%@”",
    ]

    /// Punjabi in Gurmukhi script, as written in India.
    static let punjabi: [SessionText: String] = [
        .factCheck: "ਤੱਥ ਜਾਂਚ", .data: "ਅੰਕੜੇ", .research: "ਖੋਜ", .news: "ਖ਼ਬਰਾਂ", .definition: "ਪਰਿਭਾਸ਼ਾ", .answer: "ਜਵਾਬ",
        .youAsked: "ਤੁਹਾਡਾ ਸਵਾਲ",
        .supported: "ਸਬੂਤ ਹੱਕ ਵਿੱਚ", .disputed: "ਸਬੂਤ ਵਿਰੋਧ ਵਿੱਚ", .mixed: "ਰਲੇ-ਮਿਲੇ ਸਬੂਤ", .unclear: "ਅਸਪਸ਼ਟ",

        .couldntVerify: "ਪੁਸ਼ਟੀ ਨਹੀਂ ਹੋ ਸਕੀ: ਧਿਆਨ ਨਾਲ ਲਓ",
        .noWebSearch: "ਵੈੱਬ ਖੋਜ ਤੋਂ ਬਿਨਾਂ ਜਵਾਬ ਦਿੱਤਾ ਗਿਆ",
        .re: "ਹਵਾਲਾ: “%@”",
        .source: "%d ਸਰੋਤ", .sources: "%d ਸਰੋਤ", .sourcesHeading: "ਸਰੋਤ",
        .confidence: "ਭਰੋਸਾ", .high: "ਵੱਧ", .medium: "ਦਰਮਿਆਨਾ", .low: "ਘੱਟ", .time: "ਸਮਾਂ",

        .answering: "ਜਵਾਬ ਦਿੱਤਾ ਜਾ ਰਿਹਾ ਹੈ", .researching: "ਜਾਣਕਾਰੀ ਲੱਭੀ ਜਾ ਰਹੀ ਹੈ", .unverifiedCard: "ਬਿਨਾਂ ਪੁਸ਼ਟੀ: %@",

        .noReliableAnswer: "ਕੋਈ ਭਰੋਸੇਯੋਗ ਜਵਾਬ ਨਹੀਂ ਮਿਲਿਆ",
        .couldntFinish: "ਇਹ ਜਵਾਬ ਪੂਰਾ ਨਹੀਂ ਹੋ ਸਕਿਆ",
        .searchedNoAnswer: "Theseus ਨੇ ਖੋਜ ਕੀਤੀ, ਪਰ ਕੋਈ ਭਰੋਸੇਯੋਗ ਜਵਾਬ ਨਹੀਂ ਮਿਲਿਆ।",
        .foundNoAnswer: "Theseus ਨੂੰ ਕੋਈ ਭਰੋਸੇਯੋਗ ਜਵਾਬ ਨਹੀਂ ਮਿਲਿਆ।",
        .cantReachClaude: "Theseus ਦਾ Claude ਨਾਲ ਸੰਪਰਕ ਨਹੀਂ ਹੋ ਸਕਿਆ। ਕਨੈਕਸ਼ਨ ਜਾਂਚੋ, ਫਿਰ ਦੁਬਾਰਾ ਪੁੱਛੋ।",
        .keyNotAccepted: "Claude ਨੇ API ਕੁੰਜੀ ਸਵੀਕਾਰ ਨਹੀਂ ਕੀਤੀ। ਸੈਟਿੰਗਾਂ (Settings) ਵਿੱਚ ਜਾਂਚੋ, ਫਿਰ ਦੁਬਾਰਾ ਪੁੱਛੋ।",
        .declined: "Claude ਨੇ ਇਸ ਸਵਾਲ ਦਾ ਜਵਾਬ ਦੇਣ ਤੋਂ ਇਨਕਾਰ ਕਰ ਦਿੱਤਾ।",
        .askAgain: "ਦੁਬਾਰਾ ਪੁੱਛੋ।",

        // Cards that rest on earlier sessions of a project.
        .fromEarlier: "ਪਹਿਲਾਂ ਦੀ ਗੱਲ", .earlierSessions: "ਪਿਛਲੇ ਸੈਸ਼ਨ", .episodeNumber: "ਐਪੀਸੋਡ %@",
        .notInEpisodes: "ਪਿਛਲੇ ਐਪੀਸੋਡਾਂ ਵਿੱਚ ਨਹੀਂ ਮਿਲਿਆ", .notInConversations: "ਪਿਛਲੀਆਂ ਗੱਲਬਾਤਾਂ ਵਿੱਚ ਨਹੀਂ ਮਿਲਿਆ",
        .notFoundUnread: "ਨਹੀਂ ਮਿਲਿਆ, ਪਰ ਸਭ ਕੁਝ ਪੜ੍ਹਿਆ ਨਹੀਂ ਜਾ ਸਕਿਆ",
        .notAmongTopics: "%@ ਦੇ ਵਿਸ਼ਿਆਂ ਅਤੇ ਮੁੱਖ ਨੁਕਤਿਆਂ ਵਿੱਚ ਇਹ ਨਹੀਂ ਹੈ।",
        .oneEpisode: "ਖੋਜੇ ਗਏ ਇੱਕੋ ਐਪੀਸੋਡ", .severalEpisodes: "ਖੋਜੇ ਗਏ %d ਐਪੀਸੋਡਾਂ",
        .oneConversation: "ਖੋਜੀ ਗਈ ਇੱਕੋ ਗੱਲਬਾਤ", .severalConversations: "ਖੋਜੀਆਂ ਗਈਆਂ %d ਗੱਲਬਾਤਾਂ",
        .couldBeMissed: "ਚਲਦੇ-ਚਲਦੇ ਕਹੀ ਗੱਲ ਛੁੱਟ ਸਕਦੀ ਹੈ।",
        .partUnread: "%@ ਦਾ ਕੁਝ ਹਿੱਸਾ ਪੜ੍ਹਿਆ ਨਹੀਂ ਜਾ ਸਕਿਆ, ਇਸ ਲਈ ਹੋ ਸਕਦਾ ਹੈ ਇਹ ਉੱਥੇ ਹੋਵੇ।", .andMore: "%@ ਅਤੇ %d ਹੋਰ",

        .worthChecking: "ਜਾਂਚਣ ਯੋਗ", .notCheckedYet: "ਹਾਲੇ ਜਾਂਚਿਆ ਨਹੀਂ ਗਿਆ", .checking: "ਜਾਂਚ ਹੋ ਰਹੀ ਹੈ…",
        .checkedNoAnswer: "ਜਾਂਚਿਆ, ਕੋਈ ਸਪਸ਼ਟ ਜਵਾਬ ਨਹੀਂ",
        .check: "ਜਾਂਚੋ", .checkNamed: "ਜਾਂਚੋ: %@", .showAll: "ਸਾਰੇ %d ਦਿਖਾਓ", .showFewer: "ਘੱਟ ਦਿਖਾਓ", .toCheck: "%d ਜਾਂਚਣੇ ਬਾਕੀ",

        .reasoning: "ਤਰਕ", .doesntFollow: "ਨਤੀਜਾ ਨਹੀਂ ਨਿਕਲਦਾ", .unstatedAssumption: "ਅਣਕਹੀ ਧਾਰਨਾ",
        .conflictsWithEarlier: "ਪਹਿਲਾਂ ਕਹੀ ਗੱਲ ਨਾਲ ਟਕਰਾਅ", .numbersDontAddUp: "ਅੰਕੜੇ ਮੇਲ ਨਹੀਂ ਖਾਂਦੇ",
        .earlier: "ਪਹਿਲਾਂ", .now: "ਹੁਣ", .reasoningNote: "ਤਰਕ ਬਾਰੇ ਟਿੱਪਣੀ",

        .agreed: "ਸਹਿਮਤੀ", .contested: "ਵਿਵਾਦਿਤ", .unresolved: "ਅਣਸੁਲਝਿਆ", .notExplored: "ਵਿਚਾਰਿਆ ਨਹੀਂ ਗਿਆ",
        .discussingNow: "ਹੁਣ ਚਰਚਾ ਵਿੱਚ", .notDiscussedYet: "ਹਾਲੇ ਚਰਚਾ ਨਹੀਂ ਹੋਈ", .offTrack: "ਵਿਸ਼ੇ ਤੋਂ ਬਾਹਰ", .tangent: "ਵਿਸ਼ੇ ਤੋਂ ਹਟਵੀਂ ਗੱਲ",
        .forSide: "ਹੱਕ ਵਿੱਚ", .against: "ਵਿਰੋਧ ਵਿੱਚ", .openQuestion: "ਖੁੱਲ੍ਹਾ ਸਵਾਲ", .notRaisedYet: "ਹਾਲੇ ਨਹੀਂ ਉੱਠਿਆ",
        .gap: "%d ਗੱਲ ਰਹਿ ਗਈ", .gaps: "%d ਗੱਲਾਂ ਰਹਿ ਗਈਆਂ",

        .discussion: "ਚਰਚਾ", .earlierTopics: "ਪਹਿਲੇ ਵਿਸ਼ੇ", .speaker: "ਬੁਲਾਰਾ %d",

        .cardAboutThis: "ਇਸ ਬਾਰੇ ਇੱਕ ਕਾਰਡ ਹੈ", .claimNotChecked: "ਤੱਥ ਦਾ ਦਾਅਵਾ, ਹਾਲੇ ਜਾਂਚਿਆ ਨਹੀਂ ਗਿਆ",
        .supportedByEvidence: "ਸਬੂਤ ਇਸ ਦੇ ਹੱਕ ਵਿੱਚ ਹਨ", .disputedByEvidence: "ਸਬੂਤ ਇਸ ਦੇ ਵਿਰੋਧ ਵਿੱਚ ਹਨ",
        .mixedEvidence: "ਰਲੇ-ਮਿਲੇ ਸਬੂਤ",
        .firstSaid: "ਪਹਿਲੀ ਵਾਰ ਕਿਹਾ ਗਿਆ: “%@”",
        .pointFoldedIn: "%d ਸੰਬੰਧਿਤ ਨੁਕਤਾ ਇਸ ਵਿੱਚ ਜੋੜਿਆ ਗਿਆ", .pointsFoldedIn: "%d ਸੰਬੰਧਿਤ ਨੁਕਤੇ ਇਸ ਵਿੱਚ ਜੋੜੇ ਗਏ",
        .checkThisClaim: "ਇਹ ਦਾਅਵਾ ਜਾਂਚੋ", .checkThisClaimQuestion: "ਇਹ ਦਾਅਵਾ ਜਾਂਚੋ: %@",

        .currentTopic: "ਹੁਣ", .cards: "ਕਾਰਡ", .earlierTopicsHeading: "ਪਹਿਲੇ ਵਿਸ਼ੇ",
        .points: "ਨੁਕਤੇ", .noPointsYet: "ਹਾਲੇ ਕੋਈ ਨੁਕਤਾ ਨਹੀਂ।", .evidence: "ਸਬੂਤ", .question: "ਸਵਾਲ", .point: "ਨੁਕਤਾ",
        .discussed: "ਚਰਚਾ ਹੋਈ",
        .showAllPoints: "ਸਾਰੇ ਨੁਕਤੇ ਦਿਖਾਓ", .showAllPointsCount: "ਸਾਰੇ %d ਨੁਕਤੇ ਦਿਖਾਓ",
        .waitingForTalk: "ਗੱਲਬਾਤ ਦੀ ਉਡੀਕ…", .findingTopic: "ਵਿਸ਼ਾ ਪਛਾਣਿਆ ਜਾ ਰਿਹਾ ਹੈ…",
        .noCardsInChat: "ਇਸ ਗੱਲਬਾਤ ਵਿੱਚ ਕੋਈ ਕਾਰਡ ਨਹੀਂ।", .noMap: "ਕੋਈ ਨਕਸ਼ਾ ਨਹੀਂ",
        .tooShortToMap: "ਇਹ ਗੱਲਬਾਤ ਨਕਸ਼ਾ ਬਣਾਉਣ ਲਈ ਬਹੁਤ ਛੋਟੀ ਸੀ।",

        .minutes: "%d ਮਿੰਟ", .topic: "%d ਵਿਸ਼ਾ", .topics: "%d ਵਿਸ਼ੇ", .checkedCount: "%d ਦੀ ਜਾਂਚ ਹੋਈ", .aboutCost: "ਲਗਭਗ $%.2f",
        .pointUnsettled: "%d ਨੁਕਤਾ ਹਾਲੇ ਵੀ ਅਣਸੁਲਝਿਆ ਹੈ", .pointsUnsettled: "%d ਨੁਕਤੇ ਹਾਲੇ ਵੀ ਅਣਸੁਲਝੇ ਹਨ",
        .questionUnexplored: "%d ਸਵਾਲ ਜਿਸ ਬਾਰੇ ਕਿਸੇ ਨੇ ਗੱਲ ਨਹੀਂ ਕੀਤੀ", .questionsUnexplored: "%d ਸਵਾਲ ਜਿਨ੍ਹਾਂ ਬਾਰੇ ਕਿਸੇ ਨੇ ਗੱਲ ਨਹੀਂ ਕੀਤੀ",
        .worthPickingUp: ": ਅਗਲੀ ਵਾਰ ਇਨ੍ਹਾਂ ਨੂੰ ਛੇੜਨਾ ਚੰਗਾ ਰਹੇਗਾ।",
        .plannedNotDiscussed: "ਤੈਅ ਸੀ, ਪਰ ਚਰਚਾ ਨਹੀਂ ਹੋਈ", .checkedDuringTalk: "ਗੱਲਬਾਤ ਦੌਰਾਨ ਜਾਂਚਿਆ ਗਿਆ",
        .reasoningToRevisit: "ਦੁਬਾਰਾ ਸੋਚਣ ਯੋਗ ਤਰਕ", .notExploredItem: "ਵਿਚਾਰਿਆ ਨਹੀਂ ਗਿਆ: %@", .fromLine: "L%d ਤੋਂ",
        .nothingMapped: "ਇਸ ਸੈਸ਼ਨ ਵਿੱਚ ਕੋਈ ਵਿਸ਼ਾ ਦਰਜ ਨਹੀਂ ਹੋਇਆ।", .noTopicsMapped: "ਇਸ ਗੱਲਬਾਤ ਵਿੱਚ ਕੋਈ ਵਿਸ਼ਾ ਦਰਜ ਨਹੀਂ ਹੋਇਆ।",

        .centralQuestion: "ਮੁੱਖ ਸਵਾਲ:", .topicsHeading: "ਵਿਸ਼ੇ", .tangentLower: "ਵਿਸ਼ੇ ਤੋਂ ਹਟਵੀਂ ਗੱਲ", .offTrackLower: "ਵਿਸ਼ੇ ਤੋਂ ਬਾਹਰ",
        .plannedNotDiscussedLower: "ਤੈਅ ਸੀ, ਪਰ ਚਰਚਾ ਨਹੀਂ ਹੋਈ:", .checkedHeading: "ਜਾਂਚਿਆ ਗਿਆ", .sourceLink: "ਸਰੋਤ",
        .verdictSupported: "ਸਬੂਤ ਹੱਕ ਵਿੱਚ", .verdictDisputed: "ਸਬੂਤ ਵਿਰੋਧ ਵਿੱਚ", .verdictMixed: "ਰਲੇ-ਮਿਲੇ ਸਬੂਤ",
        .verdictUnclear: "ਅਸਪਸ਼ਟ", .verdictNone: "ਲਾਗੂ ਨਹੀਂ",

        .comma: ", ", .colon: ": ", .semicolon: "; ", .inBrackets: " (%@)", .afterQuote: "। ", .quoted: "“%@”",
    ]

    static let tamil: [SessionText: String] = [
        .factCheck: "உண்மைச் சரிபார்ப்பு", .data: "தரவு", .research: "ஆய்வு", .news: "செய்தி", .definition: "வரையறை", .answer: "பதில்",
        .youAsked: "உங்கள் கேள்வி",
        .supported: "சான்றுகள் ஆதரவாக", .disputed: "சான்றுகள் எதிராக", .mixed: "கலவையான சான்றுகள்", .unclear: "தெளிவில்லை",

        .couldntVerify: "உறுதிப்படுத்த முடியவில்லை: கவனத்துடன் கொள்ளவும்",
        .noWebSearch: "இணையத் தேடல் இல்லாமல் பதிலளிக்கப்பட்டது",
        .re: "தொடர்பாக: “%@”",
        .source: "%d ஆதாரம்", .sources: "%d ஆதாரங்கள்", .sourcesHeading: "ஆதாரங்கள்",
        .confidence: "நம்பகத்தன்மை", .high: "அதிகம்", .medium: "நடுத்தரம்", .low: "குறைவு", .time: "நேரம்",

        .answering: "பதிலளிக்கிறது", .researching: "தகவல் தேடுகிறது", .unverifiedCard: "உறுதிப்படுத்தப்படாதது: %@",

        .noReliableAnswer: "நம்பகமான பதில் கிடைக்கவில்லை",
        .couldntFinish: "இந்தப் பதிலை முடிக்க முடியவில்லை",
        .searchedNoAnswer: "Theseus தேடியது, ஆனால் நம்பகமான பதில் கிடைக்கவில்லை.",
        .foundNoAnswer: "Theseus-க்கு நம்பகமான பதில் கிடைக்கவில்லை.",
        .cantReachClaude: "Theseus-ஆல் Claude-ஐத் தொடர்புகொள்ள முடியவில்லை. இணைப்பைச் சரிபார்த்து, மீண்டும் கேட்கவும்.",
        .keyNotAccepted: "Claude API விசையை ஏற்கவில்லை. அமைப்புகளில் (Settings) சரிபார்த்து, மீண்டும் கேட்கவும்.",
        .declined: "இந்தக் கேள்விக்குப் பதிலளிக்க Claude மறுத்துவிட்டது.",
        .askAgain: "மீண்டும் கேட்கவும்.",

        // Cards that rest on earlier sessions of a project.
        .fromEarlier: "முந்தைய உரையாடலிலிருந்து", .earlierSessions: "முந்தைய அமர்வுகள்", .episodeNumber: "பகுதி %@",
        .notInEpisodes: "முந்தைய பகுதிகளில் கிடைக்கவில்லை", .notInConversations: "முந்தைய உரையாடல்களில் கிடைக்கவில்லை",
        .notFoundUnread: "கிடைக்கவில்லை, ஆனால் எல்லாவற்றையும் படிக்க முடியவில்லை",
        .notAmongTopics: "தேடிய %@ தலைப்புகளிலும் முக்கியக் கருத்துகளிலும் இது இல்லை.",
        .oneEpisode: "ஒரே பகுதியின்", .severalEpisodes: "%d பகுதிகளின்",
        .oneConversation: "ஒரே உரையாடலின்", .severalConversations: "%d உரையாடல்களின்",
        .couldBeMissed: "போகிற போக்கில் சொன்ன ஒன்று விடுபட்டிருக்கலாம்.",
        .partUnread: "%@: ஒரு பகுதியைப் படிக்க முடியவில்லை, எனவே அது அங்கே இருக்கலாம்.", .andMore: "%@ மற்றும் மேலும் %d",

        .worthChecking: "சரிபார்க்கத் தக்கவை", .notCheckedYet: "இன்னும் சரிபார்க்கப்படவில்லை", .checking: "சரிபார்க்கிறது…",
        .checkedNoAnswer: "சரிபார்க்கப்பட்டது, தெளிவான பதில் இல்லை",
        .check: "சரிபார்க்கவும்", .checkNamed: "சரிபார்க்கவும்: %@", .showAll: "அனைத்து %d-ஐயும் காட்டவும்", .showFewer: "குறைவாகக் காட்டவும்",
        .toCheck: "சரிபார்க்க %d உள்ளன",

        .reasoning: "தர்க்கம்", .doesntFollow: "முடிவு பொருந்தவில்லை", .unstatedAssumption: "சொல்லப்படாத அனுமானம்",
        .conflictsWithEarlier: "முன்பு சொன்னதற்கு முரண்", .numbersDontAddUp: "எண்கள் பொருந்தவில்லை",
        .earlier: "முன்பு", .now: "இப்போது", .reasoningNote: "தர்க்கக் குறிப்பு",

        .agreed: "உடன்பாடு", .contested: "சர்ச்சைக்குரியது", .unresolved: "தீர்வாகவில்லை", .notExplored: "ஆராயப்படவில்லை",
        .discussingNow: "இப்போது விவாதத்தில்", .notDiscussedYet: "இன்னும் விவாதிக்கப்படவில்லை", .offTrack: "தலைப்பிலிருந்து விலகல்",
        .tangent: "கிளைப் பேச்சு",
        .forSide: "ஆதரவு", .against: "எதிர்ப்பு", .openQuestion: "திறந்த கேள்வி", .notRaisedYet: "இன்னும் எழவில்லை",
        .gap: "%d விடுபட்டது", .gaps: "%d விடுபட்டவை",

        .discussion: "விவாதம்", .earlierTopics: "முந்தைய தலைப்புகள்", .speaker: "பேச்சாளர் %d",

        .cardAboutThis: "இதைப் பற்றி ஓர் அட்டை உள்ளது", .claimNotChecked: "உண்மைக் கூற்று, இன்னும் சரிபார்க்கப்படவில்லை",
        .supportedByEvidence: "சான்றுகள் இதற்கு ஆதரவாக உள்ளன", .disputedByEvidence: "சான்றுகள் இதற்கு எதிராக உள்ளன",
        .mixedEvidence: "கலவையான சான்றுகள்",
        .firstSaid: "முதலில் சொன்னது: “%@”",
        .pointFoldedIn: "%d தொடர்புடைய கருத்து இதில் சேர்க்கப்பட்டது", .pointsFoldedIn: "%d தொடர்புடைய கருத்துகள் இதில் சேர்க்கப்பட்டன",
        .checkThisClaim: "இந்தக் கூற்றைச் சரிபார்க்கவும்", .checkThisClaimQuestion: "இந்தக் கூற்றைச் சரிபார்க்கவும்: %@",

        .currentTopic: "இப்போது", .cards: "அட்டைகள்", .earlierTopicsHeading: "முந்தைய தலைப்புகள்",
        .points: "கருத்துகள்", .noPointsYet: "இன்னும் கருத்துகள் இல்லை.", .evidence: "சான்று", .question: "கேள்வி", .point: "கருத்து",
        .discussed: "விவாதிக்கப்பட்டது",
        .showAllPoints: "அனைத்துக் கருத்துகளையும் காட்டவும்", .showAllPointsCount: "அனைத்து %d கருத்துகளையும் காட்டவும்",
        .waitingForTalk: "உரையாடலுக்காகக் காத்திருக்கிறது…", .findingTopic: "தலைப்பைக் கண்டறிகிறது…",
        .noCardsInChat: "இந்த உரையாடலில் அட்டைகள் இல்லை.", .noMap: "வரைபடம் இல்லை",
        .tooShortToMap: "வரைபடம் உருவாக்க இந்த உரையாடல் மிகக் குறுகியது.",

        .minutes: "%d நிமிடம்", .topic: "%d தலைப்பு", .topics: "%d தலைப்புகள்", .checkedCount: "%d சரிபார்க்கப்பட்டன", .aboutCost: "சுமார் $%.2f",
        .pointUnsettled: "%d கருத்து இன்னும் தீர்வாகவில்லை", .pointsUnsettled: "%d கருத்துகள் இன்னும் தீர்வாகவில்லை",
        .questionUnexplored: "யாரும் ஆராயாத %d கேள்வி", .questionsUnexplored: "யாரும் ஆராயாத %d கேள்விகள்",
        .worthPickingUp: ": அடுத்த முறை இவற்றைத் தொடரலாம்.",
        .plannedNotDiscussed: "திட்டமிட்டும் விவாதிக்கப்படாதவை", .checkedDuringTalk: "உரையாடலின்போது சரிபார்க்கப்பட்டவை",
        .reasoningToRevisit: "மறுபரிசீலனைக்குரிய தர்க்கம்", .notExploredItem: "ஆராயப்படவில்லை: %@", .fromLine: "L%d முதல்",
        .nothingMapped: "இந்த அமர்வில் தலைப்புகள் எதுவும் பதிவாகவில்லை.", .noTopicsMapped: "இந்த உரையாடலில் தலைப்புகள் எதுவும் பதிவாகவில்லை.",

        .centralQuestion: "மையக் கேள்வி:", .topicsHeading: "தலைப்புகள்", .tangentLower: "கிளைப் பேச்சு", .offTrackLower: "தலைப்பிலிருந்து விலகல்",
        .plannedNotDiscussedLower: "திட்டமிட்டும் விவாதிக்கப்படாதவை:", .checkedHeading: "சரிபார்க்கப்பட்டவை", .sourceLink: "ஆதாரம்",
        .verdictSupported: "சான்றுகள் ஆதரவாக", .verdictDisputed: "சான்றுகள் எதிராக", .verdictMixed: "கலவையான சான்றுகள்",
        .verdictUnclear: "தெளிவில்லை", .verdictNone: "பொருந்தாது",

        .comma: ", ", .colon: ": ", .semicolon: "; ", .inBrackets: " (%@)", .afterQuote: ". ", .quoted: "“%@”",
    ]

    static let telugu: [SessionText: String] = [
        .factCheck: "వాస్తవ తనిఖీ", .data: "డేటా", .research: "పరిశోధన", .news: "వార్తలు", .definition: "నిర్వచనం", .answer: "సమాధానం",
        .youAsked: "మీ ప్రశ్న",
        .supported: "ఆధారాలు అనుకూలం", .disputed: "ఆధారాలు వ్యతిరేకం", .mixed: "మిశ్రమ ఆధారాలు", .unclear: "అస్పష్టం",

        .couldntVerify: "నిర్ధారించలేకపోయాం: జాగ్రత్తగా తీసుకోండి",
        .noWebSearch: "వెబ్ శోధన లేకుండా సమాధానం ఇచ్చింది",
        .re: "సందర్భం: “%@”",
        .source: "%d మూలం", .sources: "%d మూలాలు", .sourcesHeading: "మూలాలు",
        .confidence: "నమ్మకం", .high: "ఎక్కువ", .medium: "మధ్యస్థం", .low: "తక్కువ", .time: "సమయం",

        .answering: "సమాధానం ఇస్తోంది", .researching: "సమాచారం వెతుకుతోంది", .unverifiedCard: "నిర్ధారించనిది: %@",

        .noReliableAnswer: "నమ్మదగిన సమాధానం దొరకలేదు",
        .couldntFinish: "ఈ సమాధానం పూర్తి కాలేదు",
        .searchedNoAnswer: "Theseus వెతికింది, కానీ నమ్మదగిన సమాధానం దొరకలేదు.",
        .foundNoAnswer: "Theseus కు నమ్మదగిన సమాధానం దొరకలేదు.",
        .cantReachClaude: "Theseus Claude ను సంప్రదించలేకపోయింది. కనెక్షన్ తనిఖీ చేసి, మళ్లీ అడగండి.",
        .keyNotAccepted: "Claude API కీని అంగీకరించలేదు. సెట్టింగ్స్ (Settings) లో తనిఖీ చేసి, మళ్లీ అడగండి.",
        .declined: "ఈ ప్రశ్నకు సమాధానం ఇవ్వడానికి Claude నిరాకరించింది.",
        .askAgain: "మళ్లీ అడగండి.",

        // Cards that rest on earlier sessions of a project.
        .fromEarlier: "ఇంతకుముందు చర్చ నుంచి", .earlierSessions: "మునుపటి చర్చలు", .episodeNumber: "ఎపిసోడ్ %@",
        .notInEpisodes: "మునుపటి ఎపిసోడ్లలో దొరకలేదు", .notInConversations: "మునుపటి సంభాషణల్లో దొరకలేదు",
        .notFoundUnread: "దొరకలేదు, కానీ అంతా చదవడం కుదరలేదు",
        .notAmongTopics: "వెతికిన %@ అంశాల్లో, ముఖ్య పాయింట్లలో ఇది లేదు.",
        .oneEpisode: "ఒకే ఎపిసోడ్", .severalEpisodes: "%d ఎపిసోడ్ల",
        .oneConversation: "ఒకే సంభాషణ", .severalConversations: "%d సంభాషణల",
        .couldBeMissed: "మాటల మధ్యలో అన్న చిన్న విషయం తప్పిపోయి ఉండవచ్చు.",
        .partUnread: "%@: కొంత భాగం చదవడం కుదరలేదు, కాబట్టి అది అక్కడ ఉండవచ్చు.", .andMore: "%@, ఇంకా %d",

        .worthChecking: "తనిఖీ చేయదగినవి", .notCheckedYet: "ఇంకా తనిఖీ చేయలేదు", .checking: "తనిఖీ చేస్తోంది…",
        .checkedNoAnswer: "తనిఖీ చేశాం, స్పష్టమైన సమాధానం లేదు",
        .check: "తనిఖీ చేయండి", .checkNamed: "తనిఖీ చేయండి: %@", .showAll: "మొత్తం %d చూపించండి", .showFewer: "తక్కువ చూపించండి",
        .toCheck: "తనిఖీ చేయాల్సినవి %d",

        .reasoning: "తర్కం", .doesntFollow: "ముగింపు పొసగదు", .unstatedAssumption: "చెప్పని ఊహ",
        .conflictsWithEarlier: "ముందు చెప్పినదానికి విరుద్ధం", .numbersDontAddUp: "సంఖ్యలు సరిపోవడం లేదు",
        .earlier: "ముందు", .now: "ఇప్పుడు", .reasoningNote: "తర్కంపై గమనిక",

        .agreed: "ఏకాభిప్రాయం", .contested: "వివాదాస్పదం", .unresolved: "తేలలేదు", .notExplored: "లోతుగా చర్చించలేదు",
        .discussingNow: "ఇప్పుడు చర్చలో", .notDiscussedYet: "ఇంకా చర్చించలేదు", .offTrack: "దారి తప్పింది", .tangent: "పక్క అంశం",
        .forSide: "అనుకూలం", .against: "వ్యతిరేకం", .openQuestion: "తేలని ప్రశ్న", .notRaisedYet: "ఇంకా ప్రస్తావించలేదు",
        .gap: "%d లోటు", .gaps: "%d లోట్లు",

        .discussion: "చర్చ", .earlierTopics: "మునుపటి అంశాలు", .speaker: "వక్త %d",

        .cardAboutThis: "దీనిపై ఒక కార్డు ఉంది", .claimNotChecked: "వాస్తవ వాదన, ఇంకా తనిఖీ చేయలేదు",
        .supportedByEvidence: "ఆధారాలు దీనికి అనుకూలంగా ఉన్నాయి", .disputedByEvidence: "ఆధారాలు దీనికి వ్యతిరేకంగా ఉన్నాయి",
        .mixedEvidence: "మిశ్రమ ఆధారాలు",
        .firstSaid: "మొదట అన్నది: “%@”",
        .pointFoldedIn: "%d సంబంధిత పాయింట్ ఇందులో కలిపాం", .pointsFoldedIn: "%d సంబంధిత పాయింట్లు ఇందులో కలిపాం",
        .checkThisClaim: "ఈ వాదనను తనిఖీ చేయండి", .checkThisClaimQuestion: "ఈ వాదనను తనిఖీ చేయండి: %@",

        .currentTopic: "ఇప్పుడు", .cards: "కార్డులు", .earlierTopicsHeading: "మునుపటి అంశాలు",
        .points: "పాయింట్లు", .noPointsYet: "ఇంకా పాయింట్లు లేవు.", .evidence: "ఆధారం", .question: "ప్రశ్న", .point: "పాయింట్",
        .discussed: "చర్చించారు",
        .showAllPoints: "అన్ని పాయింట్లు చూపించండి", .showAllPointsCount: "మొత్తం %d పాయింట్లు చూపించండి",
        .waitingForTalk: "సంభాషణ కోసం వేచి ఉంది…", .findingTopic: "అంశాన్ని గుర్తిస్తోంది…",
        .noCardsInChat: "ఈ సంభాషణలో కార్డులు లేవు.", .noMap: "మ్యాప్ లేదు",
        .tooShortToMap: "మ్యాప్ చేయడానికి ఈ సంభాషణ చాలా చిన్నది.",

        .minutes: "%d ని.", .topic: "%d అంశం", .topics: "%d అంశాలు", .checkedCount: "%d తనిఖీ చేశాం", .aboutCost: "సుమారు $%.2f",
        .pointUnsettled: "%d పాయింట్ ఇంకా తేలలేదు", .pointsUnsettled: "%d పాయింట్లు ఇంకా తేలలేదు",
        .questionUnexplored: "ఎవరూ చర్చించని %d ప్రశ్న", .questionsUnexplored: "ఎవరూ చర్చించని %d ప్రశ్నలు",
        .worthPickingUp: ": వచ్చేసారి వీటిని కొనసాగించవచ్చు.",
        .plannedNotDiscussed: "అనుకున్నా చర్చించనివి", .checkedDuringTalk: "సంభాషణలో తనిఖీ చేసినవి",
        .reasoningToRevisit: "మళ్లీ పరిశీలించాల్సిన తర్కం", .notExploredItem: "లోతుగా చర్చించలేదు: %@", .fromLine: "L%d నుంచి",
        .nothingMapped: "ఈ సెషన్ లో ఏ అంశమూ నమోదు కాలేదు.", .noTopicsMapped: "ఈ సంభాషణలో ఏ అంశమూ నమోదు కాలేదు.",

        .centralQuestion: "ప్రధాన ప్రశ్న:", .topicsHeading: "అంశాలు", .tangentLower: "పక్క అంశం", .offTrackLower: "దారి తప్పింది",
        .plannedNotDiscussedLower: "అనుకున్నా చర్చించనివి:", .checkedHeading: "తనిఖీ చేసినవి", .sourceLink: "మూలం",
        .verdictSupported: "ఆధారాలు అనుకూలం", .verdictDisputed: "ఆధారాలు వ్యతిరేకం", .verdictMixed: "మిశ్రమ ఆధారాలు",
        .verdictUnclear: "అస్పష్టం", .verdictNone: "వర్తించదు",

        .comma: ", ", .colon: ": ", .semicolon: "; ", .inBrackets: " (%@)", .afterQuote: ". ", .quoted: "“%@”",
    ]
}
