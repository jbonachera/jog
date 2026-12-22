// Écrans des segments (D-046) : phrases de tendance, lignes de la séance, tri de la liste, et tenue à 320 pt.
import SwiftUI
import Testing
import UIKit
import JogCore
@testable import Jog

private func passage(
    _ day: Int, _ pace: Double, _ hr: Double?, key: String? = nil, effort: PassageEffort = .easy, stopped: Bool = false
) -> MeasuredPassage {
    let date = Date(timeIntervalSince1970: 1_780_000_000 + Double(day) * 86_400).formatted(.iso8601.year().month().day())
    return MeasuredPassage(
        key: key ?? "s\(day)", date: date, startUtc_ms: 1_780_000_000_000 + Double(day) * 86_400_000, duration_s: pace * 1.2,
        pace_skm: pace, hr: hr, temperature_c: 27, effort: effort, stopped: stopped
    )
}

private func segment(_ id: Int, _ passages: [MeasuredPassage], name: String? = nil, hidden: Bool = false) -> SegmentOverview {
    SegmentOverview(
        id: id, name: name, hidden: hidden, length_m: 1200,
        shape: (0...60).map { SegmentPoint(x: Double($0) * 14, y: 80 * sin(Double($0) / 8)) }, passages: passages
    )
}

private let progressing = (0..<8).map { passage($0, 410, 140) } + (60..<68).map { passage($0, 390, 138) }

@Suite("Segments")
struct SegmentScreenTests {
    @Test func aSegmentWithoutNameIsNumbered() {
        #expect(SegmentModel.title(segment(3, [])) == "Segment 3")
        #expect(SegmentModel.title(segment(3, [], name: "Le canal")) == "Le canal")
        #expect(SegmentModel.length(1240) == "1,2 km")
        #expect(SegmentModel.count(1, "tour") == "1 tour")
        #expect(SegmentModel.count(2, "tour") == "2 tours")
    }

    @MainActor
    @Test func aSelectionSurvivesACloudThatShrinks() {
        #expect(HistoriqueExerciceView.shownIndex(11, count: 4) == 3)
        #expect(HistoriqueExerciceView.shownIndex(nil, count: 4) == 2)
        #expect(HistoriqueExerciceView.shownIndex(1, count: 4) == 1)
    }

    @Test func aSignificantTrendIsAnnouncedAndComparesThePaces() {
        let trend = SegmentModel.trend(progressing)
        #expect(trend.title == "En progrès : −4 bpm à allure égale")
        #expect(trend.tone == .bon)
        #expect(trend.detail == "6:50 /km à 140 bpm avant, 6:30 /km à 138 bpm sur les 28 derniers jours.")
        let reversed = (0..<8).map { passage($0, 390, 138) } + (60..<68).map { passage($0, 410, 140) }
        #expect(SegmentModel.trend(reversed).title == "En recul : +4 bpm à allure égale")
        #expect(SegmentModel.trend(reversed).tone == .attention)
    }

    @Test func aTrendWithinTheNoiseIsStable() {
        let trend = SegmentModel.trend((0..<4).map { passage($0, 410, 140) } + (60..<64).map { passage($0, 410, 139) })
        #expect(trend.title == "Stable")
        #expect(trend.tone == .neutre)
    }

    @Test func tooFewPassagesSayWhatIsMissing() {
        #expect(SegmentModel.trend([passage(0, 410, 140)]).title == "Pas encore de tendance")
    }

    @Test func aRunListsItsPassagesInRunningOrderWithoutHiddenSegments() {
        let run = [passage(70, 390, 130, key: "moi")]
        let later = [passage(71, 400, 150, key: "moi", stopped: true)]
        let rows = SegmentModel.rows(
            SegmentsOverview(segments: [
                segment(1, later), segment(2, progressing + run), segment(3, run, hidden: true), segment(4, progressing),
            ]), run: "moi"
        )
        #expect(rows.map(\.segment.id) == [2, 1])
        #expect(rows[0].value == "6:30 /km · 130 bpm")
        #expect(rows[0].change == "−10 bpm")
        #expect(rows[0].tone == .bon)
        #expect(rows[1].change == "avec arrêt")
    }

    @Test func theListSeparatesActiveOldAndHiddenSegments() {
        let groups = SegmentModel.groups([
            segment(1, [passage(0, 400, 140)]), segment(2, [passage(200, 400, 140)]), segment(3, [passage(150, 400, 140)], hidden: true),
        ], track: [])
        #expect(groups.active.map(\.id) == [2])
        #expect(groups.old.map(\.id) == [1])
        #expect(groups.hidden.map(\.id) == [3])
    }

    @MainActor
    @Test(arguments: renduLargeursEcran, [DynamicTypeSize.large, .xxLarge])
    func segmentRowsAndScreenFitTheWidth(width: CGFloat, size: DynamicTypeSize) {
        let long = segment(12, progressing + [passage(70, 390, 130, key: "moi")], name: "La grande allée de la forêt jusqu'au rond-point")
        let overview = SegmentsOverview(segments: [long])
        let views: [AnyView] = [
            AnyView(RunSegmentsView(rows: SegmentModel.rows(overview, run: "moi"), track: nil)),
            AnyView(SegmentContent(segment: long)),
            AnyView(SegmentListContent(overview: overview, searching: false)),
        ]
        for view in views {
            let host = UIHostingController(rootView: view.padding(.horizontal, renduGouttiere)
                .environment(\.locale, Locale(identifier: "fr_FR")).environment(\.dynamicTypeSize, size))
            #expect(host.view.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).width <= width + 0.5)
        }
    }
}
