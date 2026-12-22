// Segments (D-046) : portions de chemin courues dans le même sens par plusieurs sorties, et tours de piste.
import Foundation

/// À changer quand la découverte ou le format des segments change : ils sont redécouverts, sauf ceux que l'athlète a
/// nommés ou masqués.
public let VERSION_SEGMENTS = 1
/// À changer quand `lightTrace` change : tous les flux sont relus une fois.
public let VERSION_LIGHT_TRACE = 1

let TRACE_STEP_M = 20.0
let SEGMENT_MIN_RUNS = 5
let SEGMENT_MIN_STEPS = 40
let SEGMENT_MAX_STEPS = 75
let SEGMENT_CORRIDOR_M = 25.0
let TRACK_LAP_M = 400.0
/// Un pas de 20 m plus lent que cela est un arrêt (moins de 0,8 m/s).
let STOP_STEP_S = 25.0

/// Tracé gardé sur l'appareil (ADR 0015) : un point tous les 20 m.
public struct LightTrace: Codable, Sendable, Equatable {
    public var fingerprint: String
    /// Microdegrés.
    public var lat: [Int]
    public var lon: [Int]
    /// Dixièmes de seconde depuis le début de la séance, pauses comprises.
    public var t_ds: [Int]
    /// FC moyenne du pas qui finit à ce point, en dixièmes de bpm ; 0 sans mesure.
    public var hr_dbpm: [Int]

    public init(fingerprint: String, lat: [Int] = [], lon: [Int] = [], t_ds: [Int] = [], hr_dbpm: [Int] = []) {
        self.fingerprint = fingerprint
        self.lat = lat
        self.lon = lon
        self.t_ds = t_ds
        self.hr_dbpm = hr_dbpm
    }
}

public struct SegmentSource: Sendable, Equatable {
    public var key: String
    public var trace: LightTrace

    public init(key: String, trace: LightTrace) {
        self.key = key
        self.trace = trace
    }

    /// Change aussi quand le tracé arrive dans Santé après la séance : l'empreinte du flux ne compte pas ses points.
    var stamp: String { "\(trace.fingerprint)|\(trace.lat.count)" }
}

/// Passage d'une sortie sur un segment : indices des points du tracé allégé les plus proches du départ et de l'arrivée.
public struct Passage: Codable, Sendable, Equatable {
    public var key: String
    public var start: Int
    public var end: Int
}

public struct RouteSegment: Codable, Sendable, Equatable, Identifiable {
    public var id: Int
    public var name: String?
    public var hidden: Bool
    /// Microdegrés, un point tous les 20 m, du départ à l'arrivée.
    public var lat: [Int]
    public var lon: [Int]
    public var passages: [Passage]

    public var length_m: Double { Double(max(0, lat.count - 1)) * TRACE_STEP_M }
}

public struct SegmentRegistry: Codable, Sendable, Equatable {
    public var version = VERSION_SEGMENTS
    public var nextId = 1
    public var segments: [RouteSegment] = []
    /// Marque (`SegmentSource.stamp`) du tracé déjà confronté aux segments, par clé source.
    public var processed: [String: String] = [:]

    public init() {}
}

/// Seuls les passages de même effort se comparent ; `mixed` (à cheval sur une répétition, ou après elle) ne se compare pas.
public enum PassageEffort: Sendable, Equatable {
    case easy, hard, mixed
}

public struct MeasuredPassage: Sendable, Equatable {
    public var key: String
    public var date: DateCivile
    public var startUtc_ms: Double
    public var duration_s: Double
    public var pace_skm: Double
    public var hr: Double?
    public var temperature_c: Double?
    public var effort: PassageEffort
    public var stopped: Bool

    public init(
        key: String, date: DateCivile, startUtc_ms: Double, duration_s: Double, pace_skm: Double, hr: Double?,
        temperature_c: Double?, effort: PassageEffort, stopped: Bool
    ) {
        self.key = key
        self.date = date
        self.startUtc_ms = startUtc_ms
        self.duration_s = duration_s
        self.pace_skm = pace_skm
        self.hr = hr
        self.temperature_c = temperature_c
        self.effort = effort
        self.stopped = stopped
    }
}

public struct TrackLap: Sendable, Equatable {
    public var start_s: Double
    public var duration_s: Double
    public var hr: Double?

    public init(start_s: Double, duration_s: Double, hr: Double?) {
        self.start_s = start_s
        self.duration_s = duration_s
        self.hr = hr
    }
}

public struct TrackSession: Sendable, Equatable {
    public var laps: [TrackLap]
    /// Moyenne des tours, prête à comparer : l'allure se calcule sur 400 m, pas sur la distance GPS.
    public var mean: MeasuredPassage

    public init(laps: [TrackLap], mean: MeasuredPassage) {
        self.laps = laps
        self.mean = mean
    }
}

public struct SegmentPoint: Sendable, Equatable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

/// Un segment prêt à afficher : tracé en mètres (est, nord) depuis le départ, passages du plus ancien au plus récent.
public struct SegmentOverview: Sendable, Equatable, Identifiable {
    public var id: Int
    public var name: String?
    public var hidden: Bool
    public var length_m: Double
    public var shape: [SegmentPoint]
    public var passages: [MeasuredPassage]

    public init(id: Int, name: String?, hidden: Bool, length_m: Double, shape: [SegmentPoint], passages: [MeasuredPassage]) {
        self.id = id
        self.name = name
        self.hidden = hidden
        self.length_m = length_m
        self.shape = shape
        self.passages = passages
    }
}

public struct SegmentsOverview: Sendable, Equatable {
    /// Du passage le plus récent au plus ancien.
    public var segments: [SegmentOverview]
    /// Séances sur piste, de la plus ancienne à la plus récente.
    public var track: [TrackSession]

    public init(segments: [SegmentOverview] = [], track: [TrackSession] = []) {
        self.segments = segments
        self.track = track
    }
}
