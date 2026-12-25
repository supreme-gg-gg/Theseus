import SwiftUI

/// Claims worth checking that Theseus didn't check on its own, newest first, under the cards on both apps.
/// Every row says it hasn't been checked, so a claim can't be mistaken for a card. Nothing when there are none.
struct ClaimList: View {
    @ObservedObject var session: Session
    @State private var showAll = false
    @Environment(\.sessionLanguage) private var language
    private static let shown = 3

    var body: some View {
        let all = Array(session.claims.reversed())
        let claims = showAll ? all : Array(all.prefix(Self.shown))
        if !all.isEmpty {
            VStack(alignment: .leading, spacing: Space.medium) {
                Text(language[.worthChecking]).font(.headline).accessibilityAddTraits(.isHeader)
                VStack(spacing: 0) {
                    ForEach(claims) { claim in
                        ClaimRow(claim: claim, checking: session.checkingListed.contains(claim.id),
                                 check: { session.checkListed(claim.id) }, remove: { session.removeListed(claim.id) })
                        if claim.id != claims.last?.id { Divider().padding(.leading, Space.medium) }
                    }
                }
                .background(Color.cardBackground, in: RoundedRectangle(cornerRadius: Corner.card, style: .continuous))
                #if os(macOS)
                .overlay { RoundedRectangle(cornerRadius: Corner.card, style: .continuous).strokeBorder(.separator) }
                #endif
                if all.count > Self.shown {
                    Button(showAll ? language[.showFewer] : language.text(.showAll, all.count)) { showAll.toggle() }
                        .buttonStyle(.borderless)
                        .font(.footnote.weight(.medium))
                        .fingerSized()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .id(Self.anchor)
        }
    }

    /// Where `ClaimCountButton` scrolls to.
    static let anchor = "worth-checking"
}

/// Beside the Cards heading: how many claims are left to check. It scrolls down to them, past the cards.
struct ClaimCountButton: View {
    @ObservedObject var session: Session
    let scroll: ScrollViewProxy
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.sessionLanguage) private var language

    var body: some View {
        let count = session.claims.filter { !$0.noAnswer }.count
        if count > 0 {
            Button {
                withAnimation(.unlessReduced(reduceMotion, .default)) { scroll.scrollTo(ClaimList.anchor, anchor: .top) }
            } label: { Text(language.text(.toCheck, count)) }
                .buttonStyle(.borderless)
                .help("Show the claims Theseus hasn't checked")
                .fingerSized()
        }
    }
}

/// One claim, where it stands, and the button that checks it. The state and the button keep their places while it is checked.
private struct ClaimRow: View {
    let claim: ListedClaim
    let checking: Bool
    let check: () -> Void
    let remove: () -> Void
    @Environment(\.sessionLanguage) private var language

    var body: some View {
        HStack(alignment: .center, spacing: Space.medium) {
            VStack(alignment: .leading, spacing: 2) {
                Text(claim.label).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                Text(state).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            ZStack(alignment: .trailing) {
                Button(action: check) { Text(language[.check]) }
                    .accessibilityLabel(language.text(.checkNamed, claim.label))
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
        .padding(.horizontal, Space.medium)
        .padding(.vertical, Space.medium)
    }

    private var state: String {
        if checking { return language[.checking] }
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
