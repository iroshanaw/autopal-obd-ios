import Foundation

/// One Mode 06 test record (CAN format): `MID TID UASID value min max`, values unsigned 16-bit.
public struct Mode06Record: Sendable, Equatable {
    public let mid: Int
    public let tid: Int
    public let uasid: Int
    public let value: Int
    public let min: Int
    public let max: Int

    public init(mid: Int, tid: Int, uasid: Int, value: Int, min: Int, max: Int) {
        self.mid = mid; self.tid = tid; self.uasid = uasid
        self.value = value; self.min = min; self.max = max
    }
}

/// Misfire counts for one cylinder (Mode 06 MID `A1 + n`).
public struct CylinderMisfire: Sendable, Equatable {
    public let cylinder: Int
    /// TID `0B`: average misfires over the last 10 driving cycles.
    public let last10DrivesAverage: Int?
    /// TID `0C`: misfires in this driving cycle.
    public let thisDrive: Int?

    public init(cylinder: Int, last10DrivesAverage: Int?, thisDrive: Int?) {
        self.cylinder = cylinder
        self.last10DrivesAverage = last10DrivesAverage
        self.thisDrive = thisDrive
    }
}

public struct MisfireCounters: Sendable, Equatable {
    public let cylinders: [CylinderMisfire]

    public init(cylinders: [CylinderMisfire]) {
        self.cylinders = cylinders
    }

    /// Sum of the per-cylinder 10-drive averages; nil when no cylinder reported it.
    public var last10DrivesTotal: Int? {
        let values = cylinders.compactMap(\.last10DrivesAverage)
        return values.isEmpty ? nil : values.reduce(0, +)
    }

    public var anyMisfire: Bool { cylinders.contains { ($0.last10DrivesAverage ?? 0) > 0 } }
}

/// Same as Android `Mode06Decoder`.
public enum Mode06: Sendable {
    public static let tidLast10Drives = 0x0B
    public static let tidThisDrive = 0x0C
    private static let recordBytes = 9

    /// Records in a `46 …` reply. Bitmap replies (`46 00 …`, `46 20 …`) give an empty list.
    public static func parse(lines: [String]) -> [Mode06Record] {
        var out: [Mode06Record] = []
        for msg in ObdMessages.parse(lines) {
            guard msg.count >= 2, msg[0] == 0x46, msg[1] % 0x20 != 0 else { continue }
            var i = 1
            while i + recordBytes <= msg.count {
                let r = msg[i..<(i + recordBytes)].map(Int.init)
                out.append(Mode06Record(mid: r[0], tid: r[1], uasid: r[2],
                                        value: r[3] * 256 + r[4], min: r[5] * 256 + r[6], max: r[7] * 256 + r[8]))
                i += recordBytes
            }
        }
        return out
    }

    /// Per-cylinder counters from the records of MIDs `A2`… for `cylinders` cylinders.
    public static func misfire(records: [Mode06Record], cylinders: Int) -> MisfireCounters {
        MisfireCounters(cylinders: (0..<max(0, cylinders)).map { $0 + 1 }.map { n in
            let mid = 0xA1 + n
            return CylinderMisfire(
                cylinder: n,
                last10DrivesAverage: records.first { $0.mid == mid && $0.tid == tidLast10Drives }?.value,
                thisDrive: records.first { $0.mid == mid && $0.tid == tidThisDrive }?.value
            )
        })
    }
}
