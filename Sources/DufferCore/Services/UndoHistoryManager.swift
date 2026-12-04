import Foundation

public enum FileUndoAction: Sendable {
    case rename(oldURL: URL, newURL: URL)
    case move(moves: [(from: URL, to: URL)])
    case create(urls: [URL])
    case trash(items: [(originalURL: URL, trashedURL: URL)])

    public var label: String {
        switch self {
        case .rename(_, let newURL):
            return "Rename \"\(newURL.lastPathComponent)\""
        case .move(let moves):
            return moves.count == 1 ? "Move \"\(moves[0].to.lastPathComponent)\"" : "Move \(moves.count) items"
        case .create(let urls):
            return urls.count == 1 ? "Create \"\(urls[0].lastPathComponent)\"" : "Create \(urls.count) items"
        case .trash(let items):
            return items.count == 1 ? "Trash \"\(items[0].originalURL.lastPathComponent)\"" : "Trash \(items.count) items"
        }
    }
}

@MainActor
public final class UndoHistoryManager: ObservableObject {
    @Published public private(set) var undoStack: [FileUndoAction] = []
    @Published public private(set) var redoStack: [FileUndoAction] = []

    public var canUndo: Bool { !undoStack.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }
    public var undoTitle: String { undoStack.last.map { "Undo \($0.label)" } ?? "Undo" }
    public var redoTitle: String { redoStack.last.map { "Redo \($0.label)" } ?? "Redo" }

    public init() {}

    public func record(_ action: FileUndoAction) {
        undoStack.append(action)
        redoStack.removeAll()
        if undoStack.count > 50 {
            undoStack.removeFirst()
        }
    }

    public func undo() throws {
        guard let action = undoStack.popLast() else { return }
        let inverse = try executeInverse(of: action)
        redoStack.append(inverse)
    }

    public func redo() throws {
        guard let action = redoStack.popLast() else { return }
        let inverse = try executeInverse(of: action)
        undoStack.append(inverse)
    }

    private func executeInverse(of action: FileUndoAction) throws -> FileUndoAction {
        let fm = FileManager.default
        switch action {
        case .rename(let oldURL, let newURL):
            try fm.moveItem(at: newURL, to: oldURL)
            return .rename(oldURL: newURL, newURL: oldURL)

        case .move(let moves):
            var reversed: [(from: URL, to: URL)] = []
            for pair in moves.reversed() {
                try fm.moveItem(at: pair.to, to: pair.from)
                reversed.append((from: pair.to, to: pair.from))
            }
            return .move(moves: reversed)

        case .create(let urls):
            var trashed: [(originalURL: URL, trashedURL: URL)] = []
            for url in urls {
                var outURL: NSURL?
                try fm.trashItem(at: url, resultingItemURL: &outURL)
                if let out = outURL as URL? {
                    trashed.append((originalURL: url, trashedURL: out))
                }
            }
            return .trash(items: trashed)

        case .trash(let items):
            var restored: [URL] = []
            for item in items {
                try fm.moveItem(at: item.trashedURL, to: item.originalURL)
                restored.append(item.originalURL)
            }
            return .create(urls: restored)
        }
    }
}
