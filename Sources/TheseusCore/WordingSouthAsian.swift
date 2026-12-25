import Foundation

// The fixed wording of a session (`SessionText`) in Hindi, Urdu, Bengali and Marathi. The other Indian languages
// are in WordingSouthAsian2.swift.
// Written by Claude and not yet read by a native speaker of any of them. The rules are those of the other tables:
// short; a verdict says what the evidence does ("the evidence is for it", "against it"), not that a claim is true or
// false; one wording for every number where the word would otherwise have to agree with it; digits are 0 to 9, as
// the cards and the transcript have them. "Settings" stays in brackets because the app's own screens are in English.

extension SessionText {
    static let hindi: [SessionText: String] = [
        .factCheck: "तथ्य जाँच", .data: "आँकड़े", .research: "शोध", .news: "समाचार", .definition: "परिभाषा", .answer: "उत्तर",
        .youAsked: "आपका सवाल",
        .supported: "प्रमाण पक्ष में", .disputed: "प्रमाण विपक्ष में", .mixed: "मिले-जुले प्रमाण", .unclear: "अस्पष्ट",

        .couldntVerify: "पुष्टि नहीं हो सकी: सावधानी से लें",
        .noWebSearch: "वेब खोज के बिना उत्तर दिया गया",
        .re: "संदर्भ: “%@”",
        .source: "%d स्रोत", .sources: "%d स्रोत", .sourcesHeading: "स्रोत",
        .confidence: "भरोसा", .high: "अधिक", .medium: "मध्यम", .low: "कम", .time: "समय",

        .answering: "उत्तर दिया जा रहा है", .researching: "जानकारी खोजी जा रही है", .unverifiedCard: "अपुष्ट: %@",

        .noReliableAnswer: "कोई भरोसेमंद उत्तर नहीं मिला",
        .couldntFinish: "यह उत्तर पूरा नहीं हो सका",
        .searchedNoAnswer: "Theseus ने खोजा, पर कोई भरोसेमंद उत्तर नहीं मिला।",
        .foundNoAnswer: "Theseus को कोई भरोसेमंद उत्तर नहीं मिला।",
        .cantReachClaude: "Theseus का Claude से संपर्क नहीं हो सका। कनेक्शन जाँचें, फिर दोबारा पूछें।",
        .keyNotAccepted: "Claude ने API कुंजी स्वीकार नहीं की। सेटिंग्स (Settings) में जाँचें, फिर दोबारा पूछें।",
        .declined: "Claude ने इस सवाल का उत्तर देने से मना कर दिया।",
        .askAgain: "दोबारा पूछें।",

        // Cards that rest on earlier sessions of a project.
        .fromEarlier: "पहले की बात", .earlierSessions: "पिछली चर्चाएँ", .episodeNumber: "एपिसोड %@",
        .notInEpisodes: "पिछले एपिसोड में नहीं मिला", .notInConversations: "पिछली बातचीत में नहीं मिला",
        .notFoundUnread: "नहीं मिला, पर सब कुछ पढ़ा नहीं जा सका",
        .notAmongTopics: "%@ के विषयों और मुख्य बिंदुओं में यह नहीं है।",
        .oneEpisode: "खोजे गए एकमात्र एपिसोड", .severalEpisodes: "खोजे गए %d एपिसोड",
        .oneConversation: "खोजी गई एकमात्र बातचीत", .severalConversations: "खोजी गई %d बातचीतों",
        .couldBeMissed: "चलते-चलते कही गई बात छूट सकती है।",
        .partUnread: "%@ का कुछ हिस्सा पढ़ा नहीं जा सका, इसलिए हो सकता है कि यह वहाँ हो।", .andMore: "%@ और %d अन्य",

        .worthChecking: "जाँचने लायक", .notCheckedYet: "अभी जाँचा नहीं गया", .checking: "जाँच हो रही है…",
        .checkedNoAnswer: "जाँचा गया, कोई स्पष्ट उत्तर नहीं",
        .check: "जाँचें", .checkNamed: "जाँचें: %@", .showAll: "सभी %d दिखाएँ", .showFewer: "कम दिखाएँ", .toCheck: "%d जाँचने बाकी",

        .reasoning: "तर्क", .doesntFollow: "निष्कर्ष नहीं निकलता", .unstatedAssumption: "अनकही मान्यता",
        .conflictsWithEarlier: "पहले की बात से विरोधाभास", .numbersDontAddUp: "आँकड़े मेल नहीं खाते",
        .earlier: "पहले", .now: "अब", .reasoningNote: "तर्क पर टिप्पणी",

        .agreed: "सहमति", .contested: "विवादित", .unresolved: "अनसुलझा", .notExplored: "पड़ताल नहीं हुई",
        .discussingNow: "अभी चर्चा में", .notDiscussedYet: "अभी चर्चा नहीं हुई", .offTrack: "विषय से भटकाव", .tangent: "विषयांतर",
        .forSide: "पक्ष में", .against: "विपक्ष में", .openQuestion: "खुला प्रश्न", .notRaisedYet: "अभी नहीं उठा",
        .gap: "%d बात छूटी", .gaps: "%d बातें छूटीं",

        .discussion: "चर्चा", .earlierTopics: "पहले के विषय", .speaker: "वक्ता %d",

        .cardAboutThis: "इस पर एक कार्ड है", .claimNotChecked: "तथ्य का दावा, अभी जाँचा नहीं गया",
        .supportedByEvidence: "प्रमाण इसके पक्ष में हैं", .disputedByEvidence: "प्रमाण इसके विपक्ष में हैं",
        .mixedEvidence: "मिले-जुले प्रमाण",
        .firstSaid: "पहली बार कहा गया: “%@”",
        .pointFoldedIn: "%d संबंधित बिंदु इसमें जोड़ा गया", .pointsFoldedIn: "%d संबंधित बिंदु इसमें जोड़े गए",
        .checkThisClaim: "यह दावा जाँचें", .checkThisClaimQuestion: "यह दावा जाँचें: %@",

        .currentTopic: "अभी", .cards: "कार्ड", .earlierTopicsHeading: "पहले के विषय",
        .points: "बिंदु", .noPointsYet: "अभी कोई बिंदु नहीं।", .evidence: "प्रमाण", .question: "प्रश्न", .point: "बिंदु",
        .discussed: "चर्चा हुई",
        .showAllPoints: "सभी बिंदु दिखाएँ", .showAllPointsCount: "सभी %d बिंदु दिखाएँ",
        .waitingForTalk: "बातचीत का इंतज़ार…", .findingTopic: "विषय पहचाना जा रहा है…",
        .noCardsInChat: "इस बातचीत में कोई कार्ड नहीं।", .noMap: "कोई नक्शा नहीं",
        .tooShortToMap: "यह बातचीत नक्शा बनाने के लिए बहुत छोटी थी।",

        .minutes: "%d मिनट", .topic: "%d विषय", .topics: "%d विषय", .checkedCount: "%d की जाँच हुई", .aboutCost: "लगभग $%.2f",
        .pointUnsettled: "%d बिंदु अब भी अनसुलझा है", .pointsUnsettled: "%d बिंदु अब भी अनसुलझे हैं",
        .questionUnexplored: "%d प्रश्न जिस पर किसी ने बात नहीं की", .questionsUnexplored: "%d प्रश्न जिन पर किसी ने बात नहीं की",
        .worthPickingUp: ": अगली बार इन्हें उठाना ठीक रहेगा।",
        .plannedNotDiscussed: "तय था, पर चर्चा नहीं हुई", .checkedDuringTalk: "बातचीत के दौरान जाँचा गया",
        .reasoningToRevisit: "दोबारा सोचने लायक तर्क", .notExploredItem: "पड़ताल नहीं हुई: %@", .fromLine: "L%d से",
        .nothingMapped: "इस सत्र में कोई विषय दर्ज नहीं हुआ।", .noTopicsMapped: "इस बातचीत में कोई विषय दर्ज नहीं हुआ।",

        .centralQuestion: "मुख्य प्रश्न:", .topicsHeading: "विषय", .tangentLower: "विषयांतर", .offTrackLower: "विषय से भटकाव",
        .plannedNotDiscussedLower: "तय था, पर चर्चा नहीं हुई:", .checkedHeading: "जाँचा गया", .sourceLink: "स्रोत",
        .verdictSupported: "प्रमाण पक्ष में", .verdictDisputed: "प्रमाण विपक्ष में", .verdictMixed: "मिले-जुले प्रमाण",
        .verdictUnclear: "अस्पष्ट", .verdictNone: "लागू नहीं",

        .comma: ", ", .colon: ": ", .semicolon: "; ", .inBrackets: " (%@)", .afterQuote: "। ", .quoted: "“%@”",
    ]

    /// Urdu, written from right to left. The quotation marks are typed closing mark first, as Urdu newspapers set
    /// them, so that they curl the right way round.
    static let urdu: [SessionText: String] = [
        .factCheck: "حقائق کی جانچ", .data: "اعداد و شمار", .research: "تحقیق", .news: "خبریں", .definition: "تعریف", .answer: "جواب",
        .youAsked: "آپ کا سوال",
        .supported: "شواہد حق میں", .disputed: "شواہد خلاف", .mixed: "ملے جلے شواہد", .unclear: "غیر واضح",

        .couldntVerify: "تصدیق نہیں ہو سکی: احتیاط سے لیں",
        .noWebSearch: "ویب تلاش کے بغیر جواب دیا گیا",
        .re: "حوالہ: ”%@“",
        .source: "%d ماخذ", .sources: "%d مآخذ", .sourcesHeading: "مآخذ",
        .confidence: "اعتماد", .high: "زیادہ", .medium: "درمیانہ", .low: "کم", .time: "وقت",

        .answering: "جواب دیا جا رہا ہے", .researching: "معلومات تلاش کی جا رہی ہیں", .unverifiedCard: "غیر مصدقہ: %@",

        .noReliableAnswer: "کوئی قابلِ اعتماد جواب نہیں ملا",
        .couldntFinish: "یہ جواب مکمل نہیں ہو سکا",
        .searchedNoAnswer: "Theseus نے تلاش کیا، مگر کوئی قابلِ اعتماد جواب نہیں ملا۔",
        .foundNoAnswer: "Theseus کو کوئی قابلِ اعتماد جواب نہیں ملا۔",
        .cantReachClaude: "Theseus کا Claude سے رابطہ نہیں ہو سکا۔ کنکشن چیک کریں، پھر دوبارہ پوچھیں۔",
        .keyNotAccepted: "Claude نے API کلید قبول نہیں کی۔ سیٹنگز (Settings) میں چیک کریں، پھر دوبارہ پوچھیں۔",
        .declined: "Claude نے اس سوال کا جواب دینے سے انکار کر دیا۔",
        .askAgain: "دوبارہ پوچھیں۔",

        // Cards that rest on earlier sessions of a project.
        .fromEarlier: "پہلے کی بات", .earlierSessions: "پچھلی نشستیں", .episodeNumber: "قسط %@",
        .notInEpisodes: "پچھلی اقساط میں نہیں ملا", .notInConversations: "پچھلی نشستوں میں نہیں ملا",
        .notFoundUnread: "نہیں ملا، مگر سب کچھ پڑھا نہیں جا سکا",
        .notAmongTopics: "%@ کے موضوعات اور اہم نکات میں یہ نہیں ہے۔",
        .oneEpisode: "تلاش کی گئی واحد قسط", .severalEpisodes: "تلاش کی گئی %d اقساط",
        .oneConversation: "تلاش کی گئی واحد نشست", .severalConversations: "تلاش کی گئی %d نشستوں",
        .couldBeMissed: "سرسری طور پر کہی گئی بات رہ سکتی ہے۔",
        .partUnread: "%@ کا کچھ حصہ پڑھا نہیں جا سکا، اس لیے ممکن ہے یہ وہیں ہو۔", .andMore: "%@ اور %d مزید",

        .worthChecking: "جانچنے کے قابل", .notCheckedYet: "ابھی جانچا نہیں گیا", .checking: "جانچ ہو رہی ہے…",
        .checkedNoAnswer: "جانچا گیا، کوئی واضح جواب نہیں",
        .check: "جانچیں", .checkNamed: "جانچیں: %@", .showAll: "تمام %d دکھائیں", .showFewer: "کم دکھائیں", .toCheck: "%d جانچنا باقی",

        .reasoning: "استدلال", .doesntFollow: "نتیجہ نہیں نکلتا", .unstatedAssumption: "ان کہا مفروضہ",
        .conflictsWithEarlier: "پہلے کی بات سے تضاد", .numbersDontAddUp: "اعداد میل نہیں کھاتے",
        .earlier: "پہلے", .now: "اب", .reasoningNote: "استدلال پر نوٹ",

        .agreed: "اتفاق", .contested: "متنازع", .unresolved: "حل طلب", .notExplored: "زیرِ بحث نہیں آیا",
        .discussingNow: "ابھی زیرِ بحث", .notDiscussedYet: "ابھی بات نہیں ہوئی", .offTrack: "موضوع سے ہٹ کر", .tangent: "ضمنی بات",
        .forSide: "حق میں", .against: "خلاف", .openQuestion: "کھلا سوال", .notRaisedYet: "ابھی نہیں اٹھا",
        .gap: "%d بات رہ گئی", .gaps: "%d باتیں رہ گئیں",

        .discussion: "گفتگو", .earlierTopics: "پہلے کے موضوعات", .speaker: "مقرر %d",

        .cardAboutThis: "اس پر ایک کارڈ موجود ہے", .claimNotChecked: "حقیقت کا دعویٰ، ابھی جانچا نہیں گیا",
        .supportedByEvidence: "شواہد اس کے حق میں ہیں", .disputedByEvidence: "شواہد اس کے خلاف ہیں",
        .mixedEvidence: "ملے جلے شواہد",
        .firstSaid: "پہلی بار کہا گیا: ”%@“",
        .pointFoldedIn: "%d متعلقہ نکتہ اس میں شامل کیا گیا", .pointsFoldedIn: "%d متعلقہ نکات اس میں شامل کیے گئے",
        .checkThisClaim: "یہ دعویٰ جانچیں", .checkThisClaimQuestion: "یہ دعویٰ جانچیں: %@",

        .currentTopic: "ابھی", .cards: "کارڈز", .earlierTopicsHeading: "پہلے کے موضوعات",
        .points: "نکات", .noPointsYet: "ابھی کوئی نکتہ نہیں۔", .evidence: "ثبوت", .question: "سوال", .point: "نکتہ",
        .discussed: "بات ہو چکی",
        .showAllPoints: "تمام نکات دکھائیں", .showAllPointsCount: "تمام %d نکات دکھائیں",
        .waitingForTalk: "گفتگو کا انتظار…", .findingTopic: "موضوع پہچانا جا رہا ہے…",
        .noCardsInChat: "اس گفتگو میں کوئی کارڈ نہیں۔", .noMap: "کوئی نقشہ نہیں",
        .tooShortToMap: "یہ گفتگو نقشہ بنانے کے لیے بہت مختصر تھی۔",

        .minutes: "%d منٹ", .topic: "%d موضوع", .topics: "%d موضوعات", .checkedCount: "%d کی جانچ ہوئی", .aboutCost: "تقریباً $%.2f",
        .pointUnsettled: "%d نکتہ ابھی حل طلب ہے", .pointsUnsettled: "%d نکات ابھی حل طلب ہیں",
        .questionUnexplored: "%d سوال جس پر کسی نے بات نہیں کی", .questionsUnexplored: "%d سوالات جن پر کسی نے بات نہیں کی",
        .worthPickingUp: ": اگلی بار انہیں اٹھانا مناسب ہوگا۔",
        .plannedNotDiscussed: "طے تھا، مگر بات نہیں ہوئی", .checkedDuringTalk: "گفتگو کے دوران جانچا گیا",
        .reasoningToRevisit: "دوبارہ سوچنے کے قابل استدلال", .notExploredItem: "زیرِ بحث نہیں آیا: %@", .fromLine: "L%d سے",
        .nothingMapped: "اس سیشن میں کوئی موضوع درج نہیں ہوا۔", .noTopicsMapped: "اس گفتگو میں کوئی موضوع درج نہیں ہوا۔",

        .centralQuestion: "مرکزی سوال:", .topicsHeading: "موضوعات", .tangentLower: "ضمنی بات", .offTrackLower: "موضوع سے ہٹ کر",
        .plannedNotDiscussedLower: "طے تھا، مگر بات نہیں ہوئی:", .checkedHeading: "جانچا گیا", .sourceLink: "ماخذ",
        .verdictSupported: "شواہد حق میں", .verdictDisputed: "شواہد خلاف", .verdictMixed: "ملے جلے شواہد",
        .verdictUnclear: "غیر واضح", .verdictNone: "لاگو نہیں",

        .comma: "، ", .colon: ": ", .semicolon: "؛ ", .inBrackets: " (%@)", .afterQuote: "۔ ", .quoted: "”%@“",
    ]

    static let bengali: [SessionText: String] = [
        .factCheck: "তথ্য যাচাই", .data: "পরিসংখ্যান", .research: "গবেষণা", .news: "খবর", .definition: "সংজ্ঞা", .answer: "উত্তর",
        .youAsked: "আপনার প্রশ্ন",
        .supported: "প্রমাণ পক্ষে", .disputed: "প্রমাণ বিপক্ষে", .mixed: "মিশ্র প্রমাণ", .unclear: "অস্পষ্ট",

        .couldntVerify: "যাচাই করা যায়নি: সতর্কভাবে নিন",
        .noWebSearch: "ওয়েব অনুসন্ধান ছাড়াই উত্তর দেওয়া হয়েছে",
        .re: "প্রসঙ্গ: “%@”",
        .source: "%dটি সূত্র", .sources: "%dটি সূত্র", .sourcesHeading: "সূত্র",
        .confidence: "আস্থা", .high: "বেশি", .medium: "মাঝারি", .low: "কম", .time: "সময়",

        .answering: "উত্তর দেওয়া হচ্ছে", .researching: "তথ্য খোঁজা হচ্ছে", .unverifiedCard: "যাচাই হয়নি: %@",

        .noReliableAnswer: "নির্ভরযোগ্য কোনো উত্তর পাওয়া যায়নি",
        .couldntFinish: "এই উত্তরটি শেষ করা যায়নি",
        .searchedNoAnswer: "Theseus খুঁজেছে, কিন্তু নির্ভরযোগ্য কোনো উত্তর পায়নি।",
        .foundNoAnswer: "Theseus নির্ভরযোগ্য কোনো উত্তর পায়নি।",
        .cantReachClaude: "Theseus Claude-এর সঙ্গে যোগাযোগ করতে পারেনি। সংযোগ পরীক্ষা করে আবার জিজ্ঞাসা করুন।",
        .keyNotAccepted: "Claude API কী গ্রহণ করেনি। সেটিংসে (Settings) পরীক্ষা করে আবার জিজ্ঞাসা করুন।",
        .declined: "Claude এই প্রশ্নের উত্তর দিতে অস্বীকার করেছে।",
        .askAgain: "আবার জিজ্ঞাসা করুন।",

        // Cards that rest on earlier sessions of a project.
        .fromEarlier: "আগের আলোচনা থেকে", .earlierSessions: "আগের সেশন", .episodeNumber: "পর্ব %@",
        .notInEpisodes: "আগের পর্বগুলোতে পাওয়া যায়নি", .notInConversations: "আগের কথোপকথনে পাওয়া যায়নি",
        .notFoundUnread: "পাওয়া যায়নি, তবে সবটা পড়া যায়নি",
        .notAmongTopics: "খুঁজে দেখা %@ বিষয় ও মূল পয়েন্টগুলোর মধ্যে এটি নেই।",
        .oneEpisode: "একমাত্র পর্বের", .severalEpisodes: "%dটি পর্বের",
        .oneConversation: "একমাত্র কথোপকথনের", .severalConversations: "%dটি কথোপকথনের",
        .couldBeMissed: "প্রসঙ্গক্রমে বলা কোনো কথা বাদ পড়ে থাকতে পারে।",
        .partUnread: "%@-এর কিছু অংশ পড়া যায়নি, তাই সেখানে থাকতে পারে।", .andMore: "%@ এবং আরও %dটি",

        .worthChecking: "যাচাই করার মতো", .notCheckedYet: "এখনও যাচাই হয়নি", .checking: "যাচাই চলছে…",
        .checkedNoAnswer: "যাচাই হয়েছে, স্পষ্ট উত্তর নেই",
        .check: "যাচাই করুন", .checkNamed: "যাচাই করুন: %@", .showAll: "সব %dটি দেখান", .showFewer: "কম দেখান",
        .toCheck: "%dটি যাচাই বাকি",

        .reasoning: "যুক্তি", .doesntFollow: "সিদ্ধান্তটি দাঁড়ায় না", .unstatedAssumption: "অনুক্ত অনুমান",
        .conflictsWithEarlier: "আগের কথার সঙ্গে অসংগতি", .numbersDontAddUp: "সংখ্যা মিলছে না",
        .earlier: "আগে", .now: "এখন", .reasoningNote: "যুক্তি নিয়ে টীকা",

        .agreed: "একমত", .contested: "বিতর্কিত", .unresolved: "অমীমাংসিত", .notExplored: "খতিয়ে দেখা হয়নি",
        .discussingNow: "এখন আলোচনা চলছে", .notDiscussedYet: "এখনও আলোচনা হয়নি", .offTrack: "প্রসঙ্গের বাইরে",
        .tangent: "প্রসঙ্গান্তর",
        .forSide: "পক্ষে", .against: "বিপক্ষে", .openQuestion: "খোলা প্রশ্ন", .notRaisedYet: "এখনও ওঠেনি",
        .gap: "%dটি বিষয় বাদ পড়েছে", .gaps: "%dটি বিষয় বাদ পড়েছে",

        .discussion: "আলোচনা", .earlierTopics: "আগের বিষয়", .speaker: "বক্তা %d",

        .cardAboutThis: "এ নিয়ে একটি কার্ড আছে", .claimNotChecked: "তথ্যগত দাবি, এখনও যাচাই হয়নি",
        .supportedByEvidence: "প্রমাণ এর পক্ষে", .disputedByEvidence: "প্রমাণ এর বিপক্ষে", .mixedEvidence: "মিশ্র প্রমাণ",
        .firstSaid: "প্রথম বলা হয়: “%@”",
        .pointFoldedIn: "%dটি সম্পর্কিত পয়েন্ট এতে যুক্ত হয়েছে", .pointsFoldedIn: "%dটি সম্পর্কিত পয়েন্ট এতে যুক্ত হয়েছে",
        .checkThisClaim: "এই দাবি যাচাই করুন", .checkThisClaimQuestion: "এই দাবি যাচাই করুন: %@",

        .currentTopic: "এখন", .cards: "কার্ড", .earlierTopicsHeading: "আগের বিষয়",
        .points: "পয়েন্ট", .noPointsYet: "এখনও কোনো পয়েন্ট নেই।", .evidence: "প্রমাণ", .question: "প্রশ্ন", .point: "পয়েন্ট",
        .discussed: "আলোচিত",
        .showAllPoints: "সব পয়েন্ট দেখান", .showAllPointsCount: "সব %dটি পয়েন্ট দেখান",
        .waitingForTalk: "কথোপকথনের অপেক্ষায়…", .findingTopic: "বিষয় শনাক্ত করা হচ্ছে…",
        .noCardsInChat: "এই কথোপকথনে কোনো কার্ড নেই।", .noMap: "কোনো মানচিত্র নেই",
        .tooShortToMap: "মানচিত্র তৈরির জন্য এই কথোপকথন খুব ছোট ছিল।",

        .minutes: "%d মিনিট", .topic: "%dটি বিষয়", .topics: "%dটি বিষয়", .checkedCount: "%dটি যাচাই হয়েছে",
        .aboutCost: "প্রায় $%.2f",
        .pointUnsettled: "%dটি পয়েন্ট এখনও অমীমাংসিত", .pointsUnsettled: "%dটি পয়েন্ট এখনও অমীমাংসিত",
        .questionUnexplored: "%dটি প্রশ্ন কেউ খতিয়ে দেখেনি", .questionsUnexplored: "%dটি প্রশ্ন কেউ খতিয়ে দেখেনি",
        .worthPickingUp: ": পরের বার এগুলো তোলা যেতে পারে।",
        .plannedNotDiscussed: "পরিকল্পনায় ছিল, আলোচনা হয়নি", .checkedDuringTalk: "আলোচনার সময় যাচাই করা হয়েছে",
        .reasoningToRevisit: "আবার ভেবে দেখার মতো যুক্তি", .notExploredItem: "খতিয়ে দেখা হয়নি: %@", .fromLine: "L%d থেকে",
        .nothingMapped: "এই সেশনে কোনো বিষয় চিহ্নিত হয়নি।", .noTopicsMapped: "এই কথোপকথনে কোনো বিষয় চিহ্নিত হয়নি।",

        .centralQuestion: "মূল প্রশ্ন:", .topicsHeading: "বিষয়", .tangentLower: "প্রসঙ্গান্তর", .offTrackLower: "প্রসঙ্গের বাইরে",
        .plannedNotDiscussedLower: "পরিকল্পনায় ছিল, আলোচনা হয়নি:", .checkedHeading: "যাচাই করা হয়েছে", .sourceLink: "সূত্র",
        .verdictSupported: "প্রমাণ পক্ষে", .verdictDisputed: "প্রমাণ বিপক্ষে", .verdictMixed: "মিশ্র প্রমাণ",
        .verdictUnclear: "অস্পষ্ট", .verdictNone: "প্রযোজ্য নয়",

        .comma: ", ", .colon: ": ", .semicolon: "; ", .inBrackets: " (%@)", .afterQuote: "। ", .quoted: "“%@”",
    ]

    static let marathi: [SessionText: String] = [
        .factCheck: "तथ्य तपासणी", .data: "आकडेवारी", .research: "संशोधन", .news: "बातम्या", .definition: "व्याख्या", .answer: "उत्तर",
        .youAsked: "तुमचा प्रश्न",
        .supported: "पुरावे बाजूने", .disputed: "पुरावे विरोधात", .mixed: "संमिश्र पुरावे", .unclear: "अस्पष्ट",

        .couldntVerify: "पडताळणी होऊ शकली नाही: सावधपणे घ्या",
        .noWebSearch: "वेब शोधाशिवाय उत्तर दिले",
        .re: "संदर्भ: “%@”",
        .source: "%d स्रोत", .sources: "%d स्रोत", .sourcesHeading: "स्रोत",
        .confidence: "खात्री", .high: "जास्त", .medium: "मध्यम", .low: "कमी", .time: "वेळ",

        .answering: "उत्तर दिले जात आहे", .researching: "माहिती शोधली जात आहे", .unverifiedCard: "पडताळणी नाही: %@",

        .noReliableAnswer: "विश्वासार्ह उत्तर सापडले नाही",
        .couldntFinish: "हे उत्तर पूर्ण होऊ शकले नाही",
        .searchedNoAnswer: "Theseus ने शोध घेतला, पण विश्वासार्ह उत्तर सापडले नाही.",
        .foundNoAnswer: "Theseus ला विश्वासार्ह उत्तर सापडले नाही.",
        .cantReachClaude: "Theseus चा Claude शी संपर्क होऊ शकला नाही. कनेक्शन तपासा आणि पुन्हा विचारा.",
        .keyNotAccepted: "Claude ने API की स्वीकारली नाही. सेटिंग्जमध्ये (Settings) तपासा आणि पुन्हा विचारा.",
        .declined: "Claude ने या प्रश्नाचे उत्तर देण्यास नकार दिला.",
        .askAgain: "पुन्हा विचारा.",

        // Cards that rest on earlier sessions of a project.
        .fromEarlier: "आधीच्या चर्चेतून", .earlierSessions: "आधीची सत्रे", .episodeNumber: "भाग %@",
        .notInEpisodes: "आधीच्या भागांमध्ये आढळले नाही", .notInConversations: "आधीच्या संभाषणांमध्ये आढळले नाही",
        .notFoundUnread: "आढळले नाही, पण सर्व काही वाचता आले नाही",
        .notAmongTopics: "शोधलेल्या %@ विषयांमध्ये आणि मुख्य मुद्द्यांमध्ये हे नाही.",
        .oneEpisode: "एकमेव भागाच्या", .severalEpisodes: "%d भागांच्या",
        .oneConversation: "एकमेव संभाषणाच्या", .severalConversations: "%d संभाषणांच्या",
        .couldBeMissed: "ओझरता उल्लेख निसटू शकतो.",
        .partUnread: "%@ यातील काही भाग वाचता आला नाही, त्यामुळे ते तिथे असू शकते.", .andMore: "%@ आणि आणखी %d",

        .worthChecking: "तपासण्यासारखे", .notCheckedYet: "अजून तपासले नाही", .checking: "तपासणी सुरू आहे…",
        .checkedNoAnswer: "तपासले, स्पष्ट उत्तर नाही",
        .check: "तपासा", .checkNamed: "तपासा: %@", .showAll: "सर्व %d दाखवा", .showFewer: "कमी दाखवा", .toCheck: "%d तपासायचे बाकी",

        .reasoning: "युक्तिवाद", .doesntFollow: "निष्कर्ष निघत नाही", .unstatedAssumption: "न सांगितलेले गृहीतक",
        .conflictsWithEarlier: "आधीच्या विधानाशी विसंगत", .numbersDontAddUp: "आकडे जुळत नाहीत",
        .earlier: "आधी", .now: "आता", .reasoningNote: "युक्तिवादावरील टीप",

        .agreed: "एकमत", .contested: "वादग्रस्त", .unresolved: "अनिर्णित", .notExplored: "खोलात चर्चा नाही",
        .discussingNow: "आता चर्चेत", .notDiscussedYet: "अजून चर्चा नाही", .offTrack: "विषयाबाहेर", .tangent: "विषयांतर",
        .forSide: "बाजूने", .against: "विरोधात", .openQuestion: "खुला प्रश्न", .notRaisedYet: "अजून मांडलेले नाही",
        .gap: "%d मुद्दा राहिला", .gaps: "%d मुद्दे राहिले",

        .discussion: "चर्चा", .earlierTopics: "आधीचे विषय", .speaker: "वक्ता %d",

        .cardAboutThis: "याबद्दल एक कार्ड आहे", .claimNotChecked: "तथ्याचा दावा, अजून तपासलेला नाही",
        .supportedByEvidence: "पुरावे याच्या बाजूने आहेत", .disputedByEvidence: "पुरावे याच्या विरोधात आहेत",
        .mixedEvidence: "संमिश्र पुरावे",
        .firstSaid: "प्रथम म्हटले: “%@”",
        .pointFoldedIn: "%d संबंधित मुद्दा यात जोडला", .pointsFoldedIn: "%d संबंधित मुद्दे यात जोडले",
        .checkThisClaim: "हा दावा तपासा", .checkThisClaimQuestion: "हा दावा तपासा: %@",

        .currentTopic: "आता", .cards: "कार्ड", .earlierTopicsHeading: "आधीचे विषय",
        .points: "मुद्दे", .noPointsYet: "अजून मुद्दे नाहीत.", .evidence: "पुरावा", .question: "प्रश्न", .point: "मुद्दा",
        .discussed: "चर्चा झाली",
        .showAllPoints: "सर्व मुद्दे दाखवा", .showAllPointsCount: "सर्व %d मुद्दे दाखवा",
        .waitingForTalk: "संभाषणाची वाट पाहत आहे…", .findingTopic: "विषय ओळखला जात आहे…",
        .noCardsInChat: "या संभाषणात कार्ड नाहीत.", .noMap: "नकाशा नाही",
        .tooShortToMap: "नकाशा तयार करण्यासाठी हे संभाषण फार लहान होते.",

        .minutes: "%d मिनिटे", .topic: "%d विषय", .topics: "%d विषय", .checkedCount: "%d ची तपासणी", .aboutCost: "सुमारे $%.2f",
        .pointUnsettled: "%d मुद्दा अजून अनिर्णित आहे", .pointsUnsettled: "%d मुद्दे अजून अनिर्णित आहेत",
        .questionUnexplored: "%d प्रश्न ज्यावर कोणीच बोलले नाही", .questionsUnexplored: "%d प्रश्न ज्यांवर कोणीच बोलले नाही",
        .worthPickingUp: ": पुढच्या वेळी हे घेण्यासारखे आहेत.",
        .plannedNotDiscussed: "ठरले होते, पण चर्चा झाली नाही", .checkedDuringTalk: "चर्चेदरम्यान तपासलेले",
        .reasoningToRevisit: "पुन्हा विचार करण्यासारखे युक्तिवाद", .notExploredItem: "खोलात चर्चा नाही: %@", .fromLine: "L%d पासून",
        .nothingMapped: "या सत्रात कोणतेही विषय नोंदले गेले नाहीत.", .noTopicsMapped: "या संभाषणात कोणतेही विषय नोंदले गेले नाहीत.",

        .centralQuestion: "मुख्य प्रश्न:", .topicsHeading: "विषय", .tangentLower: "विषयांतर", .offTrackLower: "विषयाबाहेर",
        .plannedNotDiscussedLower: "ठरले होते, पण चर्चा झाली नाही:", .checkedHeading: "तपासलेले", .sourceLink: "स्रोत",
        .verdictSupported: "पुरावे बाजूने", .verdictDisputed: "पुरावे विरोधात", .verdictMixed: "संमिश्र पुरावे",
        .verdictUnclear: "अस्पष्ट", .verdictNone: "लागू नाही",

        .comma: ", ", .colon: ": ", .semicolon: "; ", .inBrackets: " (%@)", .afterQuote: ". ", .quoted: "“%@”",
    ]
}
