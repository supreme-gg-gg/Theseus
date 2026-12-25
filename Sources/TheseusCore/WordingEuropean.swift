import Foundation

// The fixed wording of a session (`SessionText`) in German, Spanish, French, Italian and Portuguese.
// Written by Claude and not yet read by a native speaker of any of them. The rules they follow, as in the Chinese
// table: short, because most sit on one line of a card or a map node; a verdict says what the evidence does, not
// that a claim is true or false; no form of address where one can be avoided; a count that has one wording for
// every number ("%d verif.") where the language would otherwise need the word to agree with it.
// Regions share a table: Spanish and French are worded to read the same in every region offered.

extension SessionText {
    static let german: [SessionText: String] = [
        .factCheck: "Faktencheck", .data: "Daten", .research: "Recherche", .news: "Nachrichten", .definition: "Definition",
        .answer: "Antwort", .youAsked: "Nachgefragt",
        .supported: "Belege dafür", .disputed: "Belege dagegen", .mixed: "Gemischte Belege", .unclear: "Unklar",

        .couldntVerify: "Nicht überprüft: mit Vorsicht behandeln",
        .noWebSearch: "Ohne Websuche beantwortet",
        .re: "Zu: „%@“",
        .source: "%d Quelle", .sources: "%d Quellen", .sourcesHeading: "Quellen",
        .confidence: "Sicherheit", .high: "Hoch", .medium: "Mittel", .low: "Gering", .time: "Zeit",

        .answering: "Wird beantwortet", .researching: "Wird recherchiert", .unverifiedCard: "Nicht überprüft: %@",

        .noReliableAnswer: "Keine verlässliche Antwort gefunden",
        .couldntFinish: "Diese Antwort ließ sich nicht abschließen",
        .searchedNoAnswer: "Theseus hat gesucht, aber keine vertrauenswürdige Antwort gefunden.",
        .foundNoAnswer: "Theseus hat keine vertrauenswürdige Antwort gefunden.",
        .cantReachClaude: "Theseus konnte Claude nicht erreichen. Verbindung prüfen, dann noch einmal fragen.",
        .keyNotAccepted: "Claude hat den API-Schlüssel nicht akzeptiert. In den Einstellungen (Settings) prüfen, dann noch einmal fragen.",
        .declined: "Claude hat es abgelehnt, diese Frage zu beantworten.",
        .askAgain: "Noch einmal fragen.",

        // Cards that rest on earlier sessions of a project.
        .fromEarlier: "Von früher", .earlierSessions: "Frühere Gespräche", .episodeNumber: "Folge %@",
        .notInEpisodes: "In früheren Folgen nicht gefunden", .notInConversations: "In früheren Gesprächen nicht gefunden",
        .notFoundUnread: "Nicht gefunden, aber nicht alles war lesbar",
        .notAmongTopics: "Unter den Themen und Hauptpunkten %@ kommt es nicht vor.",
        .oneEpisode: "der einen durchsuchten Folge", .severalEpisodes: "der %d durchsuchten Folgen",
        .oneConversation: "des einen durchsuchten Gesprächs", .severalConversations: "der %d durchsuchten Gespräche",
        .couldBeMissed: "Eine beiläufige Bemerkung kann dabei fehlen.",
        .partUnread: "Ein Teil von %@ war nicht lesbar, es könnte also dort stehen.", .andMore: "%@ und %d weitere",

        .worthChecking: "Prüfenswert", .notCheckedYet: "Noch nicht geprüft", .checking: "Wird geprüft …",
        .checkedNoAnswer: "Geprüft, keine klare Antwort",
        .check: "Prüfen", .checkNamed: "Prüfen: %@", .showAll: "Alle %d anzeigen", .showFewer: "Weniger anzeigen",
        .toCheck: "%d zu prüfen",

        .reasoning: "Argumentation", .doesntFollow: "Folgt nicht daraus", .unstatedAssumption: "Unausgesprochene Annahme",
        .conflictsWithEarlier: "Widerspricht Früherem", .numbersDontAddUp: "Zahlen gehen nicht auf",
        .earlier: "Zuvor", .now: "Jetzt", .reasoningNote: "Hinweis zur Argumentation",

        .agreed: "Einig", .contested: "Strittig", .unresolved: "Ungeklärt", .notExplored: "Nicht vertieft",
        .discussingNow: "Wird gerade besprochen", .notDiscussedYet: "Noch nicht besprochen", .offTrack: "Abgeschweift",
        .tangent: "Exkurs",
        .forSide: "Dafür", .against: "Dagegen", .openQuestion: "Offene Frage", .notRaisedYet: "Noch nicht angesprochen",
        .gap: "%d Lücke", .gaps: "%d Lücken",

        .discussion: "Diskussion", .earlierTopics: "Frühere Themen", .speaker: "Sprecher %d",

        .cardAboutThis: "Dazu gibt es eine Karte", .claimNotChecked: "Tatsachenbehauptung, noch nicht geprüft",
        .supportedByEvidence: "Belege sprechen dafür", .disputedByEvidence: "Belege sprechen dagegen",
        .mixedEvidence: "Gemischte Belege",
        .firstSaid: "Zuerst gesagt: „%@“",
        .pointFoldedIn: "%d verwandter Punkt zusammengeführt", .pointsFoldedIn: "%d verwandte Punkte zusammengeführt",
        .checkThisClaim: "Diese Behauptung prüfen", .checkThisClaimQuestion: "Diese Behauptung prüfen: %@",

        .currentTopic: "Jetzt", .cards: "Karten", .earlierTopicsHeading: "Frühere Themen",
        .points: "Punkte", .noPointsYet: "Noch keine Punkte.", .evidence: "Beleg", .question: "Frage", .point: "Punkt",
        .discussed: "Besprochen",
        .showAllPoints: "Alle Punkte anzeigen", .showAllPointsCount: "Alle %d Punkte anzeigen",
        .waitingForTalk: "Warten auf das Gespräch …", .findingTopic: "Thema wird ermittelt …",
        .noCardsInChat: "Keine Karten in diesem Gespräch.", .noMap: "Keine Themenübersicht",
        .tooShortToMap: "Dieses Gespräch war zu kurz für eine Themenübersicht.",

        .minutes: "%d Min.", .topic: "%d Thema", .topics: "%d Themen", .checkedCount: "%d geprüft", .aboutCost: "etwa %.2f $",
        .pointUnsettled: "%d Punkt ist noch ungeklärt", .pointsUnsettled: "%d Punkte sind noch ungeklärt",
        .questionUnexplored: "%d Frage, der niemand nachgegangen ist",
        .questionsUnexplored: "%d Fragen, denen niemand nachgegangen ist",
        .worthPickingUp: ": beim nächsten Mal wieder aufgreifen.",
        .plannedNotDiscussed: "Geplant, aber nicht besprochen", .checkedDuringTalk: "Im Gespräch geprüft",
        .reasoningToRevisit: "Argumentation zum Überdenken", .notExploredItem: "Nicht vertieft: %@", .fromLine: "ab L%d",
        .nothingMapped: "In dieser Sitzung wurden keine Themen erfasst.",
        .noTopicsMapped: "In diesem Gespräch wurden keine Themen erfasst.",

        .centralQuestion: "Zentrale Frage:", .topicsHeading: "Themen", .tangentLower: "Exkurs", .offTrackLower: "abgeschweift",
        .plannedNotDiscussedLower: "Geplant, aber nicht besprochen:", .checkedHeading: "Geprüft", .sourceLink: "Quelle",
        .verdictSupported: "Belege dafür", .verdictDisputed: "Belege dagegen", .verdictMixed: "gemischte Belege",
        .verdictUnclear: "unklar", .verdictNone: "entfällt",

        .comma: ", ", .colon: ": ", .semicolon: "; ", .inBrackets: " (%@)", .afterQuote: ". ", .quoted: "„%@“",
    ]

    /// Spanish for Spain, Mexico, Chile and the United States alike: “…” rather than «…», and the cost in USD,
    /// since "$" is also the peso.
    static let spanish: [SessionText: String] = [
        .factCheck: "Verificación de datos", .data: "Datos", .research: "Investigación", .news: "Noticias",
        .definition: "Definición", .answer: "Respuesta", .youAsked: "Tu pregunta",
        .supported: "Evidencia a favor", .disputed: "Evidencia en contra", .mixed: "Evidencia dividida", .unclear: "Poco claro",

        .couldntVerify: "Sin verificar: tomar con cautela",
        .noWebSearch: "Respondido sin búsqueda web",
        .re: "Sobre: “%@”",
        .source: "%d fuente", .sources: "%d fuentes", .sourcesHeading: "Fuentes",
        .confidence: "Certeza", .high: "Alta", .medium: "Media", .low: "Baja", .time: "Hora",

        .answering: "Respondiendo", .researching: "Investigando", .unverifiedCard: "Sin verificar: %@",

        .noReliableAnswer: "No se encontró una respuesta fiable",
        .couldntFinish: "No se pudo terminar esta respuesta",
        .searchedNoAnswer: "Theseus buscó, pero no encontró una respuesta fiable.",
        .foundNoAnswer: "Theseus no encontró una respuesta fiable.",
        .cantReachClaude: "Theseus no pudo conectar con Claude. Revisa la conexión y vuelve a preguntar.",
        .keyNotAccepted: "Claude no aceptó la clave de API. Revísala en Ajustes (Settings) y vuelve a preguntar.",
        .declined: "Claude declinó responder a esta pregunta.",
        .askAgain: "Vuelve a preguntar.",

        // Cards that rest on earlier sessions of a project.
        .fromEarlier: "De antes", .earlierSessions: "Sesiones anteriores", .episodeNumber: "Ep. %@",
        .notInEpisodes: "No aparece en episodios anteriores", .notInConversations: "No aparece en conversaciones anteriores",
        .notFoundUnread: "No aparece, pero no se pudo leer todo",
        .notAmongTopics: "No está entre los temas y puntos principales %@.",
        .oneEpisode: "del único episodio revisado", .severalEpisodes: "de los %d episodios revisados",
        .oneConversation: "de la única conversación revisada", .severalConversations: "de las %d conversaciones revisadas",
        .couldBeMissed: "Un comentario de pasada puede haberse escapado.",
        .partUnread: "Parte de %@ no se pudo leer, así que podría estar ahí.", .andMore: "%@ y %d más",

        .worthChecking: "Vale la pena verificar", .notCheckedYet: "Aún sin verificar", .checking: "Verificando…",
        .checkedNoAnswer: "Verificado, sin respuesta clara",
        .check: "Verificar", .checkNamed: "Verificar: %@", .showAll: "Mostrar todo (%d)", .showFewer: "Mostrar menos",
        .toCheck: "%d por verificar",

        .reasoning: "Razonamiento", .doesntFollow: "No se sigue", .unstatedAssumption: "Supuesto implícito",
        .conflictsWithEarlier: "Contradice lo anterior", .numbersDontAddUp: "Las cifras no cuadran",
        .earlier: "Antes", .now: "Ahora", .reasoningNote: "Nota de razonamiento",

        .agreed: "De acuerdo", .contested: "En disputa", .unresolved: "Sin resolver", .notExplored: "Sin explorar",
        .discussingNow: "En discusión", .notDiscussedYet: "Aún sin tratar", .offTrack: "Fuera de tema", .tangent: "Digresión",
        .forSide: "A favor", .against: "En contra", .openQuestion: "Pregunta abierta", .notRaisedYet: "Aún sin plantear",
        .gap: "%d sin plantear", .gaps: "%d sin plantear",

        .discussion: "Discusión", .earlierTopics: "Temas anteriores", .speaker: "Hablante %d",

        .cardAboutThis: "Hay una tarjeta sobre esto", .claimNotChecked: "Afirmación factual, aún sin verificar",
        .supportedByEvidence: "La evidencia lo respalda", .disputedByEvidence: "La evidencia lo contradice",
        .mixedEvidence: "Evidencia dividida",
        .firstSaid: "Dicho por primera vez: “%@”",
        .pointFoldedIn: "%d punto relacionado integrado", .pointsFoldedIn: "%d puntos relacionados integrados",
        .checkThisClaim: "Verificar esta afirmación", .checkThisClaimQuestion: "Verificar esta afirmación: %@",

        .currentTopic: "Ahora", .cards: "Tarjetas", .earlierTopicsHeading: "Temas anteriores",
        .points: "Puntos", .noPointsYet: "Aún no hay puntos.", .evidence: "Evidencia", .question: "Pregunta", .point: "Punto",
        .discussed: "Tratado",
        .showAllPoints: "Mostrar todos los puntos", .showAllPointsCount: "Mostrar los %d puntos",
        .waitingForTalk: "Esperando la conversación…", .findingTopic: "Buscando el tema…",
        .noCardsInChat: "No hay tarjetas en esta conversación.", .noMap: "Sin mapa",
        .tooShortToMap: "Esta conversación fue demasiado corta para hacer un mapa.",

        .minutes: "%d min", .topic: "%d tema", .topics: "%d temas", .checkedCount: "%d verif.", .aboutCost: "aprox. %.2f USD",
        .pointUnsettled: "%d punto sigue sin resolver", .pointsUnsettled: "%d puntos siguen sin resolver",
        .questionUnexplored: "%d pregunta que nadie exploró", .questionsUnexplored: "%d preguntas que nadie exploró",
        .worthPickingUp: ": conviene retomarlo la próxima vez.",
        .plannedNotDiscussed: "Previsto pero no tratado", .checkedDuringTalk: "Verificado durante la conversación",
        .reasoningToRevisit: "Razonamientos para revisar", .notExploredItem: "Sin explorar: %@", .fromLine: "desde L%d",
        .nothingMapped: "No se registraron temas en esta sesión.",
        .noTopicsMapped: "No se registraron temas en esta conversación.",

        .centralQuestion: "Pregunta central:", .topicsHeading: "Temas", .tangentLower: "digresión", .offTrackLower: "fuera de tema",
        .plannedNotDiscussedLower: "Previsto pero no tratado:", .checkedHeading: "Verificado", .sourceLink: "fuente",
        .verdictSupported: "evidencia a favor", .verdictDisputed: "evidencia en contra", .verdictMixed: "evidencia dividida",
        .verdictUnclear: "poco claro", .verdictNone: "no aplica",

        .comma: ", ", .colon: ": ", .semicolon: "; ", .inBrackets: " (%@)", .afterQuote: ". ", .quoted: "“%@”",
    ]

    /// French for France, Belgium, Switzerland and Canada alike. A no-break space stands before a colon and a
    /// semicolon and inside « », as French is set.
    static let french: [SessionText: String] = [
        .factCheck: "Vérification des faits", .data: "Données", .research: "Recherche", .news: "Actualités",
        .definition: "Définition", .answer: "Réponse", .youAsked: "Votre question",
        .supported: "Preuves à l’appui", .disputed: "Preuves contraires", .mixed: "Preuves contrastées", .unclear: "Incertain",

        .couldntVerify: "Non vérifié\u{00A0}: à prendre avec prudence",
        .noWebSearch: "Réponse sans recherche web",
        .re: "À propos de\u{00A0}: «\u{00A0}%@\u{00A0}»",
        .source: "%d source", .sources: "%d sources", .sourcesHeading: "Sources",
        .confidence: "Certitude", .high: "Élevée", .medium: "Moyenne", .low: "Faible", .time: "Heure",

        .answering: "Réponse en cours", .researching: "Recherche en cours", .unverifiedCard: "Non vérifié\u{00A0}: %@",

        .noReliableAnswer: "Aucune réponse fiable trouvée",
        .couldntFinish: "Cette réponse n’a pas pu être terminée",
        .searchedNoAnswer: "Theseus a cherché sans trouver de réponse digne de confiance.",
        .foundNoAnswer: "Theseus n’a pas trouvé de réponse digne de confiance.",
        .cantReachClaude: "Theseus n’a pas pu joindre Claude. Vérifiez la connexion, puis reposez la question.",
        .keyNotAccepted: "Claude n’a pas accepté la clé API. Vérifiez-la dans les réglages (Settings), puis reposez la question.",
        .declined: "Claude a refusé de répondre à cette question.",
        .askAgain: "Reposez la question.",

        // Cards that rest on earlier sessions of a project.
        .fromEarlier: "Précédemment", .earlierSessions: "Sessions précédentes", .episodeNumber: "Ép. %@",
        .notInEpisodes: "Introuvable dans les épisodes précédents", .notInConversations: "Introuvable dans les conversations précédentes",
        .notFoundUnread: "Introuvable, mais tout n’a pas pu être lu",
        .notAmongTopics: "Ce n’est pas parmi les sujets et points principaux %@.",
        .oneEpisode: "du seul épisode consulté", .severalEpisodes: "des %d épisodes consultés",
        .oneConversation: "de la seule conversation consultée", .severalConversations: "des %d conversations consultées",
        .couldBeMissed: "Une remarque faite en passant peut avoir échappé.",
        .partUnread: "Une partie de %@ n’a pas pu être lue, cela pourrait donc s’y trouver.", .andMore: "%@ et %d autres",

        .worthChecking: "À vérifier", .notCheckedYet: "Pas encore vérifié", .checking: "Vérification…",
        .checkedNoAnswer: "Vérifié, pas de réponse claire",
        .check: "Vérifier", .checkNamed: "Vérifier\u{00A0}: %@", .showAll: "Tout afficher (%d)", .showFewer: "Afficher moins",
        .toCheck: "%d à vérifier",

        .reasoning: "Raisonnement", .doesntFollow: "La conclusion ne suit pas", .unstatedAssumption: "Hypothèse implicite",
        .conflictsWithEarlier: "Contredit ce qui précède", .numbersDontAddUp: "Les chiffres ne concordent pas",
        .earlier: "Plus tôt", .now: "Maintenant", .reasoningNote: "Note sur le raisonnement",

        .agreed: "Accord", .contested: "Contesté", .unresolved: "Non résolu", .notExplored: "Non exploré",
        .discussingNow: "En discussion", .notDiscussedYet: "Pas encore abordé", .offTrack: "Hors sujet", .tangent: "Digression",
        .forSide: "Pour", .against: "Contre", .openQuestion: "Question ouverte", .notRaisedYet: "Pas encore soulevé",
        .gap: "%d lacune", .gaps: "%d lacunes",

        .discussion: "Discussion", .earlierTopics: "Sujets précédents", .speaker: "Intervenant %d",

        .cardAboutThis: "Une fiche existe à ce sujet", .claimNotChecked: "Affirmation factuelle, pas encore vérifiée",
        .supportedByEvidence: "Les preuves vont dans ce sens", .disputedByEvidence: "Les preuves vont à l’encontre",
        .mixedEvidence: "Preuves contrastées",
        .firstSaid: "Dit pour la première fois\u{00A0}: «\u{00A0}%@\u{00A0}»",
        .pointFoldedIn: "%d point connexe intégré", .pointsFoldedIn: "%d points connexes intégrés",
        .checkThisClaim: "Vérifier cette affirmation", .checkThisClaimQuestion: "Vérifier cette affirmation\u{00A0}: %@",

        .currentTopic: "En ce moment", .cards: "Fiches", .earlierTopicsHeading: "Sujets précédents",
        .points: "Points", .noPointsYet: "Aucun point pour l’instant.", .evidence: "Preuve", .question: "Question",
        .point: "Point", .discussed: "Abordé",
        .showAllPoints: "Afficher tous les points", .showAllPointsCount: "Afficher les %d points",
        .waitingForTalk: "En attente de la conversation…", .findingTopic: "Recherche du sujet…",
        .noCardsInChat: "Aucune fiche dans cette conversation.", .noMap: "Pas de carte",
        .tooShortToMap: "Cette conversation était trop courte pour en faire une carte.",

        .minutes: "%d min", .topic: "%d sujet", .topics: "%d sujets", .checkedCount: "%d vérif.", .aboutCost: "environ %.2f\u{00A0}$",
        .pointUnsettled: "%d point reste en suspens", .pointsUnsettled: "%d points restent en suspens",
        .questionUnexplored: "%d question que personne n’a explorée",
        .questionsUnexplored: "%d questions que personne n’a explorées",
        .worthPickingUp: "\u{00A0}: à reprendre la prochaine fois.",
        .plannedNotDiscussed: "Prévu mais non abordé", .checkedDuringTalk: "Vérifié pendant la discussion",
        .reasoningToRevisit: "Raisonnements à revoir", .notExploredItem: "Non exploré\u{00A0}: %@", .fromLine: "à partir de L%d",
        .nothingMapped: "Aucun sujet n’a été relevé pendant cette session.",
        .noTopicsMapped: "Aucun sujet n’a été relevé dans cette conversation.",

        .centralQuestion: "Question centrale\u{00A0}:", .topicsHeading: "Sujets", .tangentLower: "digression",
        .offTrackLower: "hors sujet",
        .plannedNotDiscussedLower: "Prévu mais non abordé\u{00A0}:", .checkedHeading: "Vérifié", .sourceLink: "source",
        .verdictSupported: "preuves à l’appui", .verdictDisputed: "preuves contraires", .verdictMixed: "preuves contrastées",
        .verdictUnclear: "incertain", .verdictNone: "sans objet",

        .comma: ", ", .colon: "\u{00A0}: ", .semicolon: "\u{00A0}; ", .inBrackets: " (%@)", .afterQuote: ". ",
        .quoted: "«\u{00A0}%@\u{00A0}»",
    ]

    static let italian: [SessionText: String] = [
        .factCheck: "Verifica dei fatti", .data: "Dati", .research: "Ricerca", .news: "Notizie", .definition: "Definizione",
        .answer: "Risposta", .youAsked: "La tua domanda",
        .supported: "Prove a favore", .disputed: "Prove contrarie", .mixed: "Prove contrastanti", .unclear: "Non chiaro",

        .couldntVerify: "Non verificato: prendere con cautela",
        .noWebSearch: "Risposta senza ricerca web",
        .re: "A proposito di: “%@”",
        .source: "%d fonte", .sources: "%d fonti", .sourcesHeading: "Fonti",
        .confidence: "Certezza", .high: "Alta", .medium: "Media", .low: "Bassa", .time: "Ora",

        .answering: "Risposta in corso", .researching: "Ricerca in corso", .unverifiedCard: "Non verificato: %@",

        .noReliableAnswer: "Nessuna risposta affidabile trovata",
        .couldntFinish: "Non è stato possibile completare questa risposta",
        .searchedNoAnswer: "Theseus ha cercato, ma non ha trovato una risposta affidabile.",
        .foundNoAnswer: "Theseus non ha trovato una risposta affidabile.",
        .cantReachClaude: "Theseus non è riuscito a raggiungere Claude. Controlla la connessione, poi chiedi di nuovo.",
        .keyNotAccepted: "Claude non ha accettato la chiave API. Controllala nelle impostazioni (Settings), poi chiedi di nuovo.",
        .declined: "Claude ha rifiutato di rispondere a questa domanda.",
        .askAgain: "Chiedi di nuovo.",

        // Cards that rest on earlier sessions of a project.
        .fromEarlier: "In precedenza", .earlierSessions: "Sessioni precedenti", .episodeNumber: "Ep. %@",
        .notInEpisodes: "Non trovato negli episodi precedenti", .notInConversations: "Non trovato nelle conversazioni precedenti",
        .notFoundUnread: "Non trovato, ma non si è potuto leggere tutto",
        .notAmongTopics: "Non è tra gli argomenti e i punti principali %@.",
        .oneEpisode: "dell’unico episodio esaminato", .severalEpisodes: "dei %d episodi esaminati",
        .oneConversation: "dell’unica conversazione esaminata", .severalConversations: "delle %d conversazioni esaminate",
        .couldBeMissed: "Un accenno di passaggio può essere sfuggito.",
        .partUnread: "Parte di %@ non si è potuta leggere, quindi potrebbe essere lì.", .andMore: "%@ e altri %d",

        .worthChecking: "Da verificare", .notCheckedYet: "Non ancora verificato", .checking: "Verifica in corso…",
        .checkedNoAnswer: "Verificato, nessuna risposta chiara",
        .check: "Verifica", .checkNamed: "Verifica: %@", .showAll: "Mostra tutti (%d)", .showFewer: "Mostra meno",
        .toCheck: "%d da verificare",

        .reasoning: "Ragionamento", .doesntFollow: "Non ne consegue", .unstatedAssumption: "Presupposto implicito",
        .conflictsWithEarlier: "Contraddice quanto detto prima", .numbersDontAddUp: "I conti non tornano",
        .earlier: "Prima", .now: "Ora", .reasoningNote: "Nota sul ragionamento",

        .agreed: "D’accordo", .contested: "Controverso", .unresolved: "Irrisolto", .notExplored: "Non approfondito",
        .discussingNow: "In discussione", .notDiscussedYet: "Non ancora discusso", .offTrack: "Fuori tema",
        .tangent: "Digressione",
        .forSide: "A favore", .against: "Contro", .openQuestion: "Domanda aperta", .notRaisedYet: "Non ancora sollevato",
        .gap: "%d lacuna", .gaps: "%d lacune",

        .discussion: "Discussione", .earlierTopics: "Argomenti precedenti", .speaker: "Interlocutore %d",

        .cardAboutThis: "C’è una scheda su questo", .claimNotChecked: "Affermazione fattuale, non ancora verificata",
        .supportedByEvidence: "Le prove sono a favore", .disputedByEvidence: "Le prove sono contrarie",
        .mixedEvidence: "Prove contrastanti",
        .firstSaid: "Detto per la prima volta: “%@”",
        .pointFoldedIn: "%d punto correlato incluso", .pointsFoldedIn: "%d punti correlati inclusi",
        .checkThisClaim: "Verifica questa affermazione", .checkThisClaimQuestion: "Verifica questa affermazione: %@",

        .currentTopic: "Adesso", .cards: "Schede", .earlierTopicsHeading: "Argomenti precedenti",
        .points: "Punti", .noPointsYet: "Ancora nessun punto.", .evidence: "Prova", .question: "Domanda", .point: "Punto",
        .discussed: "Discusso",
        .showAllPoints: "Mostra tutti i punti", .showAllPointsCount: "Mostra tutti i %d punti",
        .waitingForTalk: "In attesa della conversazione…", .findingTopic: "Ricerca dell’argomento…",
        .noCardsInChat: "Nessuna scheda in questa conversazione.", .noMap: "Nessuna mappa",
        .tooShortToMap: "Questa conversazione era troppo breve per farne una mappa.",

        .minutes: "%d min", .topic: "%d argomento", .topics: "%d argomenti", .checkedCount: "%d verif.", .aboutCost: "circa %.2f $",
        .pointUnsettled: "%d punto è ancora in sospeso", .pointsUnsettled: "%d punti sono ancora in sospeso",
        .questionUnexplored: "%d domanda che nessuno ha approfondito",
        .questionsUnexplored: "%d domande che nessuno ha approfondito",
        .worthPickingUp: ": da riprendere la prossima volta.",
        .plannedNotDiscussed: "Previsto ma non discusso", .checkedDuringTalk: "Verificato durante la discussione",
        .reasoningToRevisit: "Ragionamenti da rivedere", .notExploredItem: "Non approfondito: %@", .fromLine: "da L%d",
        .nothingMapped: "Nessun argomento rilevato in questa sessione.",
        .noTopicsMapped: "Nessun argomento rilevato in questa conversazione.",

        .centralQuestion: "Domanda centrale:", .topicsHeading: "Argomenti", .tangentLower: "digressione",
        .offTrackLower: "fuori tema",
        .plannedNotDiscussedLower: "Previsto ma non discusso:", .checkedHeading: "Verificato", .sourceLink: "fonte",
        .verdictSupported: "prove a favore", .verdictDisputed: "prove contrarie", .verdictMixed: "prove contrastanti",
        .verdictUnclear: "non chiaro", .verdictNone: "non applicabile",

        .comma: ", ", .colon: ": ", .semicolon: "; ", .inBrackets: " (%@)", .afterQuote: ". ", .quoted: "“%@”",
    ]

    /// Portuguese as written in Brazil.
    static let portuguese: [SessionText: String] = [
        .factCheck: "Checagem de fatos", .data: "Dados", .research: "Pesquisa", .news: "Notícias", .definition: "Definição",
        .answer: "Resposta", .youAsked: "Sua pergunta",
        .supported: "Evidências a favor", .disputed: "Evidências contra", .mixed: "Evidências divididas", .unclear: "Incerto",

        .couldntVerify: "Não verificado: tratar com cautela",
        .noWebSearch: "Respondido sem busca na web",
        .re: "Sobre: “%@”",
        .source: "%d fonte", .sources: "%d fontes", .sourcesHeading: "Fontes",
        .confidence: "Certeza", .high: "Alta", .medium: "Média", .low: "Baixa", .time: "Hora",

        .answering: "Respondendo", .researching: "Pesquisando", .unverifiedCard: "Não verificado: %@",

        .noReliableAnswer: "Nenhuma resposta confiável encontrada",
        .couldntFinish: "Não foi possível concluir esta resposta",
        .searchedNoAnswer: "O Theseus pesquisou, mas não encontrou uma resposta confiável.",
        .foundNoAnswer: "O Theseus não encontrou uma resposta confiável.",
        .cantReachClaude: "O Theseus não conseguiu se conectar ao Claude. Verifique a conexão e pergunte de novo.",
        .keyNotAccepted: "O Claude não aceitou a chave de API. Verifique-a nos Ajustes (Settings) e pergunte de novo.",
        .declined: "O Claude se recusou a responder a esta pergunta.",
        .askAgain: "Pergunte de novo.",

        // Cards that rest on earlier sessions of a project.
        .fromEarlier: "De antes", .earlierSessions: "Sessões anteriores", .episodeNumber: "Ep. %@",
        .notInEpisodes: "Não encontrado em episódios anteriores", .notInConversations: "Não encontrado em conversas anteriores",
        .notFoundUnread: "Não encontrado, mas nem tudo pôde ser lido",
        .notAmongTopics: "Não está entre os temas e pontos principais %@.",
        .oneEpisode: "do único episódio consultado", .severalEpisodes: "dos %d episódios consultados",
        .oneConversation: "da única conversa consultada", .severalConversations: "das %d conversas consultadas",
        .couldBeMissed: "Um comentário de passagem pode ter escapado.",
        .partUnread: "Parte de %@ não pôde ser lida, por isso pode estar lá.", .andMore: "%@ e mais %d",

        .worthChecking: "Vale checar", .notCheckedYet: "Ainda não checado", .checking: "Checando…",
        .checkedNoAnswer: "Checado, sem resposta clara",
        .check: "Checar", .checkNamed: "Checar: %@", .showAll: "Mostrar tudo (%d)", .showFewer: "Mostrar menos",
        .toCheck: "%d para checar",

        .reasoning: "Raciocínio", .doesntFollow: "Não se segue", .unstatedAssumption: "Pressuposto implícito",
        .conflictsWithEarlier: "Contradiz o que foi dito antes", .numbersDontAddUp: "Os números não batem",
        .earlier: "Antes", .now: "Agora", .reasoningNote: "Nota de raciocínio",

        .agreed: "De acordo", .contested: "Em disputa", .unresolved: "Sem resolução", .notExplored: "Não explorado",
        .discussingNow: "Em discussão", .notDiscussedYet: "Ainda não discutido", .offTrack: "Fora do tema",
        .tangent: "Digressão",
        .forSide: "A favor", .against: "Contra", .openQuestion: "Pergunta em aberto", .notRaisedYet: "Ainda não levantado",
        .gap: "%d lacuna", .gaps: "%d lacunas",

        .discussion: "Discussão", .earlierTopics: "Temas anteriores", .speaker: "Falante %d",

        .cardAboutThis: "Há um cartão sobre isto", .claimNotChecked: "Afirmação factual, ainda não checada",
        .supportedByEvidence: "As evidências apoiam", .disputedByEvidence: "As evidências contrariam",
        .mixedEvidence: "Evidências divididas",
        .firstSaid: "Dito pela primeira vez: “%@”",
        .pointFoldedIn: "%d ponto relacionado incorporado", .pointsFoldedIn: "%d pontos relacionados incorporados",
        .checkThisClaim: "Checar esta afirmação", .checkThisClaimQuestion: "Checar esta afirmação: %@",

        .currentTopic: "Agora", .cards: "Cartões", .earlierTopicsHeading: "Temas anteriores",
        .points: "Pontos", .noPointsYet: "Ainda não há pontos.", .evidence: "Evidência", .question: "Pergunta", .point: "Ponto",
        .discussed: "Discutido",
        .showAllPoints: "Mostrar todos os pontos", .showAllPointsCount: "Mostrar os %d pontos",
        .waitingForTalk: "Aguardando a conversa…", .findingTopic: "Identificando o tema…",
        .noCardsInChat: "Nenhum cartão nesta conversa.", .noMap: "Sem mapa",
        .tooShortToMap: "Esta conversa foi curta demais para gerar um mapa.",

        .minutes: "%d min", .topic: "%d tema", .topics: "%d temas", .checkedCount: "%d verif.", .aboutCost: "cerca de US$ %.2f",
        .pointUnsettled: "%d ponto continua em aberto", .pointsUnsettled: "%d pontos continuam em aberto",
        .questionUnexplored: "%d pergunta que ninguém explorou", .questionsUnexplored: "%d perguntas que ninguém explorou",
        .worthPickingUp: ": vale retomar na próxima vez.",
        .plannedNotDiscussed: "Planejado, mas não discutido", .checkedDuringTalk: "Checado durante a conversa",
        .reasoningToRevisit: "Raciocínios para rever", .notExploredItem: "Não explorado: %@", .fromLine: "a partir de L%d",
        .nothingMapped: "Nenhum tema foi registrado nesta sessão.",
        .noTopicsMapped: "Nenhum tema foi registrado nesta conversa.",

        .centralQuestion: "Pergunta central:", .topicsHeading: "Temas", .tangentLower: "digressão", .offTrackLower: "fora do tema",
        .plannedNotDiscussedLower: "Planejado, mas não discutido:", .checkedHeading: "Checado", .sourceLink: "fonte",
        .verdictSupported: "evidências a favor", .verdictDisputed: "evidências contra", .verdictMixed: "evidências divididas",
        .verdictUnclear: "incerto", .verdictNone: "não se aplica",

        .comma: ", ", .colon: ": ", .semicolon: "; ", .inBrackets: " (%@)", .afterQuote: ". ", .quoted: "“%@”",
    ]

    /// Portuguese as written in Portugal: the Brazilian table with the words that differ there.
    static let portugueseOfPortugal: [SessionText: String] = portuguese.merging([
        .factCheck: "Verificação de factos", .youAsked: "A sua pergunta",
        .noWebSearch: "Respondido sem pesquisa na web",
        .re: "Sobre: «%@»", .firstSaid: "Dito pela primeira vez: «%@»", .quoted: "«%@»",
        .answering: "A responder", .researching: "A pesquisar",
        .noReliableAnswer: "Nenhuma resposta fiável encontrada",
        .searchedNoAnswer: "O Theseus pesquisou, mas não encontrou uma resposta fiável.",
        .foundNoAnswer: "O Theseus não encontrou uma resposta fiável.",
        .cantReachClaude: "O Theseus não conseguiu ligar-se ao Claude. Verifique a ligação e pergunte de novo.",
        .keyNotAccepted: "O Claude não aceitou a chave de API. Verifique-a nas Definições (Settings) e pergunte de novo.",
        .declined: "O Claude recusou-se a responder a esta pergunta.",
        .worthChecking: "Vale a pena verificar", .notCheckedYet: "Ainda não verificado", .checking: "A verificar…",
        .checkedNoAnswer: "Verificado, sem resposta clara",
        .check: "Verificar", .checkNamed: "Verificar: %@", .toCheck: "%d por verificar",
        .numbersDontAddUp: "As contas não batem certo",
        .speaker: "Orador %d",
        .claimNotChecked: "Afirmação factual, ainda não verificada",
        .checkThisClaim: "Verificar esta afirmação", .checkThisClaimQuestion: "Verificar esta afirmação: %@",
        .waitingForTalk: "A aguardar a conversa…", .findingTopic: "A identificar o tema…",
        .aboutCost: "cerca de %.2f USD",
        .plannedNotDiscussed: "Planeado, mas não discutido", .plannedNotDiscussedLower: "Planeado, mas não discutido:",
        .checkedDuringTalk: "Verificado durante a conversa", .checkedHeading: "Verificado",
        .nothingMapped: "Nenhum tema foi registado nesta sessão.", .noTopicsMapped: "Nenhum tema foi registado nesta conversa.",
    ]) { _, portugal in portugal }
}
