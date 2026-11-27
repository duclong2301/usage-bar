import Foundation

enum DiskProvider {
    static func snapshot() -> DiskSnapshot? {
        let url = URL(fileURLWithPath: "/")
        let keys: Set<URLResourceKey> = [
            .volumeTotalCapacityKey,
            .volumeAvailableCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey,
            .volumeLocalizedNameKey
        ]
        guard let v = try? url.resourceValues(forKeys: keys), let total = v.volumeTotalCapacity else { return nil }
        let available = Int64(v.volumeAvailableCapacity ?? 0)
        return DiskSnapshot(
            name: v.volumeLocalizedName ?? "Macintosh HD",
            total: Int64(total),
            available: available,
            importantAvailable: max(available, v.volumeAvailableCapacityForImportantUsage ?? available)
        )
    }
}
