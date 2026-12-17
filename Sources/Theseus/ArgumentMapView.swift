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

// MARK: - What is open and what is collapsed

enum MapFocus {
    /// Focus and context: the active topic is open in full; every other topic is folded to one node
    /// with a count (its summary is in the tooltip). The user's own expand/collapse choices win.
    static func collapsed(_ map: ArgumentMap, userExpanded: Set<String>, userCollapsed: Set<String>) -> Set<String> {
        let active = map.activeTopic ?? map.topLevel(of: map.currentNodeId)
        var out = Set<String>()
        for t in map.topics where t.id != active && !map.children(of: t.id).isEmpty { out.insert(t.id) }
        // Inside "Earlier topics", fold each one too.
        for n in map.nodes where n.type == .thread && n.parent != map.rootId && n.id != active
            && map.topLevel(of: n.id) != active && !map.children(of: n.id).isEmpty { out.insert(n.id) }
        return out.subtracting(userExpanded).union(userCollapsed)
    }

    /// How many nodes sit under a node (all levels).
    static func descendants(_ map: ArgumentMap, of id: String) -> Int {
        var children: [String: [String]] = [:]
        for n in map.nodes { children[n.parent, default: []].append(n.id) }
        var count = 0
        var st = children[id] ?? []
        while let c = st.popLast() { count += 1; st.append(contentsOf: children[c] ?? []) }
        return count
    }
}

// MARK: - Layout

struct MapLayout {
    static let nodeW: CGFloat = 250, nodeH: CGFloat = 60, colW: CGFloat = 290, rowH: CGFloat = 72, pad: CGFloat = 40

    struct Placed { let node: MapNode; let depth: Int; let frame: CGRect; let childCount: Int }
    var placed: [String: Placed] = [:]
    var order: [String] = []
    var edges: [(from: String, to: String)] = []
    var size: CGSize = .zero

    /// Left-to-right tidy tree: leaves get consecutive rows, parents are centred on their children.
    static func compute(_ map: ArgumentMap, collapsed: Set<String>) -> MapLayout {
        var layout = MapLayout()
        guard let root = map.nodes.first(where: { $0.type == .root }) ?? map.nodes.first else { return layout }
        var children: [String: [MapNode]] = [:]
        for n in map.nodes where n.id != root.id { children[n.parent, default: []].append(n) }
        for k in children.keys {
            // Discussed topics in the order they came up; topics not discussed yet at the end.
            children[k]!.sort { (rankLine($0), typeRank($0.type), $0.label) < (rankLine($1), typeRank($1.type), $1.label) }
        }
        var nextRow: CGFloat = 0
        var maxDepth = 0

        @discardableResult
        func place(_ n: MapNode, depth: Int) -> CGFloat {
            maxDepth = max(maxDepth, depth)
            let kids = children[n.id] ?? []
            let y: CGFloat
            if kids.isEmpty || collapsed.contains(n.id) {
                y = nextRow
                nextRow += rowH
            } else {
                let ys = kids.map { k -> CGFloat in
                    layout.edges.append((from: n.id, to: k.id))
                    return place(k, depth: depth + 1)
                }
                y = (ys.first! + ys.last!) / 2
            }
            let frame = CGRect(x: pad + CGFloat(depth) * colW, y: pad + y, width: nodeW, height: nodeH)
            layout.placed[n.id] = Placed(node: n, depth: depth, frame: frame, childCount: kids.count)
            layout.order.append(n.id)
            return y
        }
        place(root, depth: 0)
        layout.size = CGSize(width: pad * 2 + CGFloat(maxDepth) * colW + nodeW,
                             height: pad * 2 + max(nextRow, rowH))
        return layout
    }

    private static func rankLine(_ n: MapNode) -> Int { n.firstLine > 0 ? n.firstLine : Int.max }

    private static func typeRank(_ t: NodeType) -> Int {
        switch t {
        case .root: return 0
        case .thread: return 1
        case .claim: return 2
        case .pro: return 3
        case .con: return 4
        case .evidence: return 5
        case .question: return 6
        case .gap: return 7
        }
    }
}

// MARK: - Canvas (pan, zoom, fit, follow the conversation)

struct MapCanvas: View {
    let map: ArgumentMap
    let collapsed: Set<String>
    @Binding var selected: String?
    @Binding var zoom: CGFloat
    let fitRequest: Int
    let toggle: (String, Bool) -> Void

    @State private var position = ScrollPosition()
    @State private var offset: CGPoint = .zero
    @State private var dragStart: CGPoint?
    @State private var zoomStart: CGFloat?
    @State private var lastInteraction = Date.distantPast
    @State private var viewport: CGSize = .zero
    @State private var didFit = false
    @State private var pendingTopic: String?

    var body: some View {
        let layout = MapLayout.compute(map, collapsed: collapsed)
        GeometryReader { geo in
            ScrollView([.horizontal, .vertical]) {
                ZStack(alignment: .topLeading) {
                    Canvas { ctx, _ in drawEdges(ctx, layout) }
                        .frame(width: layout.size.width, height: layout.size.height)
                    ForEach(layout.order, id: \.self) { id in
                        if let p = layout.placed[id] {
                            let isCollapsed = collapsed.contains(id) && p.childCount > 0
                            MapNodeView(node: p.node,
                                        isCurrent: map.currentNodeId == id,
                                        isSelected: selected == id,
                                        hiddenCount: isCollapsed ? MapFocus.descendants(map, of: id) : 0,
                                        hiddenGaps: isCollapsed ? map.subtree(id).filter { map.node($0)?.type == .gap }.count : 0,
                                        canCollapse: p.childCount > 0 && p.node.type != .root,
                                        toggle: { toggle(id, isCollapsed) })
                                .frame(width: p.frame.width, height: p.frame.height)
                                .position(x: p.frame.midX, y: p.frame.midY)
                                .onTapGesture { selected = (selected == id ? nil : id) }
                        }
                    }
                }
                .frame(width: layout.size.width, height: layout.size.height, alignment: .topLeading)
                .scaleEffect(zoom, anchor: .topLeading)
                .frame(width: layout.size.width * zoom, height: layout.size.height * zoom, alignment: .topLeading)
            }
            .scrollPosition($position)
            .onScrollGeometryChange(for: CGPoint.self) { $0.contentOffset } action: { _, new in offset = new }
            .scrollIndicators(.visible)
            .background(Color(nsColor: .underPageBackgroundColor))
            // Drag anywhere on the background to pan.
            .simultaneousGesture(
                DragGesture(minimumDistance: 4)
                    .onChanged { v in
                        if dragStart == nil { dragStart = offset }
                        guard let s = dragStart else { return }
                        position.scrollTo(point: CGPoint(x: max(0, s.x - v.translation.width), y: max(0, s.y - v.translation.height)))
                        lastInteraction = Date()
                    }
                    .onEnded { _ in dragStart = nil }
            )
            .simultaneousGesture(
                MagnifyGesture()
                    .onChanged { v in
                        if zoomStart == nil { zoomStart = zoom }
                        zoom = min(2, max(0.3, (zoomStart ?? 1) * v.magnification))
                        lastInteraction = Date()
                    }
                    .onEnded { _ in zoomStart = nil }
            )
            .onAppear { viewport = geo.size; if geo.size.width > 100 { fit(layout) } }
            .onChange(of: geo.size) { _, s in
                viewport = s
                if !didFit, s.width > 100 { fit(layout) }   // the first size can be a placeholder
                // The panel grew or shrank (focus mode, a panel opened): re-frame the active topic.
                else if let t = map.activeTopic, Date().timeIntervalSince(lastInteraction) > 15 { frameTopic(t, layout) }
            }
            .onChange(of: fitRequest) { fit(layout) }
            .onChange(of: map.currentNodeId) { _, new in keepVisible(new, layout) }
            .onChange(of: map.activeTopic) { _, new in scheduleTopicMove(new) }
            .onChange(of: layout.size) { _, _ in
                // Folding and unfolding changes the layout: keep the active topic in view.
                if let t = map.activeTopic, Date().timeIntervalSince(lastInteraction) > 15 { frameTopic(t, layout) }
            }
            .onChange(of: selected) { _, new in if let new { center(new, layout) } }
        }
    }

    /// A calm camera. Within a topic it only moves when the current node is out of view. When the talk
    /// moves to another topic it waits until that topic has held for `hold` seconds, so a passing mention
    /// doesn't swing the map around. It never moves within 15 s of the user touching the map.
    private static let hold: TimeInterval = 20

    private func keepVisible(_ id: String, _ layout: MapLayout) {
        guard !id.isEmpty, Date().timeIntervalSince(lastInteraction) > 15, let p = layout.placed[id] else { return }
        let visible = CGRect(x: offset.x / zoom, y: offset.y / zoom, width: viewport.width / zoom, height: viewport.height / zoom)
        guard !visible.insetBy(dx: 20, dy: 20).contains(p.frame) else { return }
        // Out of view: frame its whole topic when that topic is the active one, else just this node.
        if let topic = map.topLevel(of: id), topic == map.activeTopic { frameTopic(topic, layout) } else { center(id, layout) }
    }

    private func scheduleTopicMove(_ topic: String?) {
        guard let topic else { return }
        pendingTopic = topic
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.hold) {
            guard pendingTopic == topic, map.activeTopic == topic, Date().timeIntervalSince(lastInteraction) > 15 else { return }
            let l = MapLayout.compute(map, collapsed: collapsed)
            frameTopic(topic, l)
        }
    }

    private func center(_ id: String, _ layout: MapLayout) {
        guard let p = layout.placed[id] else { return }
        let x = p.frame.midX * zoom - viewport.width / 2
        let y = p.frame.midY * zoom - viewport.height / 2
        withAnimation(.easeInOut(duration: 0.4)) { position.scrollTo(point: CGPoint(x: max(0, x), y: max(0, y))) }
    }

    /// Frames the whole topic (the topic and everything under it) in the viewport: as large as fits,
    /// but never below a readable zoom (a big topic scrolls, starting at its top) or above 1.4x.
    private func frameTopic(_ topic: String, _ layout: MapLayout) {
        guard viewport.width > 100 else { return }
        // A small map that fits at a readable size is shown whole; otherwise frame the topic.
        let whole = CGRect(origin: .zero, size: layout.size).insetBy(dx: -16, dy: -16)
        let wholeZoom = min(viewport.width / whole.width, viewport.height / whole.height)
        var rect = whole
        if wholeZoom < 0.9 {
            let frames = layout.placed.values.filter { $0.node.id == topic || map.topLevel(of: $0.node.id) == topic }.map(\.frame)
            guard var r = frames.first else { return }
            for f in frames.dropFirst() { r = r.union(f) }
            rect = r.insetBy(dx: -24, dy: -24)
        }
        // Never zoom in past 1.15: a lone node blown up hides the rest of the map.
        let z = min(1.15, max(0.85, min(viewport.width / rect.width, viewport.height / rect.height)))
        let x = rect.midX * z - viewport.width / 2
        // A topic taller than the view: keep the node being discussed in view, else show the top.
        var y = rect.midY * z - viewport.height / 2
        if rect.height * z > viewport.height {
            if let cur = layout.placed[map.currentNodeId], rect.contains(cur.frame) {
                y = min(max(rect.minY * z, cur.frame.midY * z - viewport.height / 2), rect.maxY * z - viewport.height)
            } else {
                y = rect.minY * z
            }
        }
        withAnimation(.easeInOut(duration: 0.5)) { zoom = z }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            withAnimation(.easeInOut(duration: 0.5)) { position.scrollTo(point: CGPoint(x: max(0, x), y: max(0, y))) }
        }
    }

    private func fit(_ layout: MapLayout) {
        guard viewport.width > 0, layout.size.width > 0 else { return }
        didFit = true
        // Fit, but never so small that labels can't be read: a tall map scrolls instead.
        let z = min(viewport.width / layout.size.width, viewport.height / layout.size.height)
        withAnimation { zoom = min(1.2, max(0.65, z)) }
        position.scrollTo(point: .zero)
    }

    private func drawEdges(_ ctx: GraphicsContext, _ layout: MapLayout) {
        for e in layout.edges {
            guard let a = layout.placed[e.from], let b = layout.placed[e.to] else { continue }
            let start = CGPoint(x: a.frame.maxX, y: a.frame.midY)
            let end = CGPoint(x: b.frame.minX, y: b.frame.midY)
            var path = Path()
            path.move(to: start)
            let dx = (end.x - start.x) / 2
            path.addCurve(to: end, control1: CGPoint(x: start.x + dx, y: start.y), control2: CGPoint(x: end.x - dx, y: end.y))
            let color: Color
            switch b.node.type {
            case .pro: color = .green
            case .con: color = .red
            default: color = .secondary
            }
            let faint = b.node.drift == .offTrack || b.node.firstLine == 0
            ctx.stroke(path, with: .color(color.opacity(faint ? 0.25 : 0.55)),
                       style: StrokeStyle(lineWidth: b.node.type == .thread ? 2 : 1.4, dash: faint ? [4, 4] : []))
        }
    }
}

// MARK: - Node

struct MapNodeView: View {
    let node: MapNode
    let isCurrent: Bool
    let isSelected: Bool
    /// > 0 when the node is collapsed: how many nodes are hidden under it.
    let hiddenCount: Int
    /// Gaps (points not raised yet) folded inside a collapsed topic.
    var hiddenGaps: Int = 0
    let canCollapse: Bool
    let toggle: () -> Void

    /// An outline topic nobody has talked about yet.
    private var notYet: Bool { node.type != .root && node.firstLine == 0 && node.type != .gap }

    var body: some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 2).fill(tint).frame(width: 4)
            VStack(alignment: .leading, spacing: 1) {
                Text(node.label)
                    .font(node.type == .root || node.type == .thread ? .system(size: 14, weight: .semibold) : .system(size: 13.5))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                if let sub = subtitle {
                    Text(sub).font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            EvidenceBadge(status: node.evidence)
            if canCollapse {
                Button(action: toggle) {
                    if hiddenCount > 0 {
                        Text("+\(hiddenCount)").font(.system(size: 10, weight: .bold).monospacedDigit())
                            .padding(.horizontal, 5).padding(.vertical, 2)
                            .background(Capsule().fill(Color.secondary.opacity(0.18)))
                    } else {
                        Image(systemName: "chevron.left").font(.system(size: 9, weight: .bold)).foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.borderless)
                .help(hiddenCount > 0 ? "Show \(hiddenCount) more" : "Collapse")
            }
        }
        .padding(.leading, 5).padding(.trailing, 7).padding(.vertical, 5)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8).fill(fill))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(stroke, style: StrokeStyle(lineWidth: isCurrent || isSelected ? 2.5 : 1,
                                                         dash: notYet || node.type == .gap || node.drift == .tangent ? [4, 3] : []))
        )
        .opacity(node.drift == .offTrack || notYet ? 0.55 : 1)
        .shadow(color: isCurrent ? Color.accentColor.opacity(0.45) : .clear, radius: 7)
        .help(node.summary.isEmpty ? node.label : node.summary)
        .contentShape(Rectangle())
    }

    private var subtitle: String? {
        // Glance level: a folded topic reads as its status, open gaps and one-line summary;
        // expand it (or click it) for the claims.
        if hiddenCount > 0, node.type == .thread, !isCurrent {
            var parts: [String] = []
            switch node.status {
            case "agreed": parts.append("Agreed")
            case "contested": parts.append("Contested")
            case "open": parts.append("Unresolved")
            default: break
            }
            if hiddenGaps > 0 { parts.append(hiddenGaps == 1 ? "1 gap" : "\(hiddenGaps) gaps") }
            if !node.summary.isEmpty { parts.append(node.summary) }
            if !parts.isEmpty { return parts.joined(separator: " · ") }
        }
        if isCurrent { return "Discussing now" }
        if notYet { return "Not discussed yet" }
        if let st = node.status {
            switch st {
            case "agreed": return "Agreed"
            case "contested": return "Contested"
            case "open": return "Unresolved"
            default: break
            }
        }
        switch node.drift {
        case .offTrack: return "Off track"
        case .tangent: return "Tangent"
        case .onTrack: break
        }
        switch node.type {
        case .pro: return "For"
        case .con: return "Against"
        case .question: return "Open question"
        case .gap: return "Not raised yet"
        default: return nil
        }
    }

    private var tint: Color {
        switch node.type {
        case .root: return .accentColor
        case .thread: return .blue
        case .claim: return .primary.opacity(0.5)
        case .pro: return .green
        case .con: return .red
        case .evidence: return .purple
        case .question: return .teal
        case .gap: return .yellow
        }
    }

    private var fill: Color {
        switch node.type {
        case .root: return Color.accentColor.opacity(0.16)
        case .thread: return Color.blue.opacity(0.08)
        default: return Color(nsColor: .controlBackgroundColor)
        }
    }

    private var stroke: Color {
        if isSelected || isCurrent { return .accentColor }
        if node.drift == .tangent { return .orange }
        return Color.secondary.opacity(0.35)
    }
}

struct EvidenceBadge: View {
    let status: EvidenceStatus
    var body: some View {
        switch status {
        case .none: EmptyView()
        case .unverified: badge("questionmark", .yellow, "Factual claim, not checked yet")
        case .supported: badge("checkmark", .green, "Supported by evidence")
        case .disputed: badge("xmark", .red, "Disputed by evidence")
        case .mixed: badge("plusminus", .orange, "Mixed evidence")
        }
    }

    private func badge(_ symbol: String, _ color: Color, _ help: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 8, weight: .black))
            .foregroundStyle(.white)
            .frame(width: 15, height: 15)
            .background(Circle().fill(color))
            .help(help)
    }
}

// MARK: - Inspector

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
