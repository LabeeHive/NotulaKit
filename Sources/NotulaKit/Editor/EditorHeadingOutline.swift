import CoreGraphics
import Foundation

public final class EditorHeadingOutline {
  // MARK: - Properties

  public let model: EditorModel
  public let layout: NoteLayout
  public private(set) var collapsedHeadingIDs: Set<Int> = []
  private var hiddenParagraphIDs: Set<Int> = []

  // MARK: - Initialization

  public init(model: EditorModel, layout: NoteLayout) {
    self.model = model
    self.layout = layout
  }

  // MARK: - Public methods

  public static func ancestorHeadingParagraphs(
    containing paragraphIndex: Int, in model: EditorModel
  ) -> [Int] {
    let paragraphs = model.document.paragraphs
    guard paragraphIndex > 0, paragraphIndex < paragraphs.count else { return [] }
    var minimumLevel: Int
    if case .heading(let ownLevel) = paragraphs[paragraphIndex].content.block.kind {
      minimumLevel = ownLevel
    } else {
      minimumLevel = .max
    }
    var ancestors: [Int] = []
    for cursor in stride(from: paragraphIndex - 1, through: 0, by: -1) {
      guard case .heading(let level) = paragraphs[cursor].content.block.kind else { continue }
      if level < minimumLevel {
        ancestors.append(cursor)
        minimumLevel = level
      }
    }
    return ancestors.reversed()
  }

  @discardableResult
  public static func unfoldHeadings(
    containing paragraphIndices: Set<Int>,
    in model: EditorModel,
    collapsedHeadingIDs: inout Set<Int>
  ) -> Bool {
    guard !paragraphIndices.isEmpty, !collapsedHeadingIDs.isEmpty else { return false }
    let paragraphs = model.document.paragraphs
    var isChanged = false
    for paragraphIndex in paragraphIndices {
      for headingIndex in ancestorHeadingParagraphs(containing: paragraphIndex, in: model) {
        let headingID = paragraphs[headingIndex].id
        if collapsedHeadingIDs.remove(headingID) != nil {
          isChanged = true
        }
      }
    }
    return isChanged
  }

  public func items() -> [EditorHeadingItem] {
    let paragraphs = model.document.paragraphs
    guard !paragraphs.isEmpty else { return [] }
    var rawHeadings: [(index: Int, id: Int, level: Int)] = []
    for (index, paragraph) in paragraphs.enumerated() {
      guard case .heading(let level) = paragraph.content.block.kind else { continue }
      rawHeadings.append((index, paragraph.id, level))
    }
    guard !rawHeadings.isEmpty else { return [] }
    let lastParagraphIndex = paragraphs.count - 1
    var result: [EditorHeadingItem] = []
    result.reserveCapacity(rawHeadings.count)
    for (offset, entry) in rawHeadings.enumerated() {
      var sectionEnd = lastParagraphIndex
      if offset + 1 < rawHeadings.count,
        let next = rawHeadings[(offset + 1)...].first(where: { $0.level <= entry.level })
      {
        sectionEnd = next.index - 1
      }
      let clampedEnd = max(entry.index, sectionEnd)
      result.append(
        EditorHeadingItem(
          paragraphIndex: entry.index,
          paragraphID: entry.id,
          level: entry.level,
          title: paragraphs[entry.index].content.string,
          sectionRange: entry.index...clampedEnd,
          markdownLine: model.markdownLine(forParagraph: entry.index),
          isCollapsed: collapsedHeadingIDs.contains(entry.id)
        )
      )
    }
    return result
  }

  public func item(forHeadingID headingID: Int) -> EditorHeadingItem? {
    items().first { $0.paragraphID == headingID }
  }

  public func isCollapsed(headingID: Int) -> Bool {
    collapsedHeadingIDs.contains(headingID)
  }

  public func containingSection(
    forParagraphIndex paragraphIndex: Int
  ) -> EditorContainingSectionInfo? {
    let paragraphs = model.document.paragraphs
    guard paragraphIndex >= 0, paragraphIndex < paragraphs.count else { return nil }
    var headingIndex = -1
    var headingLevel = 0
    for cursor in stride(from: paragraphIndex, through: 0, by: -1) {
      guard case .heading(let level) = paragraphs[cursor].content.block.kind else { continue }
      headingIndex = cursor
      headingLevel = level
      break
    }
    guard headingIndex >= 0 else { return nil }
    let headingID = paragraphs[headingIndex].id
    let hasBody: Bool
    if headingIndex + 1 < paragraphs.count {
      if case .heading(let nextLevel) = paragraphs[headingIndex + 1].content.block.kind,
        nextLevel <= headingLevel
      {
        hasBody = false
      } else {
        hasBody = true
      }
    } else {
      hasBody = false
    }
    let isSectionCollapsed = collapsedHeadingIDs.contains(headingID)
    var hasCollapsedAncestor = false
    if headingIndex > 0, headingLevel > 1, !collapsedHeadingIDs.isEmpty {
      var minimumLevel = headingLevel
      for cursor in stride(from: headingIndex - 1, through: 0, by: -1) {
        guard case .heading(let level) = paragraphs[cursor].content.block.kind else { continue }
        if level < minimumLevel {
          if collapsedHeadingIDs.contains(paragraphs[cursor].id) {
            hasCollapsedAncestor = true
            break
          }
          minimumLevel = level
          if minimumLevel <= 1 {
            break
          }
        }
      }
    }
    return EditorContainingSectionInfo(
      paragraphID: headingID,
      paragraphIndex: headingIndex,
      level: headingLevel,
      hasBody: hasBody,
      isCollapsed: isSectionCollapsed,
      hasCollapsedAncestor: hasCollapsedAncestor
    )
  }

  public func containingSection(
    forParagraphID paragraphID: Int
  ) -> EditorContainingSectionInfo? {
    let index = model.document.indexOf(paragraphID)
    guard index >= 0 else { return nil }
    return containingSection(forParagraphIndex: index)
  }

  public func containingSectionAtCaret() -> EditorContainingSectionInfo? {
    containingSection(forParagraphIndex: model.caret.paragraph)
  }

  @discardableResult
  public func setCollapsed(
    _ isCollapsed: Bool, headingID: Int, visibleRect: CGRect = .zero
  ) -> CGFloat {
    let currentItems = items()
    guard let target = currentItems.first(where: { $0.paragraphID == headingID }) else {
      return 0
    }
    if isCollapsed {
      guard target.hasBody else { return 0 }
      collapsedHeadingIDs.insert(headingID)
    } else {
      collapsedHeadingIDs.remove(headingID)
    }
    return applyCollapsedState(items: currentItems, visibleRect: visibleRect)
  }

  @discardableResult
  public func setCollapsed(
    _ isCollapsed: Bool, forParagraphIDs paragraphIDs: Set<Int>, visibleRect: CGRect = .zero
  ) -> CGFloat {
    guard !paragraphIDs.isEmpty else { return 0 }
    let currentItems = items()
    var hasMatchedTarget = false
    for item in currentItems where paragraphIDs.contains(item.paragraphID) {
      if isCollapsed {
        guard item.hasBody else { continue }
        collapsedHeadingIDs.insert(item.paragraphID)
        hasMatchedTarget = true
      } else {
        collapsedHeadingIDs.remove(item.paragraphID)
        hasMatchedTarget = true
      }
    }
    guard hasMatchedTarget else { return 0 }
    return applyCollapsedState(items: currentItems, visibleRect: visibleRect)
  }

  @discardableResult
  public func setCollapsed(
    _ isCollapsed: Bool, atParagraphIndex paragraphIndex: Int, visibleRect: CGRect = .zero
  ) -> CGFloat {
    guard paragraphIndex >= 0, paragraphIndex < model.document.count else { return 0 }
    let paragraph = model.document.paragraphs[paragraphIndex]
    guard case .heading = paragraph.content.block.kind else { return 0 }
    return setCollapsed(isCollapsed, headingID: paragraph.id, visibleRect: visibleRect)
  }

  @discardableResult
  public func toggleCollapsed(headingID: Int, visibleRect: CGRect = .zero) -> CGFloat {
    setCollapsed(!isCollapsed(headingID: headingID), headingID: headingID, visibleRect: visibleRect)
  }

  @discardableResult
  public func toggleCollapsed(
    atParagraphIndex paragraphIndex: Int, visibleRect: CGRect = .zero
  ) -> CGFloat {
    guard paragraphIndex >= 0, paragraphIndex < model.document.count else { return 0 }
    let paragraph = model.document.paragraphs[paragraphIndex]
    guard case .heading = paragraph.content.block.kind else { return 0 }
    return toggleCollapsed(headingID: paragraph.id, visibleRect: visibleRect)
  }

  @discardableResult
  public func collapseAll(visibleRect: CGRect = .zero) -> CGFloat {
    let currentItems = items()
    for item in currentItems where item.hasBody {
      collapsedHeadingIDs.insert(item.paragraphID)
    }
    return applyCollapsedState(items: currentItems, visibleRect: visibleRect)
  }

  @discardableResult
  public func expandAll(visibleRect: CGRect = .zero) -> CGFloat {
    let currentItems = items()
    collapsedHeadingIDs.removeAll()
    return applyCollapsedState(items: currentItems, visibleRect: visibleRect)
  }

  @discardableResult
  public func expandSections(
    containing paragraphIndices: Set<Int>,
    visibleRect: CGRect = .zero
  ) -> CGFloat {
    guard
      Self.unfoldHeadings(
        containing: paragraphIndices, in: model, collapsedHeadingIDs: &collapsedHeadingIDs)
    else {
      return 0
    }
    return applyCollapsedState(items: items(), visibleRect: visibleRect)
  }

  @discardableResult
  public func expandSections(
    containing paragraphIndex: Int,
    visibleRect: CGRect = .zero
  ) -> CGFloat {
    expandSections(containing: [paragraphIndex], visibleRect: visibleRect)
  }

  @discardableResult
  public func syncCollapsedState(visibleRect: CGRect = .zero) -> CGFloat {
    let currentItems = items()
    return applyCollapsedState(items: currentItems, visibleRect: visibleRect)
  }

  // MARK: - Private methods

  private func applyCollapsedState(
    items: [EditorHeadingItem], visibleRect: CGRect
  ) -> CGFloat {
    let validHeadingIDs = Set(items.filter(\.hasBody).map(\.paragraphID))
    collapsedHeadingIDs = collapsedHeadingIDs.intersection(validHeadingIDs)

    let paragraphs = model.document.paragraphs
    var validParagraphIDs: Set<Int> = []
    validParagraphIDs.reserveCapacity(paragraphs.count)
    for paragraph in paragraphs {
      validParagraphIDs.insert(paragraph.id)
    }
    hiddenParagraphIDs = hiddenParagraphIDs.intersection(validParagraphIDs)

    var desiredHidden: Set<Int> = []
    for item in items where collapsedHeadingIDs.contains(item.paragraphID) {
      for paragraphIndex in item.bodyRange where paragraphIndex < paragraphs.count {
        desiredHidden.insert(paragraphs[paragraphIndex].id)
      }
    }

    var toCollapse: [Int] = []
    var toExpand: [Int] = []
    for paragraph in paragraphs {
      let id = paragraph.id
      let isDesired = desiredHidden.contains(id)
      let isCurrentlyHidden = hiddenParagraphIDs.contains(id)
      if isDesired, !isCurrentlyHidden {
        toCollapse.append(id)
      } else if isCurrentlyHidden, !isDesired {
        toExpand.append(id)
      }
    }

    var delta: CGFloat = 0
    if !toCollapse.isEmpty {
      delta += layout.setCollapsed(true, paragraphIDs: toCollapse, visible: visibleRect)
    }
    if !toExpand.isEmpty {
      delta += layout.setCollapsed(false, paragraphIDs: toExpand, visible: visibleRect)
    }
    hiddenParagraphIDs = desiredHidden
    evacuateCaretIfHidden(items: items)
    return delta
  }

  private func evacuateCaretIfHidden(items: [EditorHeadingItem]) {
    let paragraphs = model.document.paragraphs
    guard !paragraphs.isEmpty else { return }
    let caretIndex = model.caret.paragraph
    let anchorIndex = model.anchor?.paragraph
    let isCaretHidden =
      caretIndex >= 0 && caretIndex < paragraphs.count
      && layout.isCollapsed(paragraphID: paragraphs[caretIndex].id)
    let isAnchorHidden =
      anchorIndex.map { index in
        index >= 0 && index < paragraphs.count
          && layout.isCollapsed(paragraphID: paragraphs[index].id)
      } ?? false
    guard isCaretHidden || isAnchorHidden else { return }

    if model.marked != nil {
      model.cancelComposition()
    }

    let targetParagraph = isCaretHidden ? caretIndex : (anchorIndex ?? caretIndex)
    if let visibleHeading = items.first(where: { item in
      collapsedHeadingIDs.contains(item.paragraphID)
        && item.bodyRange.contains(targetParagraph)
        && !layout.isCollapsed(paragraphID: item.paragraphID)
    }) {
      model.setCaret(TextPosition(paragraph: visibleHeading.paragraphIndex, offset: 0))
      return
    }
    if let fallback = stride(from: targetParagraph, through: 0, by: -1).first(where: { index in
      !layout.isCollapsed(paragraphID: paragraphs[index].id)
    }) {
      model.setCaret(TextPosition(paragraph: fallback, offset: 0))
    }
  }
}
