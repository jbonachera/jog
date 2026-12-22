import Foundation

/// Tolérances autour d'une piste de 400 m (environ 157 × 73 m au couloir 1), élargies par le bruit du GPS et les couloirs.
private let TRACK_LENGTH_M = 135.0...190.0
private let TRACK_WIDTH_M = 65.0...125.0
private let LAP_STEPS = 17...24
private let SAME_PLACE_M = 15.0

/// Blocs du tracé courus en boucle sur une piste : le même point revient 340 à 480 m plus loin, dans le même sens, et le
/// tour a les dimensions d'une piste (sinon un aller-retour ou un pâté de maisons compterait).
func trackBlocks(_ trace: LightTrace) -> [ClosedRange<Int>] {
    var places = Places()
    return trackBlocks(PlanarLine(lat: trace.lat, lon: trace.lon, places: &places))
}

func trackBlocks(_ line: PlanarLine) -> [ClosedRange<Int>] {
    let n = line.count
    let repeats = (0..<n).map { i in
        LAP_STEPS.contains { k in
            let j = i + k
            return j < n && hypot(line.x[i] - line.x[j], line.y[i] - line.y[j]) < SAME_PLACE_M
                && line.hx[i] * line.hx[j] + line.hy[i] * line.hy[j] > 0.8
        }
    }
    var blocks: [ClosedRange<Int>] = []
    var i = 0
    while i < n {
        guard repeats[i] else { i += 1; continue }
        var last = i, j = i
        while j < n, j - last <= 4 {
            if repeats[j] { last = j }
            j += 1
        }
        if last - i >= 20, isTrackLap(line, i...(i + 20)) { blocks.append(i...min(n - 1, last + 20)) }
        i = last + 1
    }
    return blocks
}

private func isTrackLap(_ line: PlanarLine, _ r: ClosedRange<Int>) -> Bool {
    func extent(_ angle: Double) -> Double {
        let v = r.map { line.x[$0] * cos(angle) + line.y[$0] * sin(angle) }
        return v.max()! - v.min()!
    }
    let long = (0..<18).map { Double($0) * .pi / 18 }.max { extent($0) < extent($1) }!
    return TRACK_LENGTH_M.contains(extent(long)) && TRACK_WIDTH_M.contains(extent(long + .pi / 2))
}

/// Tours pleins des blocs sur piste, comptés par l'angle autour du centre : la distance GPS se trompe de 5 à 10 % en virage.
/// Le compte part du début de chaque répétition (`efforts`, en secondes), pour ne pas mêler effort et récupération ; sans
/// répétition sur la piste, du début du bloc. Un bloc sans répétition (échauffement) ne compte pas s'il y en a dans un autre,
/// ni un tour avec un arrêt.
func trackLaps(_ trace: LightTrace, efforts: [ClosedRange<Double>]) -> [TrackLap] {
    var places = Places()
    let line = PlanarLine(lat: trace.lat, lon: trace.lon, places: &places)
    let t = trace.t_ds.map { Double($0) / 10 }
    let blocks = trackBlocks(line)
    func inside(_ block: ClosedRange<Int>) -> [ClosedRange<Double>] {
        let whole = t[block.lowerBound]...t[block.upperBound]
        return efforts.filter { $0.overlaps(whole) }.map { $0.clamped(to: whole) }
    }
    let structured = blocks.contains { !inside($0).isEmpty }
    return blocks.flatMap { block -> [TrackLap] in
        let x = line.x[block], y = line.y[block]
        let cx = (x.min()! + x.max()!) / 2, cy = (y.min()! + y.max()!) / 2
        return (structured ? inside(block) : [t[block.lowerBound]...t[block.upperBound]]).flatMap { window -> [TrackLap] in
            guard let first = block.first(where: { t[$0] > window.lowerBound }), first > 0 else { return [] }
            let u = (window.lowerBound - t[first - 1]) / (t[first] - t[first - 1])
            var angle = atan2(
                line.y[first - 1] + u * (line.y[first] - line.y[first - 1]) - cy,
                line.x[first - 1] + u * (line.x[first] - line.x[first - 1]) - cx
            )
            var laps: [TrackLap] = [], turns = 0, turned = 0.0, start = window.lowerBound, before = window.lowerBound
            for i in first...block.upperBound {
                let a = atan2(line.y[i] - cy, line.x[i] - cx)
                let step = remainder(a - angle, 2 * .pi)
                let target = 2 * .pi * Double(turns + 1)
                if abs(turned + step) >= target {
                    let end = before + (target - abs(turned)) / abs(step) * (t[i] - before)
                    guard end <= window.upperBound else { break }
                    if !hasStop(trace, start, end) {
                        laps.append(TrackLap(start_s: start, duration_s: end - start, hr: meanHeartRate(trace, start, end)))
                    }
                    turns += 1
                    start = end
                }
                turned += step
                angle = a
                before = t[i]
            }
            return laps
        }
    }
}
