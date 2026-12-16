import SwiftUI

/// The live argument map: one tree rooted at the central question.
///   root → threads (lines of discussion, nested for sub-discussions)
///        → claims → pro / con (and rebuttals) → evidence (linked research cards)
///   plus open questions and "gaps" (important points nobody raised).
/// Branch points are drawn as dashed purple arrows; tangents and off-track threads are
/// styled so you can see where the conversation drifted. The strip on top replays the
/// order in which the conversation visited each thread/claim.
struct ArgumentMapPanel: View {
    @ObservedObject var session: Session
    @State private var selected: String?
    @State private var collapsed: Set<String> = []
    @State private var hideOffTrack = false
    @State private var zoom: CGFloat = 1
    @State private var showLegend = false

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if !session.map.path.isEmpty {
                PathStrip(map: session.map, selected: $selected)
                Divider()
            }
            ZStack(alignment: .bottom) {
                if session.map.nodes.isEmpty {
                    emptyState
                } else {
                    MapCanvas(map: session.map, collapsed: $collapsed, selected: $selected, hideOffTrack: hideOffTrack, zoom: zoom)
                }
                if let id = selected, let node = session.map.node(id) {
                    NodeInspector(node: node, session: session, close: { selected = nil })
                        .padding(12)
                }
            }
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Argument map").font(.headline)
                Text(session.map.centralQuestion.isEmpty ? "Central question appears once the discussion starts" : session.map.centralQuestion)
                    .font(.callout).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            MapStats(map: session.map)
            Toggle("Hide off-track", isOn: $hideOffTrack).toggleStyle(.checkbox).font(.caption)
            HStack(spacing: 2) {
                Button { zoom = max(0.4, zoom - 0.15) } label: { Image(systemName: "minus.magnifyingglass") }
                Button { zoom = 1 } label: { Text("\(Int(zoom * 100))%").font(.caption.monospacedDigit()) }
                Button { zoom = min(1.8, zoom + 0.15) } label: { Image(systemName: "plus.magnifyingglass") }
            }
            .buttonStyle(.borderless)
            Button { showLegend.toggle() } label: { Image(systemName: "info.circle") }
                .buttonStyle(.borderless)
                .popover(isPresented: $showLegend) { MapLegend() }
        }
        .padding(12)
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "point.3.connected.trianglepath.dotted").font(.system(size: 40)).foregroundStyle(.tertiary)
            Text("The map builds itself as you talk").font(.headline)
            Text("Claims, the reasons for and against them, evidence and open questions appear here, grouped into threads.")
                .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 360)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Layout

struct MapLayout {
    static let nodeW: CGFloat = 210, nodeH: CGFloat = 62, colW: CGFloat = 260, rowH: CGFloat = 76, pad: CGFloat = 24

    struct Placed { let node: MapNode; let depth: Int; let frame: CGRect; let hasChildren: Bool }
    var placed: [String: Placed] = [:]
    var order: [String] = []
    var edges: [(from: String, to: String)] = []
    var size: CGSize = .zero

    /// Left-to-right tidy tree: leaves get consecutive rows, parents are centred on their children.
    static func compute(_ map: ArgumentMap, collapsed: Set<String>, hideOffTrack: Bool) -> MapLayout {
        var layout = MapLayout()
        guard let root = map.nodes.first(where: { $0.type == .root }) ?? map.nodes.first else { return layout }
        var children: [String: [MapNode]] = [:]
        for n in map.nodes where n.id != root.id {
            if hideOffTrack && n.drift == .offTrack { continue }
            children[n.parent, default: []].append(n)
        }
        for k in children.keys {
            children[k]!.sort { ($0.firstLine, typeRank($0.type), $0.label) < ($1.firstLine, typeRank($1.type), $1.label) }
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
            layout.placed[n.id] = Placed(node: n, depth: depth, frame: frame, hasChildren: !kids.isEmpty)
            layout.order.append(n.id)
            return y
        }
        place(root, depth: 0)
        layout.size = CGSize(width: pad * 2 + CGFloat(maxDepth) * colW + nodeW,
                             height: pad * 2 + max(nextRow, rowH))
        return layout
    }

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

// MARK: - Canvas

struct MapCanvas: View {
    let map: ArgumentMap
    @Binding var collapsed: Set<String>
    @Binding var selected: String?
    let hideOffTrack: Bool
    let zoom: CGFloat

    var body: some View {
        let layout = MapLayout.compute(map, collapsed: collapsed, hideOffTrack: hideOffTrack)
        ScrollViewReader { proxy in
            ScrollView([.horizontal, .vertical]) {
                ZStack(alignment: .topLeading) {
                    Canvas { ctx, _ in drawEdges(ctx, layout) }
                        .frame(width: layout.size.width, height: layout.size.height)
                    ForEach(layout.order, id: \.self) { id in
                        if let p = layout.placed[id] {
                            MapNodeView(node: p.node,
                                        isCurrent: map.currentNodeId == id,
                                        isSelected: selected == id,
                                        hasChildren: p.hasChildren,
                                        isCollapsed: collapsed.contains(id),
                                        toggleCollapse: {
                                            if collapsed.contains(id) { collapsed.remove(id) } else { collapsed.insert(id) }
                                        })
                                .frame(width: p.frame.width, height: p.frame.height)
                                .position(x: p.frame.midX, y: p.frame.midY)
                                .onTapGesture { selected = (selected == id ? nil : id) }
                                .id(id)
                        }
                    }
                }
                .frame(width: layout.size.width, height: layout.size.height, alignment: .topLeading)
                .scaleEffect(zoom, anchor: .topLeading)
                .frame(width: layout.size.width * zoom, height: layout.size.height * zoom, alignment: .topLeading)
            }
            .background(Color(nsColor: .textBackgroundColor).opacity(0.5))
            .onChange(of: map.currentNodeId) { _, new in
                guard !new.isEmpty else { return }
                withAnimation { proxy.scrollTo(new, anchor: .center) }
            }
            .onChange(of: selected) { _, new in
                if let new { withAnimation { proxy.scrollTo(new, anchor: .center) } }
            }
        }
    }

    private func drawEdges(_ ctx: GraphicsContext, _ layout: MapLayout) {
        // Tree edges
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
            case .evidence: color = .purple
            default: color = .secondary
            }
            let offTrack = b.node.drift == .offTrack
            ctx.stroke(path, with: .color(color.opacity(offTrack ? 0.25 : 0.6)),
                       style: StrokeStyle(lineWidth: b.node.type == .thread ? 2.5 : 1.6, dash: offTrack ? [4, 4] : []))
        }
        // Branch points: where the conversation diverged into a new thread.
        for (_, p) in layout.placed where !p.node.branchedFrom.isEmpty {
            guard let src = layout.placed[p.node.branchedFrom], src.node.id != p.node.parent else { continue }
            let start = CGPoint(x: src.frame.midX, y: src.frame.maxY)
            let end = CGPoint(x: p.frame.midX, y: p.frame.minY)
            var path = Path()
            path.move(to: start)
            path.addCurve(to: end,
                          control1: CGPoint(x: start.x + 60, y: start.y + 40),
                          control2: CGPoint(x: end.x - 60, y: end.y - 40))
            ctx.stroke(path, with: .color(.purple.opacity(0.7)), style: StrokeStyle(lineWidth: 1.8, dash: [7, 5]))
            // Arrow head
            var head = Path()
            head.move(to: end)
            head.addLine(to: CGPoint(x: end.x - 6, y: end.y - 10))
            head.move(to: end)
            head.addLine(to: CGPoint(x: end.x + 6, y: end.y - 10))
            ctx.stroke(head, with: .color(.purple.opacity(0.7)), lineWidth: 1.8)
        }
    }
}

// MARK: - Node

struct MapNodeView: View {
    let node: MapNode
    let isCurrent: Bool
    let isSelected: Bool
    let hasChildren: Bool
    let isCollapsed: Bool
    let toggleCollapse: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(tint)
                .frame(width: 14)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 2) {
                Text(node.label)
                    .font(node.type == .root || node.type == .thread ? .system(size: 13, weight: .bold) : .system(size: 12, weight: .medium))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 4) {
                    Text(typeName).font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary)
                    if node.drift == .tangent { tag("tangent", .orange) }
                    if node.drift == .offTrack { tag("off track", .gray) }
                    if isCurrent { tag("NOW", .accentColor) }
                }
            }
            Spacer(minLength: 0)
            VStack(spacing: 4) {
                EvidenceBadge(status: node.evidence)
                if hasChildren {
                    Button(action: toggleCollapse) {
                        Image(systemName: isCollapsed ? "chevron.right.circle.fill" : "chevron.left.circle")
                            .font(.system(size: 11))
                    }
                    .buttonStyle(.borderless)
                    .help(isCollapsed ? "Expand" : "Collapse")
                }
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 9).fill(fill))
        .overlay(
            RoundedRectangle(cornerRadius: 9)
                .strokeBorder(stroke, style: StrokeStyle(lineWidth: isCurrent || isSelected ? 3 : 1.3,
                                                         dash: node.type == .gap || node.drift != .onTrack ? [5, 3] : []))
        )
        .opacity(node.drift == .offTrack ? 0.55 : 1)
        .shadow(color: isCurrent ? Color.accentColor.opacity(0.5) : .clear, radius: 8)
        .help(node.summary.isEmpty ? node.label : node.summary)
        .contentShape(Rectangle())
    }

    private func tag(_ text: String, _ color: Color) -> some View {
        Text(text).font(.system(size: 9, weight: .heavy))
            .padding(.horizontal, 4).padding(.vertical, 1)
            .background(Capsule().fill(color.opacity(0.2)))
            .foregroundStyle(color)
    }

    private var typeName: String {
        switch node.type {
        case .root: return "CENTRAL QUESTION"
        case .thread: return "THREAD"
        case .claim: return "CLAIM"
        case .pro: return "FOR"
        case .con: return "AGAINST"
        case .evidence: return "EVIDENCE"
        case .question: return "OPEN QUESTION"
        case .gap: return "GAP · NOT RAISED"
        }
    }

    private var icon: String {
        switch node.type {
        case .root: return "target"
        case .thread: return "arrow.triangle.branch"
        case .claim: return "text.quote"
        case .pro: return "plus.circle.fill"
        case .con: return "minus.circle.fill"
        case .evidence: return "doc.text.magnifyingglass"
        case .question: return "questionmark.bubble"
        case .gap: return "lightbulb"
        }
    }

    private var tint: Color {
        switch node.type {
        case .root: return .accentColor
        case .thread: return .blue
        case .claim: return .primary
        case .pro: return .green
        case .con: return .red
        case .evidence: return .purple
        case .question: return .teal
        case .gap: return .yellow
        }
    }

    private var fill: Color {
        switch node.type {
        case .root: return Color.accentColor.opacity(0.18)
        case .thread: return Color.blue.opacity(0.10)
        case .pro: return Color.green.opacity(0.10)
        case .con: return Color.red.opacity(0.10)
        case .evidence: return Color.purple.opacity(0.10)
        case .question: return Color.teal.opacity(0.10)
        case .gap: return Color.yellow.opacity(0.08)
        case .claim: return Color(nsColor: .controlBackgroundColor)
        }
    }

    private var stroke: Color {
        if isSelected || isCurrent { return .accentColor }
        switch node.drift {
        case .tangent: return .orange
        case .offTrack: return .gray
        case .onTrack: return node.type == .gap ? .yellow : tint.opacity(0.45)
        }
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
            .font(.system(size: 9, weight: .black))
            .foregroundStyle(.white)
            .frame(width: 18, height: 18)
            .background(Circle().fill(color))
            .help(help)
    }
}

// MARK: - Conversation path, stats, inspector, legend

/// The order in which the conversation visited threads and claims, so drift and branching read left to right.
struct PathStrip: View {
    let map: ArgumentMap
    @Binding var selected: String?

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    Text("PATH").font(.system(size: 9, weight: .heavy)).foregroundStyle(.secondary)
                    ForEach(Array(map.path.enumerated()), id: \.offset) { i, id in
                        if i > 0 {
                            Image(systemName: branched(id) ? "arrow.turn.down.right" : "arrow.right")
                                .font(.system(size: 9)).foregroundStyle(branched(id) ? Color.purple : Color.secondary)
                        }
                        if let n = map.node(id) {
                            Button { selected = id } label: {
                                Text(n.label).font(.caption).lineLimit(1)
                                    .padding(.horizontal, 7).padding(.vertical, 3)
                                    .background(Capsule().fill(chipColor(n).opacity(id == map.currentNodeId ? 0.45 : 0.18)))
                                    .overlay(Capsule().strokeBorder(id == map.currentNodeId ? Color.accentColor : .clear, lineWidth: 2))
                            }
                            .buttonStyle(.plain)
                            .id(i)
                        }
                    }
                }
                .padding(.horizontal, 12).padding(.vertical, 6)
            }
            .onAppear { proxy.scrollTo(map.path.count - 1, anchor: .trailing) }
            .onChange(of: map.path.count) { _, n in withAnimation { proxy.scrollTo(n - 1, anchor: .trailing) } }
        }
    }

    private func branched(_ id: String) -> Bool { !(map.node(id)?.branchedFrom.isEmpty ?? true) }

    private func chipColor(_ n: MapNode) -> Color {
        switch n.drift {
        case .onTrack: return n.type == .thread ? .blue : .secondary
        case .tangent: return .orange
        case .offTrack: return .gray
        }
    }
}

struct MapStats: View {
    let map: ArgumentMap
    var body: some View {
        let claims = map.nodes.filter { $0.type == .claim }.count
        let unverified = map.nodes.filter { $0.evidence == .unverified }.count
        let disputed = map.nodes.filter { $0.evidence == .disputed }.count
        let offTrack = map.nodes.filter { $0.type == .thread && $0.drift != .onTrack }.count
        return HStack(spacing: 8) {
            stat("\(claims)", "claims", .primary)
            stat("\(unverified)", "unchecked", .yellow)
            stat("\(disputed)", "disputed", .red)
            stat("\(offTrack)", "drifts", .orange)
        }
    }
    private func stat(_ v: String, _ label: String, _ c: Color) -> some View {
        HStack(spacing: 3) {
            Text(v).font(.caption.weight(.bold).monospacedDigit()).foregroundStyle(c)
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .fixedSize()
    }
}

struct NodeInspector: View {
    let node: MapNode
    @ObservedObject var session: Session
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(node.label).font(.headline)
                Spacer()
                Button(action: close) { Image(systemName: "xmark.circle.fill") }.buttonStyle(.borderless)
            }
            if !node.summary.isEmpty { Text(node.summary).font(.callout) }
            if node.firstLine > 0, node.firstLine <= session.lines.count {
                let line = session.lines[node.firstLine - 1]
                Text("First said (L\(line.n)): “\(line.text)”")
                    .font(.caption).foregroundStyle(.secondary).lineLimit(3)
            }
            if !node.branchedFrom.isEmpty, let src = session.map.node(node.branchedFrom) {
                Label("Branched off from “\(src.label)”", systemImage: "arrow.triangle.branch")
                    .font(.caption).foregroundStyle(.purple)
            }
            if !node.cardId.isEmpty, let card = session.card(node.cardId) {
                CardView(card: card, session: session, compact: true)
            } else if node.evidence == .unverified {
                Button {
                    session.ask("Check this claim: \(node.summary.isEmpty ? node.label : node.summary)")
                } label: {
                    Label("Check this claim now", systemImage: "magnifyingglass")
                }
            }
        }
        .padding(14)
        .frame(maxWidth: 520, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(.regularMaterial))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.secondary.opacity(0.3)))
        .shadow(radius: 10)
    }
}

struct MapLegend: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Reading the map").font(.headline)
            legend("target", .accentColor, "Central question (from your outline, or inferred)")
            legend("arrow.triangle.branch", .blue, "Thread: one line of discussion")
            legend("text.quote", .primary, "Claim someone made")
            legend("plus.circle.fill", .green, "Reason for the claim above it")
            legend("minus.circle.fill", .red, "Reason against it, or a rebuttal")
            legend("doc.text.magnifyingglass", .purple, "Evidence from a research card")
            legend("questionmark.bubble", .teal, "Open question")
            legend("lightbulb", .yellow, "Gap: something nobody has raised yet")
            Divider()
            Text("Badges: ? unchecked fact · ✓ supported · ✗ disputed · ± mixed").font(.caption)
            Text("Dashed orange border: tangent. Faded grey: off track.").font(.caption)
            Text("Dashed purple arrow: where the conversation branched off.").font(.caption)
            Text("PATH strip: the order the conversation moved through the map.").font(.caption)
        }
        .padding(14)
        .frame(width: 340)
    }
    private func legend(_ icon: String, _ c: Color, _ text: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon).foregroundStyle(c).frame(width: 18)
            Text(text).font(.callout)
        }
    }
}
