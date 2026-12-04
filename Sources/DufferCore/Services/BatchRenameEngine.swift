import Foundation

public enum RenameCaseMode: String, CaseIterable, Sendable {
    case unchanged = "Unchanged"
    case lowercase = "lowercase"
    case uppercase = "UPPERCASE"
    case titleCase = "Title Case"
}

public struct BatchRenameRule: Sendable {
    public var findText: String = ""
    public var replaceText: String = ""
    public var useRegex: Bool = false
    public var caseSensitive: Bool = false
    public var prefix: String = ""
    public var suffix: String = ""
    public var includeNumbering: Bool = false
    public var startNumber: Int = 1
    public var numberPadding: Int = 3
    public var numberSeparator: String = "_"
    public var caseMode: RenameCaseMode = .unchanged
    public var applyToExtension: Bool = false

    public init(
        findText: String = "",
        replaceText: String = "",
        useRegex: Bool = false,
        caseSensitive: Bool = false,
        prefix: String = "",
        suffix: String = "",
        includeNumbering: Bool = false,
        startNumber: Int = 1,
        numberPadding: Int = 3,
        numberSeparator: String = "_",
        caseMode: RenameCaseMode = .unchanged,
        applyToExtension: Bool = false
    ) {
        self.findText = findText
        self.replaceText = replaceText
        self.useRegex = useRegex
        self.caseSensitive = caseSensitive
        self.prefix = prefix
        self.suffix = suffix
        self.includeNumbering = includeNumbering
        self.startNumber = startNumber
        self.numberPadding = numberPadding
        self.numberSeparator = numberSeparator
        self.caseMode = caseMode
        self.applyToExtension = applyToExtension
    }
}

public struct BatchRenamePreviewItem: Identifiable, Hashable, Sendable {
    public var id: URL { item.url }
    public let item: FileItem
    public let newName: String
    public let hasConflict: Bool
    public var hasChanged: Bool { item.name != newName }
}

public struct BatchRenameEngine: Sendable {
    public init() {}

    public func preview(items: [FileItem], rule: BatchRenameRule) -> [BatchRenamePreviewItem] {
        var proposedNames: [String] = []
        proposedNames.reserveCapacity(items.count)

        for (index, item) in items.enumerated() {
            let newName = transform(item: item, index: index, rule: rule)
            proposedNames.append(newName)
        }

        var counts: [String: Int] = [:]
        for name in proposedNames {
            counts[name.lowercased(), default: 0] += 1
        }

        return zip(items, proposedNames).map { item, newName in
            let isDuplicate = (counts[newName.lowercased()] ?? 0) > 1
            let isInvalid = newName.isEmpty || newName.contains("/")
            return BatchRenamePreviewItem(
                item: item,
                newName: newName,
                hasConflict: isDuplicate || isInvalid
            )
        }
    }

    public func transform(item: FileItem, index: Int, rule: BatchRenameRule) -> String {
        var target = rule.applyToExtension ? item.name : item.stem

        if !rule.findText.isEmpty {
            if rule.useRegex {
                let options: NSRegularExpression.Options = rule.caseSensitive ? [] : [.caseInsensitive]
                if let regex = try? NSRegularExpression(pattern: rule.findText, options: options) {
                    let range = NSRange(target.startIndex..<target.endIndex, in: target)
                    target = regex.stringByReplacingMatches(in: target, options: [], range: range, withTemplate: rule.replaceText)
                }
            } else {
                let options: String.CompareOptions = rule.caseSensitive ? [] : [.caseInsensitive]
                target = target.replacingOccurrences(of: rule.findText, with: rule.replaceText, options: options)
            }
        }

        switch rule.caseMode {
        case .unchanged: break
        case .lowercase: target = target.lowercased()
        case .uppercase: target = target.uppercased()
        case .titleCase: target = target.localizedCapitalized
        }

        target = rule.prefix + target + rule.suffix

        if rule.includeNumbering {
            let num = rule.startNumber + index
            let padded = String(format: "%0*d", max(1, rule.numberPadding), num)
            target = "\(target)\(rule.numberSeparator)\(padded)"
        }

        if rule.applyToExtension || item.fileExtension.isEmpty {
            return target
        }
        return "\(target).\(item.fileExtension)"
    }
}
