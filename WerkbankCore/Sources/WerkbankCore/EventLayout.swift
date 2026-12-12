import Foundation

/// Plaatst overlappende afspraken naast elkaar.
public enum EventLayout {
    public struct Slot: Equatable {
        public var lane: Int
        public var laneCount: Int
        /// Hoeveel banen breed: rechts erbij zolang daar in die tijd niets staat (een lange afspraak verderop in de
        /// cluster maakt de korte ernaast dan niet smal).
        public var span: Int = 1
    }

    /// - Returns: per interval (zelfde volgorde als invoer) de baan, het aantal banen in zijn cluster en de breedte
    ///   in banen.
    public static func assign(_ intervals: [(start: Date, end: Date)]) -> [Slot] {
        let order = intervals.indices.sorted {
            (intervals[$0].start, intervals[$0].end) < (intervals[$1].start, intervals[$1].end)
        }

        var slots = [Slot](repeating: Slot(lane: 0, laneCount: 1), count: intervals.count)
        var clusterOf = [Int](repeating: 0, count: intervals.count)
        var clusterNumber = 0
        var cluster: [Int] = []
        var laneEnds: [Date] = []
        var clusterEnd = Date.distantPast

        func closeCluster() {
            for index in cluster { slots[index].laneCount = laneEnds.count }
            cluster.removeAll()
            clusterNumber += 1
            laneEnds.removeAll()
        }

        for index in order {
            let item = intervals[index]
            if !cluster.isEmpty && item.start >= clusterEnd { closeCluster() }

            if let lane = laneEnds.firstIndex(where: { $0 <= item.start }) {
                laneEnds[lane] = item.end
                slots[index].lane = lane
            } else {
                laneEnds.append(item.end)
                slots[index].lane = laneEnds.count - 1
            }
            cluster.append(index)
            clusterOf[index] = clusterNumber
            clusterEnd = cluster.count == 1 ? item.end : max(clusterEnd, item.end)
        }
        closeCluster()

        for index in intervals.indices {
            let item = intervals[index]
            func blocked(_ lane: Int) -> Bool {
                intervals.indices.contains { other in
                    clusterOf[other] == clusterOf[index] && slots[other].lane == lane
                        && intervals[other].start < item.end && item.start < intervals[other].end
                }
            }
            while slots[index].lane + slots[index].span < slots[index].laneCount,
                  !blocked(slots[index].lane + slots[index].span) {
                slots[index].span += 1
            }
        }
        return slots
    }
}
