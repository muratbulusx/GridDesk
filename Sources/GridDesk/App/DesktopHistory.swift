import Foundation
import GridDeskCore

/// Undo and redo for the desktop: icon positions, file operations and tags.
/// (Not `UndoManager`: file jobs finish later in the background, when it can no longer tell undo from redo.)
struct DesktopHistory {
    struct Layout: Equatable {
        var cells: [String: Cell]
        var autoArrange: Bool
        var sortKey: SortKey
    }

    struct Tags {
        let url: URL
        let state: FileTags.State
    }

    enum Step {
        /// The arrangement to go back to.
        case layout(Layout)
        /// Changes to reverse.
        case files([FileChange])
        /// Tags to write back.
        case tags([Tags])
    }

    struct Entry {
        let title: String
        let step: Step
    }

    enum Direction { case undo, redo }

    private var undoStack: [Entry] = []
    private var redoStack: [Entry] = []
    private static let limit = 50

    var undoTitle: String? { undoStack.last?.title }
    var redoTitle: String? { redoStack.last?.title }

    /// Records something the user just did.
    mutating func push(_ entry: Entry) {
        undoStack.append(entry)
        if undoStack.count > Self.limit { undoStack.removeFirst() }
        redoStack.removeAll()
    }

    mutating func pop(_ direction: Direction) -> Entry? {
        direction == .undo ? undoStack.popLast() : redoStack.popLast()
    }

    /// Records how to reverse an undo (or a redo) that was just carried out.
    mutating func pushBack(_ entry: Entry, after direction: Direction) {
        if direction == .undo { redoStack.append(entry) } else { undoStack.append(entry) }
    }
}
