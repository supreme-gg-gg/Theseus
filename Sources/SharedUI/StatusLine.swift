import SwiftUI

// What Theseus is doing right now, on both apps. Two things that don't replace each other: the microphone, and
// the work. Theseus goes on listening while it researches, so "Listening" stays in its place.

/// What the microphone is really doing.
enum MicStatus: Equatable {
    case off, paused, starting, listening
    /// Sound is coming in, but speech recognition gets no words out of it.
    case noWords

    @MainActor
    init(_ transcriber: Transcriber, paused: Bool, at now: Date = Date()) {
        switch transcriber.state {
        case .starting: self = .starting
        case .listening: self = transcriber.unheard.isStuck(at: now) ? .noWords : .listening
        case .replaying: self = .listening
        case .off, .error: self = paused ? .paused : .off
        }
    }

    var title: String {
        switch self {
        case .off: return "Not listening"
        case .paused: return "Paused"
        case .starting: return "Starting…"
        case .listening: return "Listening"
        case .noWords: return "Sound, but no words"
        }
    }

    var symbol: String {
        switch self {
        case .off: return "mic.slash"
        case .paused: return "pause.fill"
        case .starting: return "hourglass"
        case .listening: return "waveform"
        case .noWords: return "exclamationmark.triangle.fill"
        }
    }

    var color: Color {
        switch self {
        case .off, .paused, .starting: return .secondary
        case .listening: return .green
        case .noWords: return .orange
        }
    }
}

/// A card on its way. Looking for claims and updating the map are part of listening, so they aren't shown:
/// "Researching" always means a card may follow.
enum WorkStatus: String, Equatable {
    case answering = "Answering", researching = "Researching"

    @MainActor
    init?(_ session: Session) {
        if !session.pendingQuestions.isEmpty { self = .answering }
        else if session.checkingClaim != nil { self = .researching }
        else { return nil }
    }

    var symbol: String { self == .answering ? CardKind.answer.symbol : "magnifyingglass" }
}

/// "Listening", and beside it "Researching" or "Answering" while a card is on its way.
struct StatusLine: View {
    let mic: MicStatus
    let work: WorkStatus?

    var body: some View {
        HStack(spacing: Space.medium) {
            label(mic.title, mic.symbol, mic.color)
            if let work { label(work.rawValue, work.symbol, .blue) }
        }
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }

    private func label(_ text: String, _ symbol: String, _ color: Color) -> some View {
        Label { Text(text).foregroundStyle(.secondary) } icon: { Image(systemName: symbol).foregroundStyle(color) }
            .labelStyle(.symbolAndText)
    }
}
