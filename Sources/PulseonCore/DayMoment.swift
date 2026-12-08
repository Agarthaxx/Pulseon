import Foundation

/// Ce qui occupait les écrans pendant une tranche de la journée.
public struct DayMoment: Sendable, Equatable {
    public let device: Device
    /// Nil : un écran allumé sans app nommée, comme l'entrée HDMI de la télé.
    public let entity: String?
    public let duration: TimeInterval

    public init(device: Device, entity: String?, duration: TimeInterval) {
        self.device = device
        self.entity = entity
        self.duration = duration
    }
}

/// Un intervalle de la journée, en secondes depuis minuit local.
public struct DaySpan: Sendable, Equatable {
    public let start: TimeInterval
    public let end: TimeInterval

    public init(start: TimeInterval, end: TimeInterval) {
        self.start = start
        self.end = end
    }
}

extension DayDigest {
    /// L'app qui a occupé le plus de temps dans la tranche, tous appareils
    /// confondus. À égalité, la première rencontrée : deux survols du même
    /// instant doivent dire la même chose.
    public func dominantMoment(from start: TimeInterval, to end: TimeInterval) -> DayMoment? {
        var best: DayMoment?
        var totals: [String: TimeInterval] = [:]
        var order: [(key: String, device: Device, entity: String?)] = []

        for lane in lanes {
            for block in lane.blocks {
                let overlap = min(end, block.startOffset + block.duration) - max(start, block.startOffset)
                guard overlap > 0 else { continue }
                let key = "\(lane.device.rawValue)|\(block.entity ?? "")"
                if totals[key] == nil { order.append((key, lane.device, block.entity)) }
                totals[key, default: 0] += overlap
            }
        }
        for item in order {
            let duration = totals[item.key] ?? 0
            if duration > (best?.duration ?? 0) {
                best = DayMoment(device: item.device, entity: item.entity, duration: duration)
            }
        }
        return best
    }

    /// Les moments d'une app, fusionnés et dans l'ordre du jour.
    public func spans(of entity: String) -> [DaySpan] {
        let blocks = lanes.flatMap(\.blocks).filter { $0.entity == entity }
        return IntervalMath.mergedRuns(of: blocks).map { DaySpan(start: $0.start, end: $0.end) }
    }
}
