import Foundation

public enum FolderCompareResult: String, Sendable {
    case onlyHere
    case newer
    case older
    case differentSize
    case identical
}

public struct FolderCompareService: Sendable {
    public init() {}

    public func compare(left: [FileItem], right: [FileItem]) -> (left: [URL: FolderCompareResult], right: [URL: FolderCompareResult]) {
        let rightByName = Dictionary(uniqueKeysWithValues: right.map { ($0.name.lowercased(), $0) })
        let leftByName = Dictionary(uniqueKeysWithValues: left.map { ($0.name.lowercased(), $0) })

        var leftMap: [URL: FolderCompareResult] = [:]
        var rightMap: [URL: FolderCompareResult] = [:]

        for item in left {
            let key = item.name.lowercased()
            guard let counterpart = rightByName[key] else {
                leftMap[item.url] = .onlyHere
                continue
            }
            leftMap[item.url] = classify(item, against: counterpart)
        }

        for item in right {
            let key = item.name.lowercased()
            guard let counterpart = leftByName[key] else {
                rightMap[item.url] = .onlyHere
                continue
            }
            rightMap[item.url] = classify(item, against: counterpart)
        }

        return (leftMap, rightMap)
    }

    private func classify(_ a: FileItem, against b: FileItem) -> FolderCompareResult {
        if let da = a.dateModified, let db = b.dateModified {
            let diff = da.timeIntervalSince(db)
            if diff > 1.0 { return .newer }
            if diff < -1.0 { return .older }
        }
        if !a.isFolderContainer && !b.isFolderContainer, a.size != b.size {
            return .differentSize
        }
        return .identical
    }
}
