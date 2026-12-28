import SwiftUI

// The Themes side of a project's page: the subjects that came back, and what was said about each.

/// Where someone is on a project's page. Kept while the app runs, so opening a moment and coming back loses nothing.
struct ProjectPlace: Equatable {
    enum Tab: String, CaseIterable { case themes, sessions, evidence }
    enum Shown: Hashable { case theme(String), answers }
    /// nil until one is chosen: the page then opens on Themes, or on the sessions while there are no themes.
    var tab: Tab?
    var shown: Shown?
    /// The cards that were opened under Evidence.
    var opened: Set<String> = []
    /// And in the themes.
    var openedInThemes: Set<String> = []
}

/// How far down a project's page was scrolled, and in which part of it. A class, so that scrolling redraws nothing.
final class ScrollPlace {
    var part: AnyHashable?
    var y: CGFloat = 0
    /// The first row in sight, in a lazy list (`scrollTargetLayout`). Such a list only guesses how high the rows above are,
    /// so the same distance can be another row the next time.
    var row: String?
}

/// A part of a project's page that scrolls. It starts at its top, or where it was left if the page was left there.
struct KeptScroll<Content: View>: View {
    @EnvironmentObject private var app: AppModel
    private let part: AnyHashable
    private let place: ScrollPlace
    private let content: Content
    @State private var position: ScrollPosition

    init(_ part: some Hashable, in place: ScrollPlace, @ViewBuilder content: () -> Content) {
        self.part = part
        self.place = place
        self.content = content()
        _position = State(initialValue: place.part == AnyHashable(part) ? ScrollPosition(y: place.y) : ScrollPosition())
    }

    var body: some View {
        ScrollView { content }
            .scrollPosition($position)
            .onAppear {
                if place.part != part { (place.part, place.y, place.row) = (part, 0, nil) }
                else if place.y > 0, let row = place.row { position.scrollTo(id: row, anchor: .top) }
            }
            .onScrollTargetVisibilityChange(idType: String.self, threshold: 0.5) { if place.part == part { place.row = $0.first } }
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y } action: { _, y in if place.part == part { place.y = y } }
            .onReceive(app.tourStep) { if $0.name == "scroll" { position.scrollTo(y: CGFloat($0.n + 1)) } }
    }
}

/// The themes on the left, the one that was chosen on the right.
struct ProjectThemes<Ask: View, Answers: View>: View {
    let project: Project
    let pages: [ThemePage]
    /// How many answers are saved or on their way.
    let answers: Int
    /// Why where a theme stands isn't written yet.
    let waiting: String
    @Binding var place: ProjectPlace
    let scroll: ScrollPlace
    @ViewBuilder let ask: Ask
    @ViewBuilder let answerList: Answers

    /// What was chosen, as long as it is still there.
    private var current: ProjectPlace.Shown? {
        switch place.shown {
        case .answers where answers > 0: return .answers
        case .theme(let id) where pages.contains { $0.id == id }: return place.shown
        default: return pages.first.map { .theme($0.id) } ?? (answers > 0 ? .answers : nil)
        }
    }

    var body: some View {
        HSplitView {
            VStack(spacing: 0) {
                list
                Divider()
                ask.padding(Space.medium)
            }
            .frame(minWidth: 280, idealWidth: 370, maxWidth: 460)
            KeptScroll(current, in: scroll) {
                Group {
                    if case .theme(let id) = current, let page = pages.first(where: { $0.id == id }) { ThemeDetail(page: page, waiting: waiting, opened: $place.openedInThemes) }
                    else if current == .answers { answerList }
                }
                .frame(maxWidth: 760, alignment: .leading)
                .padding(.horizontal, Space.large * 1.5)
                .padding(.vertical, Space.large)
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .id(current)   // each starts at its top
            .frame(minWidth: 420, maxWidth: .infinity, maxHeight: .infinity)
            .layoutPriority(1)
        }
    }

    private var list: some View {
        ScrollViewReader { proxy in
            rows.onAppear { if case .theme(let id) = place.shown { proxy.scrollTo(id) } }   // the one that was open is in sight
        }
    }

    private var rows: some View {
        List(selection: Binding(get: { current }, set: { if let s = $0 { place.shown = s } })) {
            if pages.isEmpty {
                Text("A theme appears here when a second session returns to a subject.")
                    .foregroundStyle(.secondary)
                    .padding(.vertical, Space.small)
            }
            ForEach(pages) { ThemeRow(page: $0).tag(ProjectPlace.Shown.theme($0.id)) }
            if answers > 0 {
                Section {
                    Label("Your Questions", systemImage: "text.bubble").badge(answers).padding(.vertical, 4).tag(ProjectPlace.Shown.answers)
                }
            }
        }
        .listStyle(.inset)
    }
}

private struct ThemeRow: View {
    let page: ThemePage
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(page.theme.name).font(.body.weight(.semibold)).lineLimit(2)
            if let line = page.stands?.first { Text(line).font(.callout).lineLimit(2) }
            Text(page.sessionNames + (page.open.isEmpty ? "" : " · \(page.open.count) left open")).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
        .padding(.vertical, 4)
    }
}

private struct ThemeDetail: View {
    let page: ThemePage
    let waiting: String
    @Binding var opened: Set<String>

    var body: some View {
        VStack(alignment: .leading, spacing: Space.large * 1.5) {
            VStack(alignment: .leading, spacing: Space.small) {
                Text(page.theme.name).font(.title2.weight(.semibold))
                if let s = page.stands, !s.isEmpty { Text(Words.join(s)).textSelection(.enabled) }
                else if page.stands == nil { Text(waiting).foregroundStyle(.secondary) }
            }
            section("What Was Said") {
                ForEach(points, id: \.first?.id) { said in
                    VStack(alignment: .leading, spacing: Space.small) {
                        Text(said[0].point).fontWeight(.semibold)
                        ForEach(said) { s in
                            HStack(alignment: .firstTextBaseline, spacing: Space.medium) {
                                Text("\(s.moment.speaker.map { "\($0): " } ?? "")\(SessionLanguage.of(s.words).quoted(s.words))")
                                    .foregroundStyle(.secondary)
                                    .textSelection(.enabled)
                                    .fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 0)
                                MomentButton(moment: s.moment).fixedSize()
                            }
                        }
                    }
                    .padding(Space.medium)
                    .background(.quinary, in: RoundedRectangle(cornerRadius: Corner.card, style: .continuous))
                }
            }
            if !page.open.isEmpty {
                section("Left Open") {
                    ForEach(page.open) { q in
                        Label { Text(q.text) } icon: { Image(systemName: "questionmark.circle").foregroundStyle(.teal) }
                    }
                }
            }
            if !page.evidence.isEmpty {
                section("Evidence") {
                    ForEach(page.evidence) { CheckedRow(checked: $0, opened: $opened) }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// What was said, with quotes in a row for the same point of the same session together.
    private var points: [[ThemePage.Said]] {
        page.said.reduce(into: []) { out, s in
            if let l = out.last?.last, l.point == s.point, l.moment.session == s.moment.session { out[out.count - 1].append(s) } else { out.append([s]) }
        }
    }

    private func section(_ title: String, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: Space.small) {
            Text(title).font(.headline)
            content()
        }
    }
}

/// A checked card on one line. A click shows all of it, with its sources, underneath.
struct CheckedRow: View {
    let checked: ThemePage.Checked
    @Binding var opened: Set<String>
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var open: Bool { opened.contains(checked.id) }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.small) {
            Button {
                withAnimation(.unlessReduced(reduceMotion, .easeInOut(duration: 0.18))) { opened.formSymmetricDifference([checked.id]) }
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: Space.medium) {
                    Label { Text(checked.card.headline).multilineTextAlignment(.leading) } icon: {
                        Image(systemName: checked.card.symbol).foregroundStyle(checked.card.verdict.color)
                    }
                    Spacer(minLength: 0)
                    Text("\(checked.session) · checked \(Moment.day(checked.card.createdAt))")
                        .font(.callout).foregroundStyle(.secondary).fixedSize()
                    Image(systemName: open ? "chevron.down" : "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(hovering || open ? .secondary : .tertiary)
                        .frame(width: 12)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hovering = $0 }
            .accessibilityHint(open ? "Hides the card" : "Shows the card and its sources")
            if open { CardView(card: checked.card, session: nil, startExpanded: true, inline: true) }
        }
    }
}

/// The Evidence tab.
struct EvidenceList: View {
    let evidence: ProjectEvidence
    let project: Project
    @Binding var opened: Set<String>

    var body: some View {
        if evidence.groups.isEmpty {
            Text("Cards with sources from this project’s sessions appear here.")
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            VStack(alignment: .leading, spacing: Space.large * 1.5) {
                ForEach(evidence.groups) { g in
                    VStack(alignment: .leading, spacing: Space.small) {
                        Text(g.name).font(.headline)
                        ForEach(g.cards) { c in
                            CheckedRow(checked: c, opened: $opened)
                            if c.id != g.cards.last?.id { Divider() }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
