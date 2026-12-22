import Foundation
import Testing
@testable import JogCore

// D-046, ADR 0015 · Acteur des segments : relecture des flux manquants, persistance, réglages de l'athlète, suppression.

private actor Reads {
    private(set) var keys: [String] = []
    func add(_ key: String) { keys.append(key) }
}

private let path = [PlanarPoint(x: 0, y: 0), PlanarPoint(x: 1100, y: 0)]

private func pivots(_ n: Int = 5) -> [ActivitePivot] {
    (1...n).map { segmentPivot("hk:\($0)", "2026-09-0\($0)", walk(path, speed: 3)) }
}

private struct Bench {
    let root: URL
    let reads = Reads()
    let engine: Moteur
    let segments: SegmentEngine

    init(_ pivots: [ActivitePivot], root: URL? = nil, failing: Set<String> = []) async throws {
        let folder = try root ?? dossierTemporaire()
        self.root = folder
        let fluxes = Dictionary(uniqueKeysWithValues: pivots.map { ($0.cleSource, $0.flux) })
        let read: Moteur.LectureFlux = { [reads] key in
            await reads.add(key)
            if failing.contains(key) { throw CocoaError(.fileReadUnknown) }
            return fluxes[key]
        }
        engine = Moteur(stockage: Stockage(racine: folder), lireFlux: read)
        segments = SegmentEngine(storage: Stockage(racine: folder), engine: engine, readFlux: read)
        try await engine.ajouterOuMettreAJour(activites: pivots.map(PivotSansFlux.init))
    }
}

@Suite struct SegmentEngineTests {
    @Test func missingTracesAreReadOnceThenKeptOnDisk() async throws {
        let bench = try await Bench(pivots())
        defer { try? FileManager.default.removeItem(at: bench.root) }
        let overview = try #require(try await bench.segments.update())
        #expect(overview.segments.count == 1)
        #expect(overview.segments[0].passages.map(\.date) == (1...5).map { "2026-09-0\($0)" })
        #expect(await bench.reads.keys.count == 5)

        let relaunched = try await Bench(pivots(), root: bench.root)
        #expect(try await relaunched.segments.update() == overview)
        #expect(await relaunched.reads.keys.isEmpty)
    }

    @Test func aTraceKeptDuringTheImportIsNotReadAgain() async throws {
        let bench = try await Bench(pivots())
        defer { try? FileManager.default.removeItem(at: bench.root) }
        await bench.segments.keep(pivots())
        #expect(try await bench.segments.update()?.segments.count == 1)
        #expect(await bench.reads.keys.isEmpty)
    }

    @Test func anUnreadableRunIsSkippedAndRetriedNextTime() async throws {
        let bench = try await Bench(pivots(6), failing: ["hk:6"])
        defer { try? FileManager.default.removeItem(at: bench.root) }
        #expect(try await bench.segments.update()?.segments.first?.passages.count == 5)
        _ = try await bench.segments.update()
        #expect(await bench.reads.keys.filter { $0 == "hk:6" }.count == 2)
    }

    @Test func aRemovedRunLeavesTheTracesFile() async throws {
        let bench = try await Bench(pivots(6))
        defer { try? FileManager.default.removeItem(at: bench.root) }
        _ = try await bench.segments.update()
        try await bench.engine.retirer(cles: ["hk:6"])
        #expect(try await bench.segments.update()?.segments.first?.passages.count == 5)
        guard case .valeur(let traces) = try Stockage(racine: bench.root).readTraces() else { Issue.record("traces"); return }
        #expect(traces["hk:6"] == nil)
    }

    @Test func nameAndVisibilitySurviveARelaunch() async throws {
        let bench = try await Bench(pivots())
        defer { try? FileManager.default.removeItem(at: bench.root) }
        let id = try #require(try await bench.segments.update()?.segments.first?.id)
        _ = try await bench.segments.edit(id: id, name: "  Le canal ", hidden: true)
        let relaunched = try await Bench(pivots(), root: bench.root)
        let segment = try #require(try await relaunched.segments.update()?.segments.first)
        #expect(segment.name == "Le canal")
        #expect(segment.hidden)
        #expect(try await relaunched.segments.edit(id: id, name: " ", hidden: false)?.segments.first?.name == nil)
    }

    @Test func aForgottenTraceIsReadAgain() async throws {
        let bench = try await Bench(pivots())
        defer { try? FileManager.default.removeItem(at: bench.root) }
        _ = try await bench.segments.update()
        try await bench.segments.forget("hk:2")
        #expect(try await bench.segments.update()?.segments.first?.passages.count == 5)
        #expect(await bench.reads.keys.filter { $0 == "hk:2" }.count == 2)
    }

    @Test func anEmptyTraceIsReadAgainForAWeekOnly() async throws {
        let bench = try await Bench([segmentPivot("hk:1", "2026-09-01", nil), segmentPivot("hk:2", "2026-08-31", nil, treadmill: true)])
        defer { try? FileManager.default.removeItem(at: bench.root) }
        let day = Date(timeIntervalSince1970: debutUtcDeLaDate("2026-09-02") / 1000)
        _ = try await bench.segments.update(now: day)
        _ = try await bench.segments.update(now: day)
        #expect(await bench.reads.keys.sorted() == ["hk:1", "hk:1", "hk:2"])
        _ = try await bench.segments.update(now: day.addingTimeInterval(8 * 86_400))
        #expect(await bench.reads.keys.count == 3)
    }

    @Test func aRunTheEngineHasNotComputedIsNotCompared() async throws {
        let bench = try await Bench(pivots())
        defer { try? FileManager.default.removeItem(at: bench.root) }
        #expect(try await bench.segments.update()?.segments[0].passages.allSatisfy { $0.effort == .mixed } == true)
        try await bench.engine.memoriser(pivots())
        #expect(try await bench.segments.update()?.segments[0].passages.allSatisfy { $0.effort == .easy } == true)
    }

    @Test func clearingErasesTheCoordinates() async throws {
        let bench = try await Bench(pivots())
        defer { try? FileManager.default.removeItem(at: bench.root) }
        _ = try await bench.segments.update()
        try await bench.segments.clear()
        let files = try FileManager.default.contentsOfDirectory(atPath: bench.root.path)
        #expect(!files.contains("traces.json") && !files.contains("segments.json"))
    }

    @Test func clearingDuringAnUpdateWritesNothingBack() async throws {
        let all = pivots()
        let folder = try dossierTemporaire()
        defer { try? FileManager.default.removeItem(at: folder) }
        let storage = Stockage(racine: folder)
        let (started, start) = AsyncStream.makeStream(of: Void.self)
        let (released, release) = AsyncStream.makeStream(of: Void.self)
        let engine = Moteur(stockage: storage, lireFlux: { _ in nil })
        try await engine.ajouterOuMettreAJour(activites: all.map(PivotSansFlux.init))
        let segments = SegmentEngine(storage: storage, engine: engine, readFlux: { key in
            start.yield()
            for await _ in released { break }
            return all.first { $0.cleSource == key }?.flux
        })
        let update = Task { try await segments.update() }
        for await _ in started { break }
        try await segments.clear()
        release.finish()
        #expect(try await update.value == nil)
        #expect(!FileManager.default.fileExists(atPath: folder.appendingPathComponent("traces.json").path))
    }

    @Test func theImportKeepsTracesSoThatNothingIsReadTwice() async throws {
        let bench = try await Bench([])
        defer { try? FileManager.default.removeItem(at: bench.root) }
        let sync = Synchroniseur(
            source: OneRunSource(), stockage: Stockage(racine: bench.root), moteur: bench.engine, segments: bench.segments,
            decalage: { _ in 0 }
        )
        _ = try await sync.synchroniser(maintenant: Date(timeIntervalSince1970: 1_790_000_000), fuseau: .gmt)
        _ = try await bench.segments.update()
        #expect(await bench.reads.keys.isEmpty)
    }
}

private struct OneRunSource: SourceSeances {
    private let id = UUID()

    func synchroniser(ancre: Data?) async throws -> ChangementsSeances {
        ChangementsSeances(aLire: [id], ecartees: [], supprimees: [], ancre: Data([1]))
    }

    func lireSeance(uuid: UUID) async throws -> SeanceBrute? {
        let start = Date(timeIntervalSince1970: 1_789_000_000)
        return SeanceBrute(id: uuid.uuidString, activityType: 37, debut: start, fin: start.addingTimeInterval(600), dureeSecondes: 600)
    }
}
