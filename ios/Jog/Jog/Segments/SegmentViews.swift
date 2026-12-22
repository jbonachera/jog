// Écrans des segments (D-046) : la section de l'écran Séance, la liste depuis Progrès, l'écran d'un segment et la piste.
import SwiftUI
import JogCore

// MARK: - Séance

struct RunSegmentsView: View {
    let rows: [SegmentModel.Row]
    let track: TrackSession?

    var body: some View {
        if !rows.isEmpty || track != nil {
            VStack(alignment: .leading, spacing: 0) {
                Filet(titre: "Segments", contexte: "FC à allure égale, face aux 4 derniers mois")
                if let track {
                    SegmentLink(destination: .track, shape: nil, title: "Piste", subtitle: "\(SegmentModel.count(track.laps.count, "tour")) · \(SegmentModel.value(track.mean))")
                }
                ForEach(rows) { row in
                    SegmentLink(
                        destination: .segment(id: row.segment.id), shape: row.segment.shape, title: SegmentModel.title(row.segment),
                        subtitle: row.value, badge: row.change, tone: row.tone
                    )
                }
            }
        }
    }
}

struct SegmentLink: View {
    let destination: Destination
    let shape: [SegmentPoint]?
    let title: String
    let subtitle: String
    var badge: String?
    var tone: Ton = .neutre

    var body: some View {
        NavigationLink(value: destination) {
            HStack(spacing: 12) {
                Group {
                    if let shape {
                        SegmentShape(points: shape, lineWidth: 2)
                    } else {
                        Image(systemName: "oval").foregroundStyle(.accentFjord)
                    }
                }
                .frame(width: 36, height: 36)
                .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.encre).lineLimit(1)
                    Text(subtitle).font(.footnote.monospacedDigit()).foregroundStyle(.encre2)
                }
                Spacer(minLength: 8)
                if let badge {
                    Text(badge).font(.footnote.monospacedDigit().weight(.semibold))
                        .foregroundStyle(tone == .neutre ? .encre2 : tone.couleur).fixedSize()
                }
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.encre3).accessibilityHidden(true)
            }
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .bottom) { Rectangle().fill(.ligne).frame(height: 1) }
        .accessibilityElement(children: .combine)
    }
}

/// Forme du segment, nord en haut, sans fond de carte (ADR 0010) : départ en `Bon`, arrivée pleine.
struct SegmentShape: View {
    let points: [SegmentPoint]
    var lineWidth: CGFloat = 4

    var body: some View {
        Canvas { context, size in
            guard let x0 = points.map(\.x).min(), let x1 = points.map(\.x).max(),
                  let y0 = points.map(\.y).min(), let y1 = points.map(\.y).max() else { return }
            let margin = lineWidth * 2
            let scale = min((size.width - 2 * margin) / max(x1 - x0, 1), (size.height - 2 * margin) / max(y1 - y0, 1))
            let dx = (size.width - (x1 - x0) * scale) / 2, dy = (size.height - (y1 - y0) * scale) / 2
            let screen = points.map { CGPoint(x: dx + ($0.x - x0) * scale, y: size.height - dy - ($0.y - y0) * scale) }
            var path = Path()
            path.addLines(screen)
            context.stroke(path, with: .color(.accentFjord), style: .init(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
            for (point, color) in [(screen.first, Ton.bon.couleur), (screen.last, Color.accentFjord)] {
                guard let point else { continue }
                let r = lineWidth * 1.5
                context.fill(Path(ellipseIn: CGRect(x: point.x - r, y: point.y - r, width: 2 * r, height: 2 * r)), with: .color(color))
            }
        }
    }
}

// MARK: - Liste

struct SegmentListContent: View {
    let overview: SegmentsOverview
    let searching: Bool
    @State private var showsOld = false
    @State private var showsHidden = false

    var body: some View {
        let groups = SegmentModel.groups(overview.segments, track: overview.track)
        VStack(alignment: .leading, spacing: 24) {
            if searching {
                Label { Text("Analyse des tracés en cours…") } icon: { ProgressView() }
                    .font(.footnote).foregroundStyle(.encre2)
            } else if overview.segments.isEmpty && overview.track.isEmpty {
                EtatVide(texte: "Un segment apparaît quand 5 sorties suivent le même chemin, dans le même sens, sur au moins 800 m.")
            }
            VStack(spacing: 0) {
                if let last = overview.track.last {
                    SegmentLink(destination: .track, shape: nil, title: "Piste", subtitle: "\(SegmentModel.count(overview.track.count, "séance")) · dernière le \(formatDate(last.mean.date))")
                }
                rows(groups.active)
            }
            if !groups.old.isEmpty {
                DisclosureGroup("Sans passage depuis 3 mois (\(groups.old.count))", isExpanded: $showsOld) { rows(groups.old) }
            }
            if !groups.hidden.isEmpty {
                DisclosureGroup("Masqués (\(groups.hidden.count))", isExpanded: $showsHidden) { rows(groups.hidden) }
            }
        }
        .font(.subheadline)
        .tint(.encre2)
    }

    private func rows(_ segments: [SegmentOverview]) -> some View {
        LazyVStack(spacing: 0) {
            ForEach(segments) { s in
                let trend = segmentTrend(s.passages)
                SegmentLink(
                    destination: .segment(id: s.id), shape: s.shape, title: SegmentModel.title(s),
                    subtitle: "\(SegmentModel.length(s.length_m)) · \(SegmentModel.count(s.passages.count, "passage"))",
                    badge: trend.map { $0.significant ? SegmentModel.signed($0.hrChange_bpm) : "stable" },
                    tone: trend.map { !$0.significant ? .neutre : $0.hrChange_bpm < 0 ? .bon : .attention } ?? .neutre
                )
            }
        }
    }
}

struct SegmentListScreen: View {
    @Environment(ModeleApp.self) private var modele

    var body: some View {
        SegmentListContent(overview: modele.segments, searching: modele.searchingSegments)
    }
}

/// Entrée des segments dans Progrès. Le modèle manque dans les aperçus et les tests : la section n'y paraît pas.
struct SegmentsSection: View {
    @Environment(ModeleApp.self) private var modele: ModeleApp?

    var body: some View {
        if let modele, modele.searchingSegments || !modele.segments.segments.isEmpty || !modele.segments.track.isEmpty {
            let active = SegmentModel.groups(modele.segments.segments, track: modele.segments.track).active
            VStack(alignment: .leading, spacing: 0) {
                TitreSection(titre: "Segments", detail: "FC à allure égale")
                if modele.searchingSegments || !active.isEmpty || !modele.segments.track.isEmpty {
                    SegmentListContent(
                        overview: SegmentsOverview(segments: Array(active.prefix(3)), track: modele.segments.track),
                        searching: modele.searchingSegments
                    )
                    .padding(.top, 8)
                }
                NavigationLink("Tous les segments", value: Destination.segments)
                    .font(.subheadline.weight(.semibold)).padding(.top, 12)
            }
        }
    }
}

// MARK: - Un segment

private struct TrendBlock: View {
    let passages: [MeasuredPassage]

    var body: some View {
        let trend = SegmentModel.trend(passages)
        VStack(alignment: .leading, spacing: 6) {
            Text(trend.title).font(.title3.weight(.bold))
                .foregroundStyle(trend.tone == .neutre ? .encre : trend.tone.couleur)
            Text(trend.detail).font(.subheadline).foregroundStyle(.encre2)
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }
}

/// Nuage des passages comparables au dernier, ou ce qui manque pour le tracer.
private struct PassageCloud: View {
    let passages: [MeasuredPassage]
    let exercise: ExerciceHistorique

    var body: some View {
        if let history = passageHistory(passages, exercise: exercise) {
            HistoriqueExerciceView(historique: history).id(history.points.map(\.cleSource))
        } else {
            EtatVide(texte: "Le nuage demande 3 passages du même effort, sans arrêt et avec la FC.")
        }
    }
}

private struct PassageLinks: View {
    let passages: [(passage: MeasuredPassage, detail: String)]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(passages.indices.reversed(), id: \.self) { i in
                let (p, detail) = passages[i]
                NavigationLink(value: Destination.seance(cleSource: p.key)) {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(formatDateAnnee(p.date)).foregroundStyle(.encre2)
                        Spacer(minLength: 8)
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(SegmentModel.value(p)).foregroundStyle(.encre)
                            if !detail.isEmpty { Text(detail).font(.caption).foregroundStyle(.encre2) }
                        }
                    }
                    .font(.subheadline.monospacedDigit())
                    .padding(.vertical, 8)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .overlay(alignment: .bottom) { Rectangle().fill(.ligne).frame(height: 1) }
            }
        }
    }
}

struct SegmentContent: View {
    let segment: SegmentOverview

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text(SegmentModel.title(segment)).font(.title2.weight(.bold)).foregroundStyle(.encre)
                .accessibilityAddTraits(.isHeader)
            SegmentShape(points: segment.shape).frame(height: 180)
                .accessibilityLabel("Forme du segment, départ en vert")
            Text("\(SegmentModel.length(segment.length_m)) · \(SegmentModel.count(segment.passages.count, "passage"))")
                .font(.footnote.monospacedDigit()).foregroundStyle(.encre2)
            TrendBlock(passages: segment.passages)
            PassageCloud(passages: segment.passages, exercise: .segment)
            VStack(alignment: .leading, spacing: 0) {
                Filet(titre: "Passages")
                PassageLinks(passages: segment.passages.map { ($0, detail($0)) })
            }
        }
    }

    private func detail(_ p: MeasuredPassage) -> String {
        if p.stopped { return "avec arrêt, non comparé" }
        return switch p.effort {
        case .easy: ""
        case .hard: "effort soutenu"
        case .mixed: "après ou entre des répétitions, non comparé"
        }
    }
}

struct SegmentScreen: View {
    let id: Int
    @Environment(ModeleApp.self) private var modele
    @State private var renaming = false
    @State private var name = ""

    var body: some View {
        if let segment = modele.segments.segments.first(where: { $0.id == id }) {
            SegmentContent(segment: segment)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu("Actions", systemImage: "ellipsis") {
                            Button("Renommer", systemImage: "pencil") {
                                name = segment.name ?? ""
                                renaming = true
                            }
                            Button(segment.hidden ? "Afficher" : "Masquer", systemImage: segment.hidden ? "eye" : "eye.slash") {
                                edit(segment.name, hidden: !segment.hidden)
                            }
                        }
                    }
                }
                .alert("Nom du segment", isPresented: $renaming) {
                    TextField("Segment \(segment.id)", text: $name)
                    Button("Annuler", role: .cancel) {}
                    Button("Enregistrer") { edit(name, hidden: segment.hidden) }
                }
        } else {
            ContentUnavailableView("Segment introuvable", systemImage: "point.topleft.down.to.point.bottomright.curvepath")
        }
    }

    private func edit(_ name: String?, hidden: Bool) {
        Task { await modele.editSegment(id: id, name: name, hidden: hidden) }
    }
}

// MARK: - Piste

struct TrackScreen: View {
    @Environment(ModeleApp.self) private var modele

    var body: some View {
        let sessions = modele.segments.track
        VStack(alignment: .leading, spacing: 20) {
            Text("Allure moyenne des tours pleins, calculée sur 400 m (couloir 1). En séance à répétitions, les tours se comptent depuis le début de chacune.")
                .font(.footnote).foregroundStyle(.encre2)
            TrendBlock(passages: sessions.map(\.mean))
            PassageCloud(passages: sessions.map(\.mean), exercise: .track)
            VStack(alignment: .leading, spacing: 0) {
                Filet(titre: "Séances")
                PassageLinks(passages: sessions.map { ($0.mean, detail($0)) })
            }
        }
    }

    private func detail(_ s: TrackSession) -> String {
        let laps = "\(SegmentModel.count(s.laps.count, "tour")) · \(formatTempsCourse(s.mean.duration_s)) au tour"
        return s.mean.effort == .hard ? laps + " · effort soutenu" : laps
    }
}

#Preview("Segment") {
    let passages = (0..<12).map { (i: Int) -> MeasuredPassage in
        let d = Double(i), pace = 410 - d * 2, hr = 142 - Double(i % 5)
        return MeasuredPassage(
            key: "s\(i)", date: "2026-08-\(10 + i)", startUtc_ms: d * 9 * 86_400_000, duration_s: pace * 1.2, pace_skm: pace, hr: hr,
            temperature_c: i == 4 ? 28 : 15, effort: .easy, stopped: false
        )
    }
    let shape = (0...60).map { (i: Int) -> SegmentPoint in SegmentPoint(x: Double(i) * 14, y: 80 * sin(Double(i) / 8)) }
    ScrollView {
        SegmentContent(segment: SegmentOverview(
            id: 1, name: nil, hidden: false, length_m: 1200,
            shape: shape, passages: passages
        ))
        .padding(16)
    }
    .background(Color.fond)
}
