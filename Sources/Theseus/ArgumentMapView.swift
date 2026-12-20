import SwiftUI

/// The live argument map: an overview to glance at while talking.
///   root (central question) → topics (threads, maybe sub-topics) → positions (claims) → main reasons for / against
/// What it should answer at a glance: where are we now, what have we covered, what haven't we touched,
/// and have we drifted. So:
///   - the current branch is highlighted and kept in view;
///   - branches away from the current one collapse to a single line with a count (nothing is deleted);
///   - outline topics nobody has discussed yet show as dashed "not discussed yet";
///   - off-track threads are faded, tangents have an orange dashed border.
/// Navigation: drag to pan, pinch or ⌘-scroll to zoom, Fit to see everything, click a node for details.
struct ArgumentMapPanel: View {
    @ObservedObject var session: Session
    @State private var selected: String?
    /// The user's own expand/collapse choices; they override the automatic ones.
    @State private var userExpanded: Set<String> = []
    @State private var userCollapsed: Set<String> = []
    @State private var zoom: CGFloat = 1
    @State private var fitRequest = 0

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ZStack(alignment: .bottom) {
                if session.map.nodes.isEmpty {
                    emptyState
                } else {
                    MapCanvas(map: session.map,
                              collapsed: MapFocus.collapsed(session.map, userExpanded: userExpanded, userCollapsed: userCollapsed),
                              flagged: Set(session.notes.byNode(session.map).keys),
                              selected: $selected, zoom: $zoom, fitRequest: fitRequest,
                              toggle: toggle)
                }
                if let id = selected, let node = session.map.node(id) {
                    NodeInspector(node: node, session: session, close: { selected = nil })
                        .padding(12)
                }
            }
        }
    }

    private func toggle(_ id: String, currentlyCollapsed: Bool) {
        if currentlyCollapsed {
            userCollapsed.remove(id); userExpanded.insert(id)
        } else {
            userExpanded.remove(id); userCollapsed.insert(id)
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "point.3.connected.trianglepath.dotted").foregroundStyle(.secondary)
            Text(session.map.centralQuestion.isEmpty ? "Argument map" : session.map.centralQuestion)
                .font(.headline).lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                .help(session.map.centralQuestion)
            Spacer()
            HStack(spacing: 2) {
                Button { zoom = max(0.3, zoom - 0.15) } label: { Image(systemName: "minus") }
                Button { fitRequest += 1 } label: { Text("Fit").font(.caption) }
                    .help("Zoom to fit the whole map")
                Button { zoom = min(2, zoom + 0.15) } label: { Image(systemName: "plus") }
            }
            .buttonStyle(.borderless)
            .controlSize(.small)
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "point.3.connected.trianglepath.dotted").font(.system(size: 36)).foregroundStyle(.tertiary)
            Text("The map builds itself as you talk").font(.headline)
            Text("Topics, the positions taken and the main reasons for and against appear here. Add an outline to see which topics are still to come.")
                .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 340)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct NodeInspector: View {
    let node: MapNode
    @ObservedObject var session: Session
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                Text(node.label).font(.headline)
                Spacer()
                Button(action: close) { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                    .buttonStyle(.borderless)
            }
            if !node.summary.isEmpty { Text(node.summary).font(.callout) }
            if node.firstLine > 0, node.firstLine <= session.lines.count {
                let line = session.lines[node.firstLine - 1]
                Text("First said: “\(line.text)”")
                    .font(.caption).foregroundStyle(.secondary).lineLimit(3)
            } else if node.type != .root && node.type != .gap {
                Text("Not discussed yet").font(.caption).foregroundStyle(.secondary)
            }
            let folded = session.map.folded(into: node.id)
            if !folded.isEmpty {
                DisclosureGroup("\(folded.count) related point\(folded.count == 1 ? "" : "s") folded in") {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(folded) { f in
                            Text("• \(f.label)\(f.firstLine > 0 ? "  (L\(f.firstLine))" : "")")
                                .font(.caption).foregroundStyle(.secondary)
                                .help(f.summary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .font(.caption)
            }
            ForEach(session.notes.byNode(session.map)[node.id] ?? []) { note in
                ReasoningNoteView(note: note, name: session.displayName) { session.dismissNote(note.id) }
            }
            if !node.cardId.isEmpty, let card = session.card(node.cardId) {
                CardView(card: card, session: session, startExpanded: true, inline: true)
            } else if node.evidence == .unverified {
                Button {
                    session.ask("Check this claim: \(node.summary.isEmpty ? node.label : node.summary)")
                } label: {
                    Label("Check this claim", systemImage: "magnifyingglass")
                }
                .controlSize(.small)
            }
        }
        .padding(14)
        .frame(maxWidth: 460, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(.regularMaterial))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.secondary.opacity(0.25)))
        .shadow(radius: 8)
    }
}
