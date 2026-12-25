import SwiftUI

// The map canvas, shared by the Mac app (live map) and the iPhone app (read-only map in session detail).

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
    /// At the standard text size; `compute` scales them with the user's.
    static let nodeW: CGFloat = 250, nodeH: CGFloat = 62, colW: CGFloat = 290, rowH: CGFloat = 74, pad: CGFloat = 40
    /// One more line of small text in a node.
    static let lineH: CGFloat = 18

    struct Placed { let node: MapNode; let depth: Int; let frame: CGRect; let childCount: Int }
    var placed: [String: Placed] = [:]
    var order: [String] = []
    var edges: [(from: String, to: String)] = []
    var size: CGSize = .zero

    /// Left-to-right tidy tree: leaves get consecutive rows, parents are centred on their children.
    /// `scale` grows the nodes with the text size. `taller`: those with one more line.
    static func compute(_ map: ArgumentMap, collapsed: Set<String>, taller: Set<String> = [], scale: CGFloat = 1) -> MapLayout {
        let nodeW = nodeW * scale, nodeH = nodeH * scale, colW = colW * scale, rowH = rowH * scale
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
            let extra = taller.contains(n.id) ? lineH * scale : 0
            let y: CGFloat   // the top of the node without its extra line, which goes half above and half below
            nextRow += extra / 2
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
            nextRow += extra / 2
            let frame = CGRect(x: pad + CGFloat(depth) * colW, y: pad + y - extra / 2, width: nodeW, height: nodeH + extra)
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
    /// Nodes with a reasoning note.
    var flagged: Set<String> = []
    /// Nodes with a research card.
    var withCards: Set<String> = []
    /// Topics that other sessions of the project discuss too, and which those are: "Ep 2, 5".
    var alsoIn: [String: String] = [:]
    @Binding var selected: String?
    @Binding var zoom: CGFloat
    let fitRequest: Int
    let toggle: (String, Bool) -> Void
    /// Live map: the camera follows the talk. A finished session's map (the phone's Map tab) stays where the user puts it.
    var follow = true
    /// Where it opens: the whole map, or (the phone) the first topic at full size.
    var opensOnFirstTopic = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 1 at the standard text size. Capped: past 1.6x a node is wider than a phone.
    @ScaledMetric(relativeTo: .body) private var rawTextScale: CGFloat = 1
    private var textScale: CGFloat { min(1.6, max(1, rawTextScale)) }

    @State private var position = ScrollPosition()
    @State private var offset: CGPoint = .zero
    @State private var dragStart: CGPoint?
    @State private var zoomStart: CGFloat?
    @State private var lastInteraction = Date.distantPast
    @State private var viewport: CGSize = .zero
    @State private var didFit = false
    @State private var pendingTopic: String?

    var body: some View {
        let layout = MapLayout.compute(map, collapsed: collapsed, taller: Set(alsoIn.keys), scale: textScale)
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
                                        // A folded topic shows the badge for a note on anything inside it.
                                        hasReasoning: flagged.contains(id) || (isCollapsed && !flagged.isDisjoint(with: map.subtree(id))),
                                        hasCard: withCards.contains(id),
                                        alsoIn: alsoIn[id],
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
            .background(Color.mapBackground)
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
            .onAppear { viewport = geo.size; if geo.size.width > 100 { open(layout) } }
            .onChange(of: geo.size) { _, s in
                viewport = s
                if !didFit, s.width > 100 { open(layout) }   // the first size can be a placeholder
                // The panel grew or shrank (focus mode, a panel opened): re-frame the active topic.
                else if follow, let t = map.activeTopic, Date().timeIntervalSince(lastInteraction) > 15 { frameTopic(t, layout) }
            }
            .onChange(of: fitRequest) { fit(layout, smallest: 0.3) }   // asked for: the whole map, however small
            .onChange(of: map.currentNodeId) { _, new in if follow { keepVisible(new, layout) } }
            .onChange(of: map.activeTopic) { _, new in if follow { scheduleTopicMove(new) } }
            .onChange(of: layout.size) { _, _ in layoutChanged(layout) }
            .onChange(of: selected) { _, new in if let new { center(new, layout) } }
        }
    }

    /// A calm camera. Within a topic it only moves when the current node is out of view. When the talk
    /// moves to another topic it waits until that topic has held for `hold` seconds, so a passing mention
    /// doesn't swing the map around. It never moves within 15 s of the user touching the map.
    private static let hold: TimeInterval = 20

    /// Folding and unfolding changes the layout: keep the active topic in view.
    private func layoutChanged(_ layout: MapLayout) {
        guard follow, let t = map.activeTopic, Date().timeIntervalSince(lastInteraction) > 15 else { return }
        frameTopic(t, layout)
    }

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
            let l = MapLayout.compute(map, collapsed: collapsed, taller: Set(alsoIn.keys), scale: textScale)
            frameTopic(topic, l)
        }
    }

    private func center(_ id: String, _ layout: MapLayout) {
        guard let p = layout.placed[id] else { return }
        let x = p.frame.midX * zoom - viewport.width / 2
        let y = p.frame.midY * zoom - viewport.height / 2
        withAnimation(.unlessReduced(reduceMotion, .easeInOut(duration: 0.4))) { position.scrollTo(point: CGPoint(x: max(0, x), y: max(0, y))) }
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
        withAnimation(.unlessReduced(reduceMotion, .easeInOut(duration: 0.5))) { zoom = z }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            withAnimation(.unlessReduced(reduceMotion, .easeInOut(duration: 0.5))) { position.scrollTo(point: CGPoint(x: max(0, x), y: max(0, y))) }
        }
    }

    private func open(_ layout: MapLayout) {
        guard opensOnFirstTopic, let first = map.topics.min(by: { ($0.firstLine > 0 ? $0.firstLine : .max) < ($1.firstLine > 0 ? $1.firstLine : .max) }),
              let p = layout.placed[first.id] else { return fit(layout) }
        didFit = true
        zoom = 1
        // Its left edge at the margin, so what hangs off it shows too.
        position.scrollTo(point: CGPoint(x: max(0, p.frame.minX - Space.large), y: max(0, p.frame.midY - viewport.height / 2)))
    }

    private func fit(_ layout: MapLayout, smallest: CGFloat = 0.65) {
        guard viewport.width > 0, layout.size.width > 0 else { return }
        didFit = true
        // On its own it never goes so small that labels can't be read: a tall map scrolls instead.
        let z = min(viewport.width / layout.size.width, viewport.height / layout.size.height)
        withAnimation(.unlessReduced(reduceMotion, .default)) { zoom = min(1.2, max(smallest, z)) }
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
    var hasReasoning = false
    var hasCard = false
    var alsoIn: String? = nil
    let canCollapse: Bool
    let toggle: () -> Void
    @Environment(\.sessionLanguage) private var language

    #if os(macOS)
    private static let labelFont = Font.body, subFont = Font.subheadline, hitWidth: CGFloat = 32
    #else
    private static let labelFont = Font.footnote, subFont = Font.caption2, hitWidth: CGFloat = 44
    #endif

    /// An outline topic nobody has talked about yet.
    private var notYet: Bool { node.type != .root && node.firstLine == 0 && node.type != .gap }

    var body: some View {
        HStack(spacing: Space.small) {
            RoundedRectangle(cornerRadius: 2).fill(tint).frame(width: 4)
            VStack(alignment: .leading, spacing: 1) {
                Text(language.shown(node.label))
                    .font(node.type == .root || node.type == .thread ? Self.labelFont.weight(.semibold) : Self.labelFont)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                if let sub = subtitle {
                    Text(sub).font(Self.subFont).foregroundStyle(.secondary).lineLimit(1)
                }
                if let alsoIn {
                    Label(language.text(.alsoIn, alsoIn), systemImage: "link").labelStyle(.symbolAndText)
                        .font(Self.subFont).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            if hasReasoning { ReasoningBadge() }
            EvidenceBadge(status: node.evidence, hasCard: hasCard)
            if canCollapse {
                Button(action: toggle) {
                    Group {
                        if hiddenCount > 0 {
                            Text("+\(hiddenCount)").font(Self.subFont.weight(.semibold).monospacedDigit())
                                .padding(.horizontal, Space.small).padding(.vertical, 2)
                                .background(.quaternary, in: Capsule())
                        } else {
                            Image(systemName: "chevron.left").font(Self.subFont.weight(.semibold))
                        }
                    }
                    .foregroundStyle(.secondary)
                    .frame(minWidth: Self.hitWidth, maxHeight: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(hiddenCount > 0 ? "Show \(hiddenCount) more" : "Collapse")
                .accessibilityLabel(hiddenCount > 0 ? "Show \(hiddenCount) more under \(node.label)" : "Collapse \(node.label)")
            }
        }
        .padding(.leading, Space.small).padding(.trailing, canCollapse ? 0 : Space.small).padding(.vertical, 5)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Corner.node).fill(fill))
        .overlay(
            RoundedRectangle(cornerRadius: Corner.node)
                .strokeBorder(stroke, style: StrokeStyle(lineWidth: isCurrent || isSelected ? 2.5 : 1,
                                                         dash: notYet || node.type == .gap || node.drift == .tangent ? [4, 3] : []))
        )
        .opacity(node.drift == .offTrack || notYet ? 0.55 : 1)
        .shadow(color: isCurrent ? Color.accentColor.opacity(0.45) : .clear, radius: 7)
        .help(node.summary.isEmpty ? language.shown(node.label) : node.summary)
        .contentShape(Rectangle())
    }

    private var subtitle: String? {
        // Glance level: a folded topic reads as its status, open gaps and one-line summary;
        // expand it (or click it) for the claims.
        if hiddenCount > 0, node.type == .thread, !isCurrent {
            var parts: [String] = []
            if let status = ClaimStatus(node.status) { parts.append(status.title(in: language)) }
            if hiddenGaps > 0 { parts.append(language.count(hiddenGaps, .gap, .gaps)) }
            if !node.summary.isEmpty { parts.append(node.summary) }
            if !parts.isEmpty { return parts.joined(separator: " · ") }
        }
        if isCurrent { return language[.discussingNow] }
        if notYet { return language[.notDiscussedYet] }
        if let status = ClaimStatus(node.status) { return status.title(in: language) }
        switch node.drift {
        case .offTrack: return language[.offTrack]
        case .tangent: return language[.tangent]
        case .onTrack: break
        }
        switch node.type {
        case .pro: return language[.forSide]
        case .con: return language[.against]
        case .question: return language[.openQuestion]
        case .gap: return language[.notRaisedYet]
        default: return nil
        }
    }

    private var tint: Color { node.type.tint }

    private var fill: Color {
        switch node.type {
        case .root: return Color.accentColor.opacity(0.16)
        case .thread: return Color.blue.opacity(0.08)
        default: return Color.nodeBackground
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
    /// A card about this point with no verdict of its own: a figure, or the answer to a question.
    var hasCard = false
    @Environment(\.sessionLanguage) private var language
    var body: some View {
        switch status {
        case .none where hasCard, .unverified where hasCard: badge("doc.text.magnifyingglass", .secondary, language[.cardAboutThis])
        case .none: EmptyView()
        case .unverified: badge("questionmark.circle.fill", .yellow, language[.claimNotChecked])
        case .supported: badge("checkmark.circle.fill", .green, language[.supportedByEvidence])
        case .disputed: badge("xmark.circle.fill", .red, language[.disputedByEvidence])
        case .mixed: badge("plusminus.circle.fill", .orange, language[.mixedEvidence])
        }
    }

    private func badge(_ symbol: String, _ color: Color, _ help: String) -> some View {
        Image(systemName: symbol)
            .foregroundStyle(color)
            .help(help)
            .accessibilityLabel(help)
    }
}
