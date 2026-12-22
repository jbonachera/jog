// Historique de l'exercice (D-039), en bas de l'écran Séance : nuage allure × FC des séances du même exercice, jusqu'à la
// séance consultée. Toucher ou glisser sélectionne la séance la plus proche : les autres s'estompent, la précédente et la
// suivante restent à demi visibles et reliées à elle, et le détail s'écrit sous le graphe (pas d'infobulle sous le doigt).
// Maquette : docs/design/maquette/seance-historique.html.
import Charts
import SwiftUI
import JogCore

struct HistoriqueExerciceView: View {
    let historique: HistoriqueExercice
    /// Bande cible de FC (sous-seuil), nil sans bande.
    var bande: ClosedRange<Double>?
    @State private var selection: Int?

    private var points: [PointHistorique] { historique.points }
    private var actuelle: PointHistorique { points[points.count - 1] }
    /// Sélection affichée : par défaut la séance précédente, pour voir d'emblée le lien avec celle-ci.
    private var choisie: Int { Self.shownIndex(selection, count: points.count) }

    /// Le nuage peut perdre des points sous une sélection, quand une synchronisation change les passages comparables.
    static func shownIndex(_ selection: Int?, count: Int) -> Int {
        max(0, min(selection ?? count - 2, count - 1))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Filet(titre: titre, contexte: contexte)
            if historique.exercice != .segment, historique.exercice != .track { depuis }
            graphique.frame(height: 240)
            panneau
            legende
        }
    }

    // MARK: - Textes

    /// Le dernier point : la séance consultée, ou le dernier passage quand le nuage n'est pas celui d'une séance (D-046).
    private var last: (name: String, sentence: String) {
        switch historique.exercice {
        case .segment: ("Dernier passage", "Le dernier passage")
        case .track: ("Dernière séance", "La dernière séance")
        default: ("Cette séance", "Cette séance")
        }
    }

    private var titre: String {
        switch historique.exercice {
        case .repetitions(let format): "Historique des \(format)"
        case .footing: "Historique des footings"
        case .course(let d): "Historique des \(ModeleApercu.nombre(d, d.rounded() == d ? 0 : 1)) km"
        case .segment: "Tes passages"
        case .track: "Tes séances sur piste"
        }
    }

    private var contexte: String {
        switch historique.exercice {
        case .repetitions: "allure × FC de fin de répétition"
        case .footing: "GAP × FC moyenne"
        case .course, .segment, .track: "allure × FC moyenne"
        }
    }

    /// Préfixe de l'allure dans le panneau : la GAP d'un footing se lit comme telle.
    private var prefixeAllure: String {
        if case .footing = historique.exercice { return "GAP " }
        return ""
    }

    private var depuis: some View {
        let premier = points[0]
        return (Text("Depuis le \(formatDate(premier.date)) : ")
            + Text(ecartAllure(actuelle, premier)).bold() + Text(", ") + Text(ecartFC(actuelle, premier)).bold() + Text("."))
            .font(.subheadline).foregroundStyle(.encre2)
    }

    private func ecartAllure(_ a: PointHistorique, _ b: PointHistorique) -> String {
        signe((a.allure_skm - b.allure_skm).rounded()) + " s/km"
    }

    private func ecartFC(_ a: PointHistorique, _ b: PointHistorique) -> String {
        signe((a.fc - b.fc).rounded()) + " bpm"
    }

    private func signe(_ v: Double) -> String {
        (v > 0 ? "+" : v < 0 ? "−" : "±") + ModeleApercu.nombre(abs(v))
    }

    // MARK: - Graphique

    private var domaineX: ClosedRange<Double> {
        let v = points.map(\.allure_skm)
        let lo = v.min() ?? 0, hi = v.max() ?? 0, marge = max(4, (hi - lo) * 0.12)
        return ((lo - marge) / 5).rounded(.down) * 5...((hi + marge) / 5).rounded(.up) * 5
    }

    private var domaineY: ClosedRange<Double> {
        let v = points.map(\.fc) + (bande.map { [$0.lowerBound, $0.upperBound] } ?? [])
        let lo = v.min() ?? 0, hi = v.max() ?? 0
        return (lo - 2).rounded(.down)...max((hi + 2).rounded(.up), lo + 8)
    }

    /// Opacité d'une séance : pleine pour la sélection, à demi pour ses voisines, très pâle pour les autres.
    private func opacite(_ i: Int) -> Double {
        switch abs(i - choisie) {
        case 0: 1
        case 1: 0.5
        default: 0.15
        }
    }

    private var voisins: [Int] { [choisie - 1, choisie, choisie + 1].filter { points.indices.contains($0) } }

    private var graphique: some View {
        let sel = points[choisie]
        return Chart {
            if let bande {
                RectangleMark(yStart: .value("bas", bande.lowerBound), yEnd: .value("haut", bande.upperBound))
                    .foregroundStyle(.bande)
            }
            // Réticule : deux pointillés fins, valeurs en accent sur les bords.
            RuleMark(x: .value("Allure", sel.allure_skm))
                .foregroundStyle(.encre3).lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3]))
                .annotation(position: .top, spacing: 2) {
                    Text(formatAllure(sel.allure_skm)).font(.caption2.monospacedDigit().weight(.semibold)).foregroundStyle(.accentFjord)
                }
            RuleMark(y: .value("FC", sel.fc))
                .foregroundStyle(.encre3).lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3]))
                .annotation(position: .top, alignment: .trailing, spacing: 2) {
                    Text(ModeleApercu.nombre(sel.fc)).font(.caption2.monospacedDigit().weight(.semibold)).foregroundStyle(.accentFjord)
                }
            // Lien avec la séance précédente et la suivante.
            ForEach(voisins, id: \.self) { i in
                LineMark(x: .value("Allure", points[i].allure_skm), y: .value("FC", points[i].fc), series: .value("s", "voisins"))
                    .foregroundStyle(.encre2).lineStyle(StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
            }
            ForEach(points.indices, id: \.self) { i in
                let p = points[i], derniere = i == points.count - 1
                if derniere {
                    PointMark(x: .value("Allure", p.allure_skm), y: .value("FC", p.fc))
                        .symbolSize(220).foregroundStyle(.fond).opacity(opacite(i))
                }
                PointMark(x: .value("Allure", p.allure_skm), y: .value("FC", p.fc))
                    .symbolSize(derniere ? 130 : 80)
                    .foregroundStyle(.accentFjord)
                    .opacity(opacite(i))
                    .annotation(position: .topTrailing, spacing: 0) {
                        if p.chaud {
                            Image(systemName: "sun.max.fill").font(.system(size: 10))
                                .foregroundStyle(Ton.attention.couleur).opacity(opacite(i))
                                .accessibilityLabel("chaud")
                        }
                    }
            }
        }
        // Plus rapide à droite.
        .chartXScale(domain: [domaineX.upperBound, domaineX.lowerBound])
        .chartYScale(domain: domaineY)
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { v in
                AxisGridLine().foregroundStyle(Color.grille)
                AxisValueLabel { if let x = v.as(Double.self) { Text(formatAllure(x)) } }
                    .font(.caption2.monospacedDigit()).foregroundStyle(Color.encre3)
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { v in
                AxisGridLine().foregroundStyle(Color.grille)
                AxisValueLabel { if let y = v.as(Double.self) { Text(ModeleApercu.nombre(y)) } }
                    .font(.caption2.monospacedDigit()).foregroundStyle(Color.encre3)
            }
        }
        // Toucher ou glisser : la sélection s'aimante sur la séance la plus proche. Simultané au défilement.
        .chartOverlay { proxy in
            GeometryReader { geometrie in
                Rectangle().fill(.clear).contentShape(Rectangle())
                    .simultaneousGesture(
                        DragGesture(minimumDistance: 0).onChanged { valeur in
                            guard let plage = proxy.plotFrame else { return }
                            let origine = geometrie[plage]
                            guard let x: Double = proxy.value(atX: valeur.location.x - origine.minX),
                                  let y: Double = proxy.value(atY: valeur.location.y - origine.minY) else { return }
                            let proche = pointLePlusProche(
                                Array(points.indices), x: { points[$0].allure_skm }, y: { points[$0].fc }, cible: (x, y),
                                etendueX: domaineX.upperBound - domaineX.lowerBound,
                                etendueY: domaineY.upperBound - domaineY.lowerBound
                            )
                            if let proche, proche != selection {
                                selection = proche
                                UISelectionFeedbackGenerator().selectionChanged()
                            }
                        }
                    )
            }
        }
        .animation(.easeOut(duration: 0.15), value: choisie)
        .accessibilityChartDescriptor(DescripteurGraphique(
            titre: titre,
            resume: "\(historique.exercice == .segment ? "Un passage" : "Une séance") par point, plus rapide à droite.",
            titreX: "Allure, plus rapide à droite",
            titreY: "FC (bpm)",
            intervalleX: domaineX,
            intervalleY: domaineY,
            libelleX: { formatAllure($0) },
            libelleY: { ModeleApercu.nombre($0) },
            series: [.init(nom: historique.exercice == .segment ? "Passages" : "Séances", continu: false, points: points.map {
                .init(x: $0.allure_skm, y: $0.fc, libelle: formatDate($0.date) + ($0.chaud ? ", chaud" : ""))
            })]
        ))
        .accessibilityAdjustableAction { sens in
            switch sens {
            case .increment: selection = min(points.count - 1, choisie + 1)
            case .decrement: selection = max(0, choisie - 1)
            @unknown default: break
            }
        }
        .accessibilityValue(resume(points[choisie]))
    }

    // MARK: - Panneau et légende

    private func resume(_ p: PointHistorique) -> String {
        "\(formatDate(p.date)), \(prefixeAllure)\(formatAllure(p.allure_skm)) par km, \(ModeleApercu.nombre(p.fc)) bpm"
    }

    private func detail(_ p: PointHistorique) -> String {
        switch historique.exercice {
        case .repetitions:
            return p.repetitions.map { "\(formatAllure($0.allure_skm))·\(ModeleApercu.nombre($0.fcFin))" }.joined(separator: "  ")
        case .footing:
            let km = "\(ModeleApercu.nombre(p.km, 1)) km"
            return p.allureBrute_skm.map { "réel \(formatAllure($0))/km · \(km)" } ?? km
        case .course:
            return p.temps_s.map { "temps \(formatTempsCourse($0))" } ?? ""
        case .segment, .track:
            return p.temps_s.map { "\(formatTempsCourse($0))\(historique.exercice == .track ? " au tour" : "")" } ?? ""
        }
    }

    private var panneau: some View {
        let p = points[choisie], estActuelle = choisie == points.count - 1
        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Text(estActuelle ? last.name : formatDate(p.date)).bold().foregroundStyle(.encre)
                if let t = p.temperature_c, p.chaud {
                    Label("\(ModeleApercu.nombre(t)) °C", systemImage: "sun.max.fill")
                        .labelStyle(.titleAndIcon).font(.caption).foregroundStyle(Ton.attention.couleur)
                }
                Text("· \(prefixeAllure)\(formatAllure(p.allure_skm))/km · ♥ \(ModeleApercu.nombre(p.fc))").foregroundStyle(.encre)
            }
            Text(detail(p)).font(.caption.monospacedDigit()).foregroundStyle(.encre2)
            if estActuelle {
                Text("Touche un autre point pour comparer.").foregroundStyle(.encre2)
            } else {
                let da = (actuelle.allure_skm - p.allure_skm).rounded(), df = (actuelle.fc - p.fc).rounded()
                (Text("\(last.sentence) face à \(historique.exercice == .segment ? "celui-ci" : "celle-ci") : ")
                    + Text(ecartAllure(actuelle, p)).foregroundStyle(da <= 0 ? Ton.bon.couleur : Ton.attention.couleur)
                    + Text(" · ")
                    + Text(ecartFC(actuelle, p)).foregroundStyle(df <= 0 ? Ton.bon.couleur : Ton.attention.couleur))
                    .foregroundStyle(.encre2)
            }
        }
        .font(.footnote.monospacedDigit())
        .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 12).fill(.surface))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(.ligne))
        .accessibilityElement(children: .combine)
    }

    private var legende: some View {
        HStack(spacing: 14) {
            if bande != nil {
                Label { Text("bande cible") } icon: { RoundedRectangle(cornerRadius: 2).fill(.bande).frame(width: 10, height: 8) }
            }
            Label { Text(last.name.lowercased()) } icon: {
                Circle().fill(.accentFjord).frame(width: 10, height: 10).overlay(Circle().stroke(.fond, lineWidth: 2))
            }
            if points.contains(where: \.chaud) {
                Label { Text("chaud (≥ \(Int(SEUIL_CHALEUR_C)) °C)") } icon: {
                    Image(systemName: "sun.max.fill").foregroundStyle(Ton.attention.couleur)
                }
            }
        }
        .font(.caption).foregroundStyle(.encre2).labelStyle(.titleAndIcon)
    }
}

#Preview("Historique 3×10′") {
    let reps: [(Double, Double, Double, Double, String)] = [
        (278, 166, 17, 0, "2026-09-08"), (275, 164, 14, 0, "2026-09-22"), (274, 163, 12, 0, "2026-10-06"),
        (271, 163, 29, 0, "2026-10-20"), (270, 161, 9, 0, "2026-11-03"), (269, 160, 8, 0, "2026-11-17"), (267, 159, 6, 0, "2026-12-01"),
    ]
    let points = reps.enumerated().map { i, r in
        PointHistorique(cleSource: "s\(i)", date: r.4, allure_skm: r.0, fc: r.1, temperature_c: r.2,
                        repetitions: [(r.0 + 1, r.1 - 4), (r.0, r.1 - 2), (r.0 - 1, r.1)], km: 12, allureBrute_skm: nil, temps_s: nil)
    }
    ScrollView {
        HistoriqueExerciceView(historique: .init(exercice: .repetitions(format: "3×10′"), points: points), bande: 155...163)
            .padding(16)
    }
    .background(Color.fond)
}
