import Foundation
import Testing
@testable import JogCore

// D-046 · Segments : tracé allégé, découverte, passages, piste et tendance. Parcours synthétiques, sans donnée réelle.

struct PlanarPoint { var x: Double; var y: Double }

/// Positions à 1 Hz le long d'une ligne brisée (mètres), à `speed` m/s, décalées de `offset` mètres vers l'est et le nord.
func walk(_ path: [PlanarPoint], speed: Double, offset: Double = 0) -> [Position] {
    var out: [Position] = [], t = 0.0, carry = 0.0
    for (a, b) in zip(path, path.dropFirst()) {
        let length = hypot(b.x - a.x, b.y - a.y)
        var d = carry
        while d < length {
            let u = d / length
            out.append(Position(
                t_s: t, lat: 48 + (a.y + u * (b.y - a.y) + offset) / 110_540,
                lon: 2 + (a.x + u * (b.x - a.x) + offset) / (111_320 * cos(48 * Double.pi / 180))
            ))
            t += 1
            d += speed
        }
        carry = d - length
    }
    return out
}

func segmentPivot(_ key: String, _ date: DateCivile, _ positions: [Position]?, hr: Float? = 140, treadmill: Bool = false) -> ActivitePivot {
    let n = Int(positions?.last?.t_s ?? 599) + 1
    let t = (0..<n).map(Float.init)
    return ActivitePivot(
        cleSource: key, source: .healthkit, versionAdaptateur: "1", empreinteBrute: "e-\(key)", debutUtc: debutUtcDeLaDate(date),
        decalageLocal_min: 0, dateLocale: date, duree_s: Double(n), distance_m: Double(n) * 3, nom: nil, competition: false,
        sousType: treadmill ? .tapis : .route, pasFC_s: 1,
        flux: Flux(t_s: t, dist_m: t.map { $0 * 3 }, fc_bpm: hr.map { h in t.map { _ in h } }, alt_m: nil, vitesse_ms: nil, positions: positions),
        tours: []
    )
}

private func traces(_ paths: [[PlanarPoint]], speed: Double = 3) throws -> [SegmentSource] {
    try paths.enumerated().map { i, path in
        SegmentSource(key: "s\(i)", trace: try lightTrace(segmentPivot("s\(i)", "2026-09-0\(i % 9 + 1)", walk(path, speed: speed, offset: Double(i % 5) * 2))))
    }
}

private let common = [PlanarPoint(x: 0, y: 0), PlanarPoint(x: 700, y: 0), PlanarPoint(x: 700, y: 500)]

/// Cinq sorties qui partagent 1,2 km puis divergent chacune dans sa direction.
private func diverging() -> [[PlanarPoint]] {
    (0..<5).map { i in
        let angle = Double(i) * 0.6 - 0.6
        return common + [PlanarPoint(x: 700 + 1500 * cos(angle), y: 500 + 1500 * sin(angle) + (i == 0 ? 0 : 1))]
    }
}

func oval(laps: Int, centre: PlanarPoint = PlanarPoint(x: 0, y: 0)) -> [PlanarPoint] {
    let r = 36.5, half = 42.195
    var lap: [PlanarPoint] = []
    for k in 0..<36 {
        let a = -Double.pi / 2 + Double(k) / 35 * .pi
        lap.append(PlanarPoint(x: centre.x + half + r * cos(a), y: centre.y + r * sin(a)))
    }
    for k in 0..<36 {
        let a = Double.pi / 2 + Double(k) / 35 * .pi
        lap.append(PlanarPoint(x: centre.x - half + r * cos(a), y: centre.y + r * sin(a)))
    }
    return (0..<laps).flatMap { _ in lap } + [lap[0]]
}

@Suite struct SegmentTests {
    @Test func aLightTraceKeepsOnePointEvery20Metres() throws {
        let trace = try lightTrace(segmentPivot("a", "2026-09-01", walk(common, speed: 3)))
        #expect((59...61).contains(trace.lat.count))
        #expect(abs(Double(trace.t_ds.last!) / 10 - 400) < 8)
        #expect(trace.hr_dbpm.dropFirst().allSatisfy { $0 == 1400 })
    }

    @Test func aTreadmillOrGpsLessRunHasAnEmptyTrace() throws {
        #expect(try lightTrace(segmentPivot("a", "2026-09-01", nil)).lat.isEmpty)
        #expect(try lightTrace(segmentPivot("a", "2026-09-01", walk(common, speed: 3), treadmill: true)).lat.isEmpty)
    }

    @Test func aGpsJumpIsIgnored() throws {
        var positions = walk(common, speed: 3)
        positions[100].lat += 0.01
        #expect((59...61).contains(try lightTrace(segmentPivot("a", "2026-09-01", positions)).lat.count))
    }

    @Test func fiveRunsSharingAPathGiveOneSegmentCutWhereTheyDiverge() throws {
        let registry = updateSegments(SegmentRegistry(), try traces(diverging()))
        let segment = try #require(registry.segments.first)
        #expect(registry.segments.count == 1)
        #expect(Set(segment.passages.map(\.key)).count == 5)
        #expect(abs(segment.length_m - 1200) <= 140)
    }

    @Test func fourRunsAreNotEnough() throws {
        #expect(updateSegments(SegmentRegistry(), try traces(Array(diverging().prefix(4)))).segments.isEmpty)
    }

    @Test func theOppositeDirectionIsNotAPassage() throws {
        let paths = diverging() + [Array(common.reversed())]
        let registry = updateSegments(SegmentRegistry(), try traces(paths))
        #expect(registry.segments.flatMap(\.passages).allSatisfy { $0.key != "s5" })
    }

    @Test func aLongSharedPathIsSplitIntoSegmentsOfAtMost1500Metres() throws {
        let straight = [PlanarPoint(x: 0, y: 0), PlanarPoint(x: 4000, y: 0)]
        let registry = updateSegments(SegmentRegistry(), try traces(Array(repeating: straight, count: 5)))
        #expect(registry.segments.count >= 2)
        #expect(registry.segments.allSatisfy { (800...1500).contains($0.length_m) })
    }

    @Test func aNewRunJoinsAnExistingSegmentWithoutMovingIt() throws {
        let all = try traces(diverging() + [common + [PlanarPoint(x: 700, y: 900)]])
        let before = updateSegments(SegmentRegistry(), Array(all.prefix(5)))
        let after = updateSegments(before, all)
        #expect(after.segments.map(\.lat) == before.segments.map(\.lat))
        #expect(after.segments[0].passages.count == 6)
        #expect(updateSegments(after, all) == after)
    }

    @Test func aRemovedRunLosesItsPassages() throws {
        let all = try traces(diverging() + [common])
        let after = updateSegments(updateSegments(SegmentRegistry(), all), Array(all.dropLast()))
        #expect(after.segments[0].passages.count == 5)
        #expect(after.processed["s5"] == nil)
    }

    @Test func anUnnamedSegmentWithTooFewRunsDisappearsButANamedOneStays() throws {
        let all = try traces(diverging())
        var registry = updateSegments(SegmentRegistry(), all)
        #expect(updateSegments(registry, Array(all.prefix(3))).segments.isEmpty)
        registry.segments[0].name = "Le canal"
        #expect(updateSegments(registry, Array(all.prefix(3))).segments.map(\.name) == ["Le canal"])
    }

    @Test func anotherVersionRediscoversButKeepsNamesAndHiddenSegments() throws {
        let all = try traces(diverging())
        var registry = updateSegments(SegmentRegistry(), all)
        registry.segments[0].name = "Le canal"
        registry.version = VERSION_SEGMENTS - 1
        let rebuilt = updateSegments(registry, all)
        #expect(rebuilt.version == VERSION_SEGMENTS)
        #expect(rebuilt.segments.map(\.name) == ["Le canal"])
        #expect(rebuilt.segments[0].passages.count == 5)
    }

    @Test func aPassageIsTimedBetweenTheTwoGates() throws {
        let sources = try traces(diverging(), speed: 2.5)
        let segment = try #require(updateSegments(SegmentRegistry(), sources).segments.first)
        for passage in segment.passages {
            let trace = try #require(sources.first { $0.key == passage.key }?.trace)
            let timing = try #require(passageTiming(passage, on: segment, trace))
            #expect(abs(timing.duration_s / segment.length_m * 1000 - 400) < 8)
            #expect(abs((timing.hr ?? 0) - 140) < 1e-6)
            #expect(!timing.stopped)
        }
    }

    @Test func aStopInsideAPassageIsReported() throws {
        var sources = try traces(diverging())
        let segment = try #require(updateSegments(SegmentRegistry(), sources).segments.first)
        let passage = try #require(segment.passages.first)
        let i = sources.firstIndex { $0.key == passage.key }!
        for j in (passage.start + 20)..<sources[i].trace.t_ds.count { sources[i].trace.t_ds[j] += 600 }
        #expect(passageTiming(passage, on: segment, sources[i].trace)?.stopped == true)
    }

    @Test(arguments: [0, 1]) func aStopRightAtAGateIsReported(gate: Int) throws {
        var sources = try traces(diverging())
        let segment = try #require(updateSegments(SegmentRegistry(), sources).segments.first)
        let passage = try #require(segment.passages.last)
        let i = sources.firstIndex { $0.key == passage.key }!
        let timing = try #require(passageTiming(passage, on: segment, sources[i].trace))
        let instant = gate == 0 ? timing.start_s + 1 : timing.start_s + timing.duration_s - 1
        let step = sources[i].trace.t_ds.firstIndex { Double($0) / 10 > instant }!
        for j in step..<sources[i].trace.t_ds.count { sources[i].trace.t_ds[j] += 600 }
        #expect(passageTiming(passage, on: segment, sources[i].trace)?.stopped == true)
    }

    @Test func aRunWaitingAtTheStartCountsOnce() throws {
        // Gigue du GPS pendant 30 à 120 s d'arrêt au départ, tirée d'un générateur à graine fixe.
        var seed: UInt64 = 1
        func random() -> Double {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Double(seed >> 33) / Double(1 << 31) * 2 - 1
        }
        let sources = try (0..<60).map { i in
            var positions: [Position] = []
            func add(_ x: Double, _ y: Double) {
                positions.append(Position(t_s: Double(positions.count), lat: 48 + y / 110_540, lon: 2 + x / (111_320 * cos(48 * Double.pi / 180))))
            }
            for x in stride(from: -300.0, to: 0, by: 2.8) { add(x, 0) }
            var dx = 0.0, dy = 0.0
            for _ in 0..<(30 + i * 3 / 2) {
                dx = dx * 0.9 + random() * 3.5
                dy = dy * 0.9 + random() * 3.5
                add(dx, dy)
            }
            for x in stride(from: 0.0, to: 1500, by: 2.8) { add(x, 0) }
            return SegmentSource(key: "w\(i)", trace: try lightTrace(segmentPivot("w\(i)", "2026-09-01", positions)))
        }
        let straight = try lightTrace(segmentPivot("ref", "2026-09-01", walk([PlanarPoint(x: 0, y: 0), PlanarPoint(x: 1210, y: 0)], speed: 3)))
        var registry = SegmentRegistry()
        registry.segments = [RouteSegment(id: 1, name: "Le canal", hidden: false, lat: straight.lat, lon: straight.lon, passages: [])]
        let passages = updateSegments(registry, sources).segments[0].passages
        #expect(passages.count > 40)
        #expect(Set(passages.map(\.key)).count == passages.count)
    }

    @Test func aTraceThatArrivesLaterIsMatched() throws {
        let sources = try traces(diverging() + [common])
        var late = sources
        late[5].trace = LightTrace(fingerprint: sources[5].trace.fingerprint)
        let before = updateSegments(SegmentRegistry(), late)
        #expect(before.segments[0].passages.count == 5)
        #expect(updateSegments(before, sources).segments[0].passages.count == 6)
    }

    @Test func aTrackIsDetectedAndLeftOutOfSegments() throws {
        let sources = try traces(Array(repeating: oval(laps: 10), count: 5))
        #expect(trackBlocks(sources[0].trace).count == 1)
        #expect(updateSegments(SegmentRegistry(), sources).segments.isEmpty)
    }

    @Test func aBackAndForthIsNotATrack() throws {
        let shuttle = (0..<20).map { PlanarPoint(x: $0 % 2 == 0 ? 0 : 200, y: 0) }
        #expect(trackBlocks(try lightTrace(segmentPivot("a", "2026-09-01", walk(shuttle, speed: 3)))).isEmpty)
    }

    @Test func trackLapsAreCountedByFullTurns() throws {
        let trace = try lightTrace(segmentPivot("a", "2026-09-01", walk(oval(laps: 10), speed: 4)))
        let laps = trackLaps(trace, efforts: [])
        #expect((9...10).contains(laps.count))
        #expect(laps.allSatisfy { abs($0.duration_s - 100) < 4 && abs(($0.hr ?? 0) - 140) < 1e-6 })
    }

    @Test func trackLapsStartWithEachRepetition() throws {
        // Deux répétitions de 230 s à 4 m/s : deux tours pleins chacune, le reste n'est pas un tour.
        let trace = try lightTrace(segmentPivot("a", "2026-09-01", walk(oval(laps: 10), speed: 4)))
        let laps = trackLaps(trace, efforts: [150...380, 500...730])
        try #require(laps.count == 4)
        #expect(abs(laps[0].start_s - 150) < 1e-6)
        #expect(abs(laps[2].start_s - 500) < 1e-6)
    }

    @Test func aWarmUpBlockIsLeftOutWhenRepetitionsAreRunOnTheTrack() throws {
        let away = [PlanarPoint(x: 0, y: -36.5), PlanarPoint(x: 0, y: -400), PlanarPoint(x: 42, y: -36.5)]
        let trace = try lightTrace(segmentPivot("a", "2026-09-01", walk(oval(laps: 4) + away + oval(laps: 6), speed: 4)))
        #expect(trackBlocks(trace).count == 2)
        let laps = trackLaps(trace, efforts: [700...930])
        #expect(laps.count == 2)
        #expect(laps.allSatisfy { $0.start_s >= 700 })
    }

    @Test func aLapWithAStopIsNotCounted() throws {
        var trace = try lightTrace(segmentPivot("a", "2026-09-01", walk(oval(laps: 10), speed: 4)))
        let laps = trackLaps(trace, efforts: []).count
        for i in 50..<trace.t_ds.count { trace.t_ds[i] += 1800 }
        #expect(trackLaps(trace, efforts: []).count == laps - 1)
    }
}

@Suite struct SegmentTrendTests {
    private func passage(_ day: Int, _ pace: Double, _ hr: Double?, effort: PassageEffort = .easy, stopped: Bool = false) -> MeasuredPassage {
        MeasuredPassage(
            key: "s\(day)", date: "2026-09-01", startUtc_ms: Double(day) * 86_400_000, duration_s: pace, pace_skm: pace, hr: hr,
            temperature_c: nil, effort: effort, stopped: stopped
        )
    }

    @Test func fasterAtALowerHeartRateIsProgressAtEqualPace() throws {
        // 6:50 à 140 bpm puis 6:30 à 138 : 20 s/km valent 2,4 bpm, donc −4,4 bpm à allure égale.
        let passages = (0..<8).map { passage($0, 410, 140) } + (60..<68).map { passage($0, 390, 138) }
        let trend = try #require(segmentTrend(passages))
        #expect(abs(trend.hrChange_bpm + 4.4) < 1e-9)
        #expect(trend.significant)
    }

    @Test func aChangeWithinTheNoiseIsNotSignificant() throws {
        let passages = (0..<3).map { passage($0, 410, 140) } + (60..<63).map { passage($0, 390, 138) }
        #expect(try #require(segmentTrend(passages)).significant == false)
    }

    @Test func twoIsolatedPassagesGiveNoTrend() {
        #expect(segmentTrend([passage(0, 410, 140), passage(60, 390, 138)]) == nil)
    }

    @Test func onlyComparablePassagesOfTheLastEffortCount() {
        let easy = (0..<4).map { passage($0, 410, 140) }
        let hard = (60..<64).map { passage($0, 270, 170, effort: .hard) }
        #expect(segmentTrend(easy + hard) == nil)
        #expect(comparable(easy + hard).count == 4)
        #expect(comparable([passage(0, 410, 140, stopped: true), passage(1, 410, nil), passage(2, 410, 140, effort: .mixed)]).isEmpty)
    }

    @Test func aPassageIsComparedWithTheOnesBeforeItAtEqualPace() throws {
        let past = (0..<4).map { passage($0 * 7, 410, 140) }
        let now = passage(40, 390, 138), later = passage(50, 390, 120)
        let change = try #require(changeFromHabit(now, among: past + [now, later]))
        #expect(abs(change.bpm + 4.4) < 1e-9)
        #expect(!change.significant)
        #expect(try #require(changeFromHabit(passage(40, 410, 130), among: past)).significant)
        #expect(changeFromHabit(now, among: Array(past.prefix(2))) == nil)
        #expect(changeFromHabit(passage(40, 390, nil), among: past) == nil)
        #expect(changeFromHabit(passage(200, 410, 140), among: past) == nil)
    }

    @Test func theHistoryKeepsTheTwentyLastComparablePassages() throws {
        let history = try #require(passageHistory((0..<25).map { passage($0, 400, 140) }, exercise: .segment))
        #expect(history.points.count == HISTORIQUE_MAX_SEANCES)
        #expect(history.points.last?.cleSource == "s24")
        #expect(passageHistory((0..<2).map { passage($0, 400, 140) }, exercise: .segment) == nil)
    }

    @Test func effortComesFromTheRepetitionsOfTheRun() {
        let repetitions = [600.0...1200, 1300.0...1900]
        #expect(passageEffort(100...500, repetitions: repetitions, race: false) == .easy)
        #expect(passageEffort(650...1150, repetitions: repetitions, race: false) == .hard)
        #expect(passageEffort(1000...1400, repetitions: repetitions, race: false) == .mixed)
        #expect(passageEffort(2000...2400, repetitions: repetitions, race: false) == .mixed)
        #expect(passageEffort(100...500, repetitions: [], race: true) == .hard)
        #expect(passageEffort(100...500, repetitions: [], race: false) == .easy)
    }
}
