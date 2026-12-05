#if canImport(UIKit)
  import Foundation

  final class EngineUndoManager: UndoManager {
    private let canUndoProvider: () -> Bool
    private let canRedoProvider: () -> Bool
    private let performUndo: () -> Void
    private let performRedo: () -> Void

    override var canUndo: Bool { canUndoProvider() }
    override var canRedo: Bool { canRedoProvider() }

    init(
      canUndo: @escaping () -> Bool, canRedo: @escaping () -> Bool,
      undo: @escaping () -> Void, redo: @escaping () -> Void
    ) {
      canUndoProvider = canUndo
      canRedoProvider = canRedo
      performUndo = undo
      performRedo = redo
      super.init()
    }

    override func undo() {
      guard canUndo else { return }
      performUndo()
    }

    override func redo() {
      guard canRedo else { return }
      performRedo()
    }
  }
#endif
