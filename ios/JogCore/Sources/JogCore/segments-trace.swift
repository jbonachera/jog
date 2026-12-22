import Foundation

/// Au-delà, deux positions successives sont un saut du GPS.
private let MAX_SPEED_MS = 9.0
private let ORIGIN_RADIUS_M = 30_000.0

public func traceFingerprint(_ e: EmpreinteActivite) -> String {
    "\(VERSION_LIGHT_TRACE)|\(e.versionAdaptateur)|\(e.empreinteBrute)"
}

/// Tracé allégé de la séance, vide sur tapis ou sans GPS. La FC est celle de la grille : mesures aberrantes écartées (D-045).
public func lightTrace(_ pivot: ActivitePivot) throws -> LightTrace {
    var trace = LightTrace(fingerprint: traceFingerprint(EmpreinteActivite(pivot)))
    guard pivot.sousType != .tapis, let positions = pivot.flux.positions, var previous = positions.first else { return trace }
    let g = try miseEnForme(pivot)
    let origin = Origin(lat: previous.lat, lon: previous.lon)
    var sample = 0
    func meanHeartRate(until t: Double) -> Int {
        var sum = 0.0, weight = 0.0
        while sample < g.n, g.t_s[sample] <= t {
            if g.fc_bpm[sample].isFinite {
                sum += g.fc_bpm[sample] * g.dt_s[sample]
                weight += g.dt_s[sample]
            }
            sample += 1
        }
        return weight > 0 ? Int((sum / weight * 10).rounded()) : 0
    }
    func append(_ p: Position) {
        trace.lat.append(Int((p.lat * 1e6).rounded()))
        trace.lon.append(Int((p.lon * 1e6).rounded()))
        trace.t_ds.append(Int((p.t_s * 10).rounded()))
        trace.hr_dbpm.append(meanHeartRate(until: p.t_s))
    }
    append(previous)
    var travelled = 0.0, next = TRACE_STEP_M
    for p in positions.dropFirst() {
        let a = origin.project(previous.lat, previous.lon), b = origin.project(p.lat, p.lon)
        let d = hypot(b.x - a.x, b.y - a.y), dt = p.t_s - previous.t_s
        guard dt > 0, d / dt <= MAX_SPEED_MS else { continue }
        while travelled + d >= next {
            let u = (next - travelled) / d
            append(Position(
                t_s: previous.t_s + u * dt, lat: previous.lat + u * (p.lat - previous.lat),
                lon: previous.lon + u * (p.lon - previous.lon)
            ))
            next += TRACE_STEP_M
        }
        travelled += d
        previous = p
    }
    return trace
}

// MARK: - Plan local

/// Projection équirectangulaire, exacte à l'échelle des sorties d'un même lieu.
struct Origin {
    let lat: Double
    let lon: Double
    private let kx: Double

    init(lat: Double, lon: Double) {
        self.lat = lat
        self.lon = lon
        kx = cos(lat * .pi / 180) * 111_320
    }

    func project(_ lat: Double, _ lon: Double) -> (x: Double, y: Double) {
        ((lon - self.lon) * kx, (lat - self.lat) * 110_540)
    }
}

/// Lieux de course : chaque tracé se projette depuis la première origine à moins de 30 km de son départ.
struct Places {
    private(set) var origins: [Origin] = []

    mutating func place(lat: [Int], lon: [Int]) -> Int {
        guard let la = lat.first, let lo = lon.first else { return -1 }
        let (a, b) = (Double(la) / 1e6, Double(lo) / 1e6)
        if let i = origins.firstIndex(where: { let p = $0.project(a, b); return hypot(p.x, p.y) < ORIGIN_RADIUS_M }) { return i }
        origins.append(Origin(lat: a, lon: b))
        return origins.count - 1
    }
}

/// Ligne en mètres avec le cap (vecteur unitaire) à chaque point.
struct PlanarLine {
    var place: Int
    var x: [Double]
    var y: [Double]
    var hx: [Double]
    var hy: [Double]
    var count: Int { x.count }

    init(lat: [Int], lon: [Int], places: inout Places) {
        let place = places.place(lat: lat, lon: lon)
        let points = place < 0 ? [] : zip(lat, lon).map { [origin = places.origins[place]] in origin.project(Double($0) / 1e6, Double($1) / 1e6) }
        self.init(place: place, x: points.map(\.x), y: points.map(\.y))
    }

    init(place: Int, x: [Double], y: [Double]) {
        self.place = place
        self.x = x
        self.y = y
        let n = x.count
        hx = [Double](repeating: 0, count: n)
        hy = hx
        for i in 0..<n {
            let a = max(0, i - 1), b = min(n - 1, i + 1)
            let dx = x[b] - x[a], dy = y[b] - y[a], d = hypot(dx, dy)
            if d > 0 { hx[i] = dx / d; hy[i] = dy / d }
        }
    }

    func slice(_ r: ClosedRange<Int>) -> PlanarLine {
        var line = self
        line.x = Array(x[r]); line.y = Array(y[r]); line.hx = Array(hx[r]); line.hy = Array(hy[r])
        return line
    }
}

/// Vrai si un arrêt chevauche [from ; to], même en partie.
func hasStop(_ trace: LightTrace, _ from: Double, _ to: Double) -> Bool {
    (1..<max(1, trace.t_ds.count)).contains {
        let a = Double(trace.t_ds[$0 - 1]) / 10, b = Double(trace.t_ds[$0]) / 10
        return b - a > STOP_STEP_S && a < to && b > from
    }
}

/// FC moyenne de [from ; to], pondérée par la part de chaque pas dans l'intervalle. nil si moins de la moitié est mesurée.
func meanHeartRate(_ trace: LightTrace, _ from: Double, _ to: Double) -> Double? {
    var sum = 0.0, weight = 0.0
    for i in 1..<max(1, trace.t_ds.count) where trace.hr_dbpm[i] > 0 {
        let overlap = min(to, Double(trace.t_ds[i]) / 10) - max(from, Double(trace.t_ds[i - 1]) / 10)
        guard overlap > 0 else { continue }
        sum += Double(trace.hr_dbpm[i]) / 10 * overlap
        weight += overlap
    }
    return weight > 0 && weight >= (to - from) / 2 ? sum / weight : nil
}
