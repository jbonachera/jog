// Acteur des segments (D-046, ADR 0015) : garde les tracés allégés et le registre, relit les flux manquants et prépare
// l'affichage. À part du `Moteur` : la Vue ne porte aucune coordonnée, et une relecture longue ne retarde pas les recalculs.
import Foundation

private let PARALLEL_READS = 4
/// Les tracés relus sont écrits par paquets : une relecture interrompue reprend où elle en était.
private let WRITE_EVERY = 40
/// Le tracé peut arriver dans Santé après la séance : un tracé vide est relu pendant ce délai.
private let LATE_ROUTE_MS = 7 * 86_400_000.0

public actor SegmentEngine {
    private let storage: Stockage
    private let engine: Moteur
    private let readFlux: Moteur.LectureFlux
    private var loaded = false
    private var traces: [String: LightTrace] = [:]
    private var registry = SegmentRegistry()
    private var unsaved = 0
    /// Incrémenté par `clear` : une mise à jour en cours n'écrit alors plus rien.
    private var generation = 0

    public init(storage: Stockage, engine: Moteur, readFlux: @escaping Moteur.LectureFlux) {
        self.storage = storage
        self.engine = engine
        self.readFlux = readFlux
    }

    /// Garde le tracé des séances dont le flux vient d'être lu (import). Un échec n'arrête pas l'import : la séance sera relue.
    public func keep(_ pivots: [ActivitePivot]) {
        guard (try? loadIfNeeded()) != nil else { return }
        for pivot in pivots {
            guard let trace = try? lightTrace(pivot) else { continue }
            store(trace, for: pivot.cleSource)
        }
        if unsaved >= WRITE_EVERY { try? saveTraces() }
    }

    /// Relit les flux manquants, met les segments à jour et rend l'affichage. nil si les données ont été effacées entre-temps.
    public func update(now: Date = Date()) async throws -> SegmentsOverview? {
        try loadIfNeeded()
        let mine = generation
        let runs = try await engine.segmentRuns()
        try Task.checkCancellation()
        guard mine == generation else { return nil }

        let keptBefore = Set(traces.keys)
        let missing = runs.map(\.pivot).filter { pivot in
            guard let trace = traces[pivot.cleSource], trace.fingerprint == traceFingerprint(EmpreinteActivite(pivot)) else { return true }
            return trace.lat.isEmpty && pivot.sousType != .tapis
                && now.timeIntervalSince1970 * 1000 - pivot.debutUtc < LATE_ROUTE_MS
        }
        try await withThrowingTaskGroup(of: (String, LightTrace?).self) { [readFlux] group in
            var next = missing.reversed().makeIterator()
            func launch() {
                guard let pivot = next.next() else { return }
                group.addTask {
                    do {
                        guard let flux = try await readFlux(pivot.cleSource) else { return (pivot.cleSource, nil) }
                        return (pivot.cleSource, try lightTrace(pivot.avecFlux(flux)))
                    } catch let cancellation as CancellationError {
                        throw cancellation
                    } catch {
                        return (pivot.cleSource, nil)
                    }
                }
            }
            for _ in 0..<PARALLEL_READS { launch() }
            while let (key, trace) = try await group.next() {
                guard mine == generation else { group.cancelAll(); return }
                if let trace { store(trace, for: key) }
                if unsaved >= WRITE_EVERY { try saveTraces() }
                launch()
            }
        }
        guard mine == generation else { return nil }

        let known = Set(runs.map(\.pivot.cleSource))
        // Une séance importée pendant la relecture n'est pas dans `runs` : son tracé reste pour la mise à jour suivante.
        for key in keptBefore where !known.contains(key) && traces[key] != nil {
            traces[key] = nil
            unsaved += 1
        }
        if unsaved > 0 { try saveTraces() }
        let sources = runs.compactMap { run in
            traces[run.pivot.cleSource].map { SegmentSource(key: run.pivot.cleSource, trace: $0) }
        }
        var updated = await search(registry, sources)
        try Task.checkCancellation()
        guard mine == generation else { return nil }
        for edited in registry.segments {
            guard let i = updated.segments.firstIndex(where: { $0.id == edited.id }) else { continue }
            updated.segments[i].name = edited.name
            updated.segments[i].hidden = edited.hidden
        }
        if updated != registry {
            try storage.writeSegments(updated)
            registry = updated
        }
        return overview(runs)
    }

    /// Nomme (un nom vide retire le nom) ou masque un segment, puis rend l'affichage.
    public func edit(id: Int, name: String?, hidden: Bool) async throws -> SegmentsOverview? {
        try loadIfNeeded()
        let mine = generation
        let runs = try await engine.segmentRuns()
        guard mine == generation, let i = registry.segments.firstIndex(where: { $0.id == id }) else { return nil }
        var edited = registry
        let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        edited.segments[i].name = trimmed.isEmpty ? nil : trimmed
        edited.segments[i].hidden = hidden
        try storage.writeSegments(edited)
        registry = edited
        return overview(runs)
    }

    /// Oublie le tracé d'une séance, pour que la prochaine mise à jour le relise (« Recharger depuis Santé », D-033).
    public func forget(_ key: String) throws {
        try loadIfNeeded()
        guard traces.removeValue(forKey: key) != nil else { return }
        try saveTraces()
    }

    /// Efface les tracés et les segments (D-016).
    public func clear() throws {
        generation += 1
        traces = [:]
        registry = SegmentRegistry()
        unsaved = 0
        loaded = false
        try storage.deleteSegments()
    }

    /// Hors de l'acteur : la première recherche est longue et ne doit retenir ni l'import, ni une édition, ni l'effacement.
    @concurrent private nonisolated func search(_ registry: SegmentRegistry, _ sources: [SegmentSource]) async -> SegmentRegistry {
        updateSegments(registry, sources)
    }

    // MARK: - État

    private func loadIfNeeded() throws {
        guard !loaded else { return }
        if case .valeur(let read) = try storage.readTraces() { traces = read }
        switch try storage.readSegments() {
        case .valeur(let read): registry = read
        case .illisible: storage.mettreDeCote("segments.json")
        case .absent: break
        }
        loaded = true
    }

    private func store(_ trace: LightTrace, for key: String) {
        guard traces[key] != trace else { return }
        traces[key] = trace
        unsaved += 1
    }

    private func saveTraces() throws {
        try storage.writeTraces(traces)
        unsaved = 0
    }

    // MARK: - Affichage

    private func overview(_ runs: [(pivot: PivotSansFlux, run: SeanceIntrinseque?)]) -> SegmentsOverview {
        let byKey = Dictionary(uniqueKeysWithValues: runs.map { ($0.pivot.cleSource, $0) })
        func repetitions(_ run: SeanceIntrinseque?) -> [ClosedRange<Double>] {
            (run?.repetitions ?? []).filter { $0.debut_s.isFinite && $0.duree_s > 0 }.map { $0.debut_s...($0.debut_s + $0.duree_s) }
        }
        func race(_ run: SeanceIntrinseque?) -> Bool { run.map { $0.marquage != .aucun } ?? false }

        let segments = registry.segments.map { segment -> SegmentOverview in
            let passages = segment.passages.compactMap { p -> MeasuredPassage? in
                guard let (pivot, run) = byKey[p.key], let trace = traces[p.key],
                      let timing = passageTiming(p, on: segment, trace) else { return nil }
                return MeasuredPassage(
                    key: p.key, date: pivot.dateLocale, startUtc_ms: pivot.debutUtc + timing.start_s * 1000,
                    duration_s: timing.duration_s, pace_skm: timing.duration_s / segment.length_m * 1000, hr: timing.hr,
                    temperature_c: run?.temperature_c,
                    effort: run == nil ? .mixed : passageEffort(
                        timing.start_s...(timing.start_s + timing.duration_s), repetitions: repetitions(run), race: race(run)
                    ),
                    stopped: timing.stopped
                )
            }.sorted { $0.startUtc_ms < $1.startUtc_ms }
            let origin = Origin(lat: Double(segment.lat.first ?? 0) / 1e6, lon: Double(segment.lon.first ?? 0) / 1e6)
            return SegmentOverview(
                id: segment.id, name: segment.name, hidden: segment.hidden, length_m: segment.length_m,
                shape: zip(segment.lat, segment.lon).map {
                    let p = origin.project(Double($0) / 1e6, Double($1) / 1e6)
                    return SegmentPoint(x: p.x, y: p.y)
                },
                passages: passages
            )
        }
        let track = runs.compactMap { pivot, run -> TrackSession? in
            guard let run, let trace = traces[pivot.cleSource] else { return nil }
            let efforts = repetitions(run)
            let laps = trackLaps(trace, efforts: efforts)
            guard let first = laps.first else { return nil }
            let duration = laps.reduce(0) { $0 + $1.duration_s }
            let measured = laps.filter { $0.hr != nil }
            let weight = measured.reduce(0) { $0 + $1.duration_s }
            let inRepetition = efforts.contains { $0.contains(first.start_s) }
            return TrackSession(laps: laps, mean: MeasuredPassage(
                key: pivot.cleSource, date: pivot.dateLocale, startUtc_ms: pivot.debutUtc + first.start_s * 1000,
                duration_s: duration / Double(laps.count), pace_skm: duration / Double(laps.count) / TRACK_LAP_M * 1000,
                hr: weight > 0 ? measured.reduce(0) { $0 + ($1.hr ?? 0) * $1.duration_s } / weight : nil,
                temperature_c: run.temperature_c, effort: inRepetition || race(run) ? .hard : .easy, stopped: false
            ))
        }
        return SegmentsOverview(
            segments: segments.sorted { ($0.passages.last?.startUtc_ms ?? 0) > ($1.passages.last?.startUtc_ms ?? 0) }, track: track
        )
    }
}
