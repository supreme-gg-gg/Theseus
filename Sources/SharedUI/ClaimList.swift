import SwiftUI

/// Claims worth checking that Theseus didn't check on its own, newest first, under the cards on both apps.
/// Every row says it hasn't been checked, so a claim can't be mistaken for a card. Nothing when there are none.
struct ClaimList<Earlier: View>: View {
    @ObservedObject var session: Session
    /// The claims whose earlier card is shown.
    @Binding var opened: Set<String>
    /// All of the card an earlier session of the project has on a claim, shown when its line is clicked.
    @ViewBuilder let earlier: (EarlierCheck) -> Earlier
    @State private var showAll = false
    @Environment(\.sessionLanguage) private var language
    private var shown: Int { 3 }

    var body: some View {
        let all = Array(session.claims.reversed())
        let claims = showAll ? all : Array(all.prefix(shown))
        if !all.isEmpty {
            VStack(alignment: .leading, spacing: Space.medium) {
                Text(language[.worthChecking]).font(.headline).accessibilityAddTraits(.isHeader)
                VStack(spacing: 0) {
                    ForEach(claims) { claim in
                        ClaimRow(claim: claim, checking: session.checkingListed.contains(claim.id),
                                 check: { session.checkListed(claim.id) }, remove: { session.removeListed(claim.id) },
                                 open: Binding { opened.contains(claim.id) } set: { if $0 { opened.insert(claim.id) } else { opened.remove(claim.id) } }, earlier: earlier)
                        if claim.id != claims.last?.id { Divider().padding(.leading, Space.medium) }
                    }
                }
                .background(Color.cardBackground, in: RoundedRectangle(cornerRadius: Corner.card, style: .continuous))
                #if os(macOS)
                .overlay { RoundedRectangle(cornerRadius: Corner.card, style: .continuous).strokeBorder(.separator) }
                #endif
                if all.count > shown {
                    Button(showAll ? language[.showFewer] : language.text(.showAll, all.count)) { showAll.toggle() }
                        .buttonStyle(.borderless)
                        .font(.footnote.weight(.medium))
                        .fingerSized()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .id(claimListAnchor)
        }
    }
}

extension ClaimList where Earlier == EmptyView {
    /// The iPhone has no projects.
    init(session: Session) { self.init(session: session, opened: .constant([])) { _ in EmptyView() } }
}

/// Where `ClaimCountButton` scrolls to.
private let claimListAnchor = "worth-checking"

/// Beside the Cards heading: how many claims are left to check. It scrolls down to them, past the cards.
struct ClaimCountButton: View {
    @ObservedObject var session: Session
    let scroll: ScrollViewProxy
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.sessionLanguage) private var language

    var body: some View {
        let count = session.claims.filter { !$0.noAnswer && $0.earlier == nil }.count
        if count > 0 {
            Button {
                withAnimation(.unlessReduced(reduceMotion, .default)) { scroll.scrollTo(claimListAnchor, anchor: .top) }
            } label: { Text(language.text(.toCheck, count)) }
                .buttonStyle(.borderless)
                .help("Show the claims Theseus hasn't checked")
                .fingerSized()
        }
    }
}

/// One claim, where it stands, and the button that checks it. The state and the button keep their places while it is checked.
private struct ClaimRow<Earlier: View>: View {
    let claim: ListedClaim
    let checking: Bool
    let check: () -> Void
    let remove: () -> Void
    @Binding var open: Bool
    @ViewBuilder let earlier: (EarlierCheck) -> Earlier
    @Environment(\.sessionLanguage) private var language

    var body: some View {
        VStack(alignment: .leading, spacing: Space.small) {
            row
            if let e = claim.earlier, Earlier.self != EmptyView.self {
                DisclosureGroup(isExpanded: $open) { earlier(e).padding(.top, Space.small) } label: { headline(e) }
            } else if let e = claim.earlier { headline(e) }
        }
        .padding(.horizontal, Space.medium)
        .padding(.vertical, Space.medium)
    }

    private func headline(_ e: EarlierCheck) -> some View {
        Label { Text(e.headline).fixedSize(horizontal: false, vertical: true) } icon: {
            Image(systemName: e.verdict.symbol ?? "text.magnifyingglass").foregroundStyle(e.verdict.color)
        }
        .labelStyle(.symbolAndText)
        .font(.subheadline)
    }

    private var row: some View {
        HStack(alignment: .center, spacing: Space.medium) {
            VStack(alignment: .leading, spacing: 2) {
                Text(claim.label).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                Text(state).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            ZStack(alignment: .trailing) {
                Button(action: check) { Text(language[claim.earlier == nil ? .check : .checkAgain]) }
                    .accessibilityLabel(language.text(claim.earlier == nil ? .checkNamed : .checkAgainNamed, claim.label))
                    .buttonStyle(.bordered)
                    #if os(iOS)
                    .controlSize(.small)
                    #else
                    .help("Look this up and show a card if the sources are clear")
                    #endif
                    .fingerSized()
                    .opacity(checking || claim.noAnswer ? 0 : 1)
                    .disabled(checking || claim.noAnswer)
                    .accessibilityHidden(checking || claim.noAnswer)
                if checking { ProgressView().controlSize(.small) }
                if claim.noAnswer {
                    Button(action: remove) { Label("Remove", systemImage: "xmark").labelStyle(.iconOnly) }
                        .buttonStyle(.borderless)
                        .foregroundStyle(.secondary)
                        .help("Remove from the list")
                        .fingerSized()
                }
            }
        }
    }

    private var state: String {
        if checking { return language[.checking] }
        if let e = claim.earlier, !claim.noAnswer {
            let day = Moment.day(e.checkedAt, in: language)
            return Moment.episode(e.title) == nil ? language.text(.checkedOn, day) : language.text(.checkedIn, Moment.name(title: e.title, date: e.date, in: language), day)
        }
        return language[claim.noAnswer ? .checkedNoAnswer : .notCheckedYet]
    }
}

private extension View {
    /// At least 44 pt to press on the iPhone; the Mac keeps the control's own size.
    @ViewBuilder func fingerSized() -> some View {
        #if os(iOS)
        frame(minWidth: 44, minHeight: 44, alignment: .center).contentShape(Rectangle())
        #else
        self
        #endif
    }
}
