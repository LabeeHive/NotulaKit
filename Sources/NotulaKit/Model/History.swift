import Foundation

public final class History {
  private var done: [HistoryEntry] = []
  private var undone: [HistoryEntry] = []
  private let groupDelay: Double
  private let maxEntries: Int
  private let now: () -> Double

  public var canUndo: Bool { !done.isEmpty }
  public var canRedo: Bool { !undone.isEmpty }
  public var depth: Int { done.count }

  public init(
    groupDelay: Double, maxEntries: Int, now: @escaping () -> Double
  ) {
    self.groupDelay = groupDelay
    self.maxEntries = maxEntries
    self.now = now
  }

  public func record(_ applied: AppliedTransaction) {
    let specification = applied.specification
    switch specification.origin {
    case .external:
      clear()
      return
    case .undo, .redo:
      return
    default:
      break
    }
    if specification.operations.isEmpty { return }
    let time = specification.time ?? now()
    undone.removeAll()
    let isJoining = done.last.map { joins($0, applied, time) } ?? false
    if isJoining {
      let index = done.count - 1
      done[index].forward.append(contentsOf: specification.operations)
      done[index].inverseSegments.append(applied.inverse)
      done[index].selectionAfter = specification.selectionAfter
      done[index].endTime = time
      return
    }
    done.append(
      HistoryEntry(
        forward: specification.operations, inverse: applied.inverse,
        selectionBefore: specification.selectionBefore,
        selectionAfter: specification.selectionAfter, origin: specification.origin,
        startTime: time, endTime: time))
    if done.count > maxEntries { done.removeFirst() }
  }

  public func undo(_ document: NoteDocument) throws -> HistoryStep? {
    guard let entry = done.popLast() else { return nil }
    do {
      let applied = try document.apply(
        TransactionSpecification(operations: entry.inverse, origin: .undo))
      undone.append(entry)
      return HistoryStep(applied: applied, selection: entry.selectionBefore)
    } catch {
      done.append(entry)
      throw error
    }
  }

  public func redo(_ document: NoteDocument) throws -> HistoryStep? {
    guard let entry = undone.popLast() else { return nil }
    do {
      let applied = try document.apply(
        TransactionSpecification(operations: entry.forward, origin: .redo))
      done.append(entry)
      return HistoryStep(applied: applied, selection: entry.selectionAfter)
    } catch {
      undone.append(entry)
      throw error
    }
  }

  public func mergeLastTwo() {
    guard done.count >= 2 else { return }
    let newest = done.removeLast()
    let index = done.count - 1
    done[index].forward.append(contentsOf: newest.forward)
    done[index].inverseSegments.append(contentsOf: newest.inverseSegments)
    done[index].isTextOnly = done[index].isTextOnly && newest.isTextOnly
    done[index].selectionAfter = newest.selectionAfter
    done[index].endTime = newest.endTime
  }

  public func clear() {
    done.removeAll()
    undone.removeAll()
  }

  func snapshot() -> (done: [HistoryEntry], undone: [HistoryEntry]) {
    (done: done, undone: undone)
  }

  func restore(_ snapshot: (done: [HistoryEntry], undone: [HistoryEntry])) {
    done = snapshot.done
    undone = snapshot.undone
  }

  private func joins(_ last: HistoryEntry, _ applied: AppliedTransaction, _ time: Double) -> Bool {
    let specification = applied.specification
    guard specification.origin == .input || specification.origin == .ime,
      last.origin == .input || last.origin == .ime
    else { return false }
    if let before = specification.selectionBefore, !before.isCollapsed { return false }
    if time - last.endTime >= groupDelay { return false }
    guard specification.operations.count == 1,
      case .replaceText(let id, let from, let to, _, _) = specification.operations[0]
    else { return false }
    guard last.isTextOnly, let previous = last.forward.last,
      case .replaceText(let previousID, let previousFrom, _, let previousInsert, _) = previous
    else { return false }
    if id != previousID { return false }
    return from == previousFrom + previousInsert.count || to == previousFrom
  }
}
