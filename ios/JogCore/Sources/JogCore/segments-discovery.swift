import Foundation

private struct Cell: Hashable {
    var place: Int
    var x: Int
    var y: Int
}

/// Points des tracés rangés par case de la largeur du couloir : les voisins d'un point sont dans les neuf cases autour.
private struct PointGrid {
    private var cells: [Cell: [(line: Int, point: Int)]] = [:]

    init(_ lines: [PlanarLine], where kept: (Int, Int) -> Bool) {
        for (l, line) in lines.enumerated() {
            for p in 0..<line.count where kept(l, p) { cells[Self.cell(line, p), default: []].append((l, p)) }
        }
    }

    private static func cell(_ line: PlanarLine, _ p: Int) -> Cell {
        Cell(place: line.place, x: Int((line.x[p] / SEGMENT_CORRIDOR_M).rounded(.down)), y: Int((line.y[p] / SEGMENT_CORRIDOR_M).rounded(.down)))
    }

    /// Points des autres tracés dans le couloir autour de `line[p]`, courus dans le même sens.
    func neighbours(_ line: PlanarLine, _ p: Int, _ body: (_ line: Int, _ point: Int, _ distance: Double) -> Void, in lines: [PlanarLine]) {
        let c = Self.cell(line, p)
        for dx in -1...1 {
            for dy in -1...1 {
                for (l, q) in cells[Cell(place: c.place, x: c.x + dx, y: c.y + dy)] ?? [] {
                    let other = lines[l]
                    let d = hypot(other.x[q] - line.x[p], other.y[q] - line.y[p])
                    if d < SEGMENT_CORRIDOR_M, line.hx[p] * other.hx[q] + line.hy[p] * other.hy[q] > 0.6 { body(l, q, d) }
                }
            }
        }
    }
}

/// Portion `start…end` d'une ligne de référence suivie sans interruption par un autre tracé, de `from` à `to`.
private struct Follow {
    var line: Int
    var start: Int
    var from: Int
    var end: Int
    var to: Int
}

/// Portions de `reference` suivies par d'autres tracés. Les deux avancent ensemble : quatre points manqués au plus, et une
/// longueur égale à 8 % près, sinon c'est un détour.
private func follows(_ reference: PlanarLine, _ grid: PointGrid, _ lines: [PlanarLine], excluding: Int? = nil, minSteps: Int) -> [Follow] {
    var active: [Int: [Follow]] = [:]
    var done: [Follow] = []
    func close(_ f: Follow) {
        let steps = f.end - f.start
        if steps >= minSteps, Double(abs(f.to - f.from - steps)) <= 0.08 * Double(steps) + 1 { done.append(f) }
    }
    for i in 0..<reference.count {
        var near: [Int: [(point: Int, distance: Double)]] = [:]
        grid.neighbours(reference, i, { l, p, d in
            if l != excluding { near[l, default: []].append((p, d)) }
        }, in: lines)
        for (l, candidates) in near {
            var used: [Int] = []
            var kept: [Follow] = []
            for var f in active[l] ?? [] {
                let gap = i - f.end
                guard gap <= 4 else { close(f); continue }
                func drift(_ p: Int) -> Int { abs(p - f.to - gap) }
                let best = candidates.filter { $0.point >= f.to && drift($0.point) <= 3 }
                    .min { Double(drift($0.point)) * 8 + $0.distance < Double(drift($1.point)) * 8 + $1.distance }
                if let best {
                    f.end = i
                    f.to = best.point
                    used.append(best.point)
                }
                kept.append(f)
            }
            for c in candidates.sorted(by: { $0.distance < $1.distance }) where !used.contains(where: { abs($0 - c.point) <= 3 }) {
                kept.append(Follow(line: l, start: i, from: c.point, end: i, to: c.point))
                used.append(c.point)
            }
            active[l] = kept
        }
    }
    active.values.joined().forEach(close)
    return done
}

private func excess(_ f: Follow, _ line: PlanarLine) -> Int { abs(f.to - f.from - (line.count - 1)) }

private struct Candidate {
    var score: Int
    var line: Int
    var range: ClosedRange<Int>
}

/// Les bornes d'un segment se cherchent tous les 100 m.
private let BOUND_STEPS = 5

/// Meilleure portion de `free` : le nombre d'autres sorties qui la suivent en entier × sa longueur, plafonnée.
private func bestPortion(_ l: Int, _ lines: [PlanarLine], _ free: [Bool], _ grid: PointGrid) -> Candidate? {
    var best: Candidate?
    var i = 0
    while i < free.count {
        guard free[i] else { i += 1; continue }
        var j = i
        while j < free.count, free[j] { j += 1 }
        defer { i = j }
        guard j - i > SEGMENT_MIN_STEPS else { continue }
        let found = follows(lines[l].slice(i...(j - 1)), grid, lines, excluding: l, minSteps: SEGMENT_MIN_STEPS - 2)
        let bounds = (j - 1 - i) / BOUND_STEPS
        for u in 0...bounds {
            var furthest: [Int: Int] = [:]
            for f in found where f.start <= u * BOUND_STEPS { furthest[f.line] = max(furthest[f.line] ?? 0, f.end / BOUND_STEPS) }
            var ends = [Int](repeating: 0, count: bounds + 1)
            for e in furthest.values { ends[e] += 1 }
            var others = 0
            for v in stride(from: bounds, through: u, by: -1) {
                others += ends[v]
                let steps = (v - u) * BOUND_STEPS
                guard others >= SEGMENT_MIN_RUNS - 1, (SEGMENT_MIN_STEPS...SEGMENT_MAX_STEPS).contains(steps) else { continue }
                let score = others * steps
                if score > best?.score ?? 0 {
                    best = Candidate(score: score, line: l, range: (i + u * BOUND_STEPS)...(i + v * BOUND_STEPS))
                }
            }
        }
    }
    return best
}

/// Met à jour les segments pour ces tracés, donnés du plus ancien au plus récent. Un segment trouvé ne bouge plus : une
/// nouvelle sortie s'y rattache, et de nouveaux segments ne se cherchent que sur ses portions encore libres. Si la tâche est
/// annulée, le résultat est incomplet : l'appelant le jette.
public func updateSegments(_ previous: SegmentRegistry, _ sources: [SegmentSource]) -> SegmentRegistry {
    var registry = previous
    if registry.version != VERSION_SEGMENTS {
        registry.version = VERSION_SEGMENTS
        registry.processed = [:]
        registry.segments = registry.segments.filter { $0.name != nil || $0.hidden }
        for s in registry.segments.indices { registry.segments[s].passages = [] }
    }
    let stamps = Dictionary(uniqueKeysWithValues: sources.map { ($0.key, $0.stamp) })
    let stale = Set(registry.processed.filter { stamps[$0.key] != $0.value }.keys)
    let fresh = Set(sources.indices.filter { registry.processed[sources[$0].key] != stamps[sources[$0].key] })
    guard !stale.isEmpty || !fresh.isEmpty else { return registry }
    for s in registry.segments.indices { registry.segments[s].passages.removeAll { stale.contains($0.key) } }
    registry.processed = stamps

    var places = Places()
    let lines = sources.map { PlanarLine(lat: $0.trace.lat, lon: $0.trace.lon, places: &places) }
    let onTrack = lines.map { line in
        var track = [Bool](repeating: false, count: line.count)
        for block in trackBlocks(line) {
            for p in max(0, block.lowerBound - 3)...min(line.count - 1, block.upperBound + 3) { track[p] = true }
        }
        return track
    }
    func passages(_ line: PlanarLine, _ grid: PointGrid) -> [Passage] {
        // Après une attente au départ, plusieurs suivis d'une même sortie convergent : c'est un seul passage.
        var kept: [Follow] = []
        let whole = follows(line, grid, lines, minSteps: line.count - 5).filter { $0.start <= 2 && $0.end >= line.count - 3 }
        for f in whole.sorted(by: { (excess($0, line), $0.from) < (excess($1, line), $1.from) })
        where !kept.contains(where: { $0.line == f.line && $0.from <= f.to && f.from <= $0.to }) {
            kept.append(f)
        }
        return kept.sorted { ($0.line, $0.from) < ($1.line, $1.from) }
            .map { Passage(key: sources[$0.line].key, start: $0.from, end: $0.to) }
    }

    let freshGrid = PointGrid(lines) { l, p in fresh.contains(l) && !onTrack[l][p] }
    for s in registry.segments.indices {
        let line = PlanarLine(lat: registry.segments[s].lat, lon: registry.segments[s].lon, places: &places)
        registry.segments[s].passages += passages(line, freshGrid)
    }
    registry.segments.removeAll { $0.name == nil && !$0.hidden && Set($0.passages.map(\.key)).count < SEGMENT_MIN_RUNS }

    var free = onTrack.map { $0.map { !$0 } }
    let index = Dictionary(uniqueKeysWithValues: sources.indices.map { (sources[$0].key, $0) })
    func cover(_ passages: [Passage]) {
        for p in passages { for i in p.start...p.end { free[index[p.key]!][i] = false } }
    }
    registry.segments.forEach { cover($0.passages) }

    let offTrack = PointGrid(lines) { l, p in !onTrack[l][p] }
    var candidates: [Int: Candidate] = [:]
    var dirty = fresh
    while !dirty.isEmpty, !Task.isCancelled {
        let grid = PointGrid(lines) { free[$0][$1] }
        for l in dirty { candidates[l] = bestPortion(l, lines, free[l], grid) }
        dirty = []
        for c in candidates.values.sorted(by: { ($0.score, $0.line) > ($1.score, $1.line) }) where !dirty.contains(c.line) {
            let found = passages(lines[c.line].slice(c.range), offTrack)
            dirty.insert(c.line)
            guard Set(found.map(\.key)).count >= SEGMENT_MIN_RUNS else {
                for i in c.range { free[c.line][i] = false }
                continue
            }
            let trace = sources[c.line].trace
            registry.segments.append(RouteSegment(
                id: registry.nextId, name: nil, hidden: false, lat: Array(trace.lat[c.range]), lon: Array(trace.lon[c.range]),
                passages: found
            ))
            registry.nextId += 1
            cover(found)
            dirty.formUnion(found.compactMap { index[$0.key] })
        }
        dirty.formIntersection(fresh)
    }
    return registry
}

/// Chronométrage d'un passage : le tracé est projeté sur les portes de départ et d'arrivée, car un point tous les 20 m
/// donnerait plusieurs s/km d'erreur. `stopped` : au moins un arrêt pendant le passage.
func passageTiming(_ passage: Passage, on segment: RouteSegment, _ trace: LightTrace) -> (start_s: Double, duration_s: Double, hr: Double?, stopped: Bool)? {
    guard let la = segment.lat.first, let lo = segment.lon.first, passage.end < trace.lat.count else { return nil }
    let origin = Origin(lat: Double(la) / 1e6, lon: Double(lo) / 1e6)
    func project(_ lat: Int, _ lon: Int) -> (x: Double, y: Double) { origin.project(Double(lat) / 1e6, Double(lon) / 1e6) }
    func crossing(_ gate: (x: Double, y: Double), near i: Int) -> Double? {
        let range = max(0, i - 4)..<min(trace.lat.count - 1, i + 4)
        return range.map { j -> (distance: Double, t: Double) in
            let a = project(trace.lat[j], trace.lon[j]), b = project(trace.lat[j + 1], trace.lon[j + 1])
            let dx = b.x - a.x, dy = b.y - a.y, squared = dx * dx + dy * dy
            let u = squared > 0 ? min(1, max(0, ((gate.x - a.x) * dx + (gate.y - a.y) * dy) / squared)) : 0
            let t = Double(trace.t_ds[j]) + u * Double(trace.t_ds[j + 1] - trace.t_ds[j])
            return (hypot(a.x + u * dx - gate.x, a.y + u * dy - gate.y), t / 10)
        }.min { $0.distance < $1.distance }?.t
    }
    guard let start = crossing(project(la, lo), near: passage.start),
          let end = crossing(project(segment.lat.last!, segment.lon.last!), near: passage.end), end > start else { return nil }
    return (start, end - start, meanHeartRate(trace, start, end), hasStop(trace, start, end))
}
