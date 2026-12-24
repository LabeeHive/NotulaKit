#if canImport(UIKit)
  import NotulaKit
  import UIKit

  @available(iOS 18.2, *)
  @MainActor
  final class NoteWritingToolsDelegate: NSObject, @MainActor UIWritingToolsCoordinator.Delegate {
    weak var view: NoteEditorView?
    var contexts: [UUID: Int] = [:]

    init(view: NoteEditorView) {
      self.view = view
    }

    func writingToolsCoordinator(
      _ writingToolsCoordinator: UIWritingToolsCoordinator,
      requestsContextsFor scope: UIWritingToolsCoordinator.ContextScope,
      completion: @escaping ([UIWritingToolsCoordinator.Context]) -> Void
    ) {
      guard let view, !view.isReadOnly else {
        completion([])
        return
      }
      view.finishMarkedTextIfNeeded()
      let selection = view.model.linearSelection
      let span: Range<Int>
      switch scope {
      case .userSelection:
        span = view.writingToolsParagraphAligned(selection)
      default:
        span = 0..<view.model.linearLength
      }
      let attributed = view.makeWritingToolsAttributedString(for: span)
      let focus =
        selection.isEmpty
        ? NSRange(location: 0, length: span.count)
        : NSRange(location: selection.lowerBound - span.lowerBound, length: selection.count)
      let context = UIWritingToolsCoordinator.Context(attributedString: attributed, range: focus)
      contexts = [context.identifier: span.lowerBound]
      completion([context])
    }

    func writingToolsCoordinator(
      _ writingToolsCoordinator: UIWritingToolsCoordinator,
      replace range: NSRange,
      in context: UIWritingToolsCoordinator.Context,
      proposedText replacementText: NSAttributedString,
      reason: UIWritingToolsCoordinator.TextReplacementReason,
      animationParameters: UIWritingToolsCoordinator.AnimationParameters?,
      completion: @escaping (NSAttributedString?) -> Void
    ) {
      guard let view, !view.isReadOnly, let target = linearRange(range, in: context, view: view)
      else {
        completion(nil)
        return
      }
      view.inputDelegate?.textWillChange(view)
      view.inputDelegate?.selectionWillChange(view)
      let applied = view.applyWritingToolsReplacement(replacementText, to: target)
      view.inputDelegate?.selectionDidChange(view)
      view.inputDelegate?.textDidChange(view)
      completion(applied ? replacementText : nil)
    }

    func writingToolsCoordinator(
      _ writingToolsCoordinator: UIWritingToolsCoordinator,
      select ranges: [NSValue],
      in context: UIWritingToolsCoordinator.Context,
      completion: @escaping () -> Void
    ) {
      if let view, let first = ranges.first?.rangeValue,
        let target = linearRange(first, in: context, view: view)
      {
        view.inputDelegate?.selectionWillChange(view)
        view.model.select(
          anchor: view.model.position(linear: target.lowerBound),
          head: view.model.position(linear: target.upperBound)
        )
        view.refresh(scrollsToCaret: true)
        view.inputDelegate?.selectionDidChange(view)
        view.onBridgeStateChange?()
      }
      completion()
    }

    func writingToolsCoordinator(
      _ writingToolsCoordinator: UIWritingToolsCoordinator,
      requestsBoundingBezierPathsFor range: NSRange,
      in context: UIWritingToolsCoordinator.Context,
      completion: @escaping ([UIBezierPath]) -> Void
    ) {
      guard let view else {
        completion([])
        return
      }
      completion(lineRects(range, in: context, view: view).map { UIBezierPath(rect: $0) })
    }

    func writingToolsCoordinator(
      _ writingToolsCoordinator: UIWritingToolsCoordinator,
      requestsUnderlinePathsFor range: NSRange,
      in context: UIWritingToolsCoordinator.Context,
      completion: @escaping ([UIBezierPath]) -> Void
    ) {
      guard let view else {
        completion([])
        return
      }
      completion(
        lineRects(range, in: context, view: view).map {
          UIBezierPath(rect: CGRect(x: $0.minX, y: $0.maxY - 2, width: $0.width, height: 1))
        })
    }

    func writingToolsCoordinator(
      _ writingToolsCoordinator: UIWritingToolsCoordinator,
      prepareFor textAnimation: UIWritingToolsCoordinator.TextAnimation,
      for range: NSRange,
      in context: UIWritingToolsCoordinator.Context,
      completion: @escaping () -> Void
    ) {
      completion()
    }

    func writingToolsCoordinator(
      _ writingToolsCoordinator: UIWritingToolsCoordinator,
      requestsPreviewFor textAnimation: UIWritingToolsCoordinator.TextAnimation,
      of range: NSRange,
      in context: UIWritingToolsCoordinator.Context,
      completion: @escaping (UITargetedPreview?) -> Void
    ) {
      guard let view, view.window != nil else {
        completion(nil)
        return
      }
      let rects = lineRects(range, in: context, view: view)
      guard let first = rects.first else {
        completion(nil)
        return
      }
      let union = rects.dropFirst().reduce(first) { $0.union($1) }
      let frame = union.intersection(view.viewportVisibleRect)
      let scale = max(1, view.traitCollection.displayScale)
      guard !frame.isEmpty, let image = view.snapshot(of: frame, scale: scale) else {
        completion(nil)
        return
      }
      let localLineRects: [CGRect] = rects.compactMap { lineRect in
        let clipped = lineRect.intersection(frame)
        guard !clipped.isEmpty else { return nil }
        return CGRect(
          x: clipped.minX - frame.minX,
          y: clipped.minY - frame.minY,
          width: clipped.width,
          height: clipped.height
        )
      }
      guard !localLineRects.isEmpty else {
        completion(nil)
        return
      }
      let imageView = UIImageView(image: UIImage(cgImage: image, scale: scale, orientation: .up))
      imageView.frame = frame
      let parameters = UIPreviewParameters(
        textLineRects: localLineRects.map { NSValue(cgRect: $0) })
      let target = UIPreviewTarget(container: view, center: CGPoint(x: frame.midX, y: frame.midY))
      completion(UITargetedPreview(view: imageView, parameters: parameters, target: target))
    }

    func writingToolsCoordinator(
      _ writingToolsCoordinator: UIWritingToolsCoordinator,
      finish textAnimation: UIWritingToolsCoordinator.TextAnimation,
      for range: NSRange,
      in context: UIWritingToolsCoordinator.Context,
      completion: @escaping () -> Void
    ) {
      completion()
    }

    private func linearRange(
      _ range: NSRange,
      in context: UIWritingToolsCoordinator.Context,
      view: NoteEditorView
    ) -> Range<Int>? {
      guard let start = contexts[context.identifier],
        range.location != NSNotFound,
        range.location >= 0,
        range.length >= 0
      else { return nil }
      let total = view.model.linearLength
      let (rawLower, isLowerOverflow) = start.addingReportingOverflow(range.location)
      guard !isLowerOverflow, rawLower <= total else { return nil }
      let (rawUpper, isUpperOverflow) = rawLower.addingReportingOverflow(range.length)
      let upper = isUpperOverflow ? total : min(rawUpper, total)
      return rawLower..<upper
    }

    private func lineRects(
      _ range: NSRange,
      in context: UIWritingToolsCoordinator.Context,
      view: NoteEditorView
    ) -> [CGRect] {
      guard let target = linearRange(range, in: context, view: view) else { return [] }
      let start = view.model.position(linear: target.lowerBound)
      let end = view.model.position(linear: target.upperBound)
      if start == end { return [view.layout.caretRect(start)] }
      return view.layout.selectionRects(from: start, to: end, model: view.model)
    }
  }

  extension NoteEditorView {
    // MARK: - NoteEditorView

    package func installWritingToolsCoordinatorIfAvailable() {
      guard #available(iOS 18.2, *),
        UIWritingToolsCoordinator.isWritingToolsAvailable,
        storedWritingToolsCoordinator == nil
      else { return }
      let delegate = NoteWritingToolsDelegate(view: self)
      let coordinator = UIWritingToolsCoordinator(delegate: delegate)
      coordinator.preferredBehavior = writingToolsBehavior
      coordinator.preferredResultOptions = allowedWritingToolsResultOptions
      addInteraction(coordinator)
      storedWritingToolsDelegate = delegate
      storedWritingToolsCoordinator = coordinator
    }

    package func stopWritingToolsIfActive() {
      guard #available(iOS 18.2, *) else { return }
      if let coordinator = storedWritingToolsCoordinator as? UIWritingToolsCoordinator,
        coordinator.state != .inactive
      {
        coordinator.stopWritingTools()
      }
      if let delegate = storedWritingToolsDelegate as? NoteWritingToolsDelegate {
        delegate.contexts.removeAll()
      }
    }

    package func syncWritingToolsConfiguration() {
      guard #available(iOS 18.2, *),
        let coordinator = storedWritingToolsCoordinator as? UIWritingToolsCoordinator
      else { return }
      coordinator.preferredBehavior = writingToolsBehavior
      coordinator.preferredResultOptions = allowedWritingToolsResultOptions
      if isReadOnly, coordinator.state != .inactive {
        coordinator.stopWritingTools()
      }
    }

    package func writingToolsParagraphAligned(_ range: Range<Int>) -> Range<Int> {
      let bounded = EditorWritingToolsPlanner.clampedLinearRange(range, in: model)
      let lower = model.position(linear: bounded.lowerBound)
      let upper = model.position(linear: bounded.upperBound)
      let start = model.linearStart(of: lower.paragraph)
      let end = model.linearStart(of: upper.paragraph) + model.displayedLength(upper.paragraph)
      return start..<end
    }

    package func makeWritingToolsAttributedString(for span: Range<Int>) -> NSAttributedString {
      let clamped = EditorWritingToolsPlanner.clampedLinearRange(span, in: model)
      guard !clamped.isEmpty else { return NSAttributedString() }
      let lower = model.position(linear: clamped.lowerBound)
      let upper = model.position(linear: clamped.upperBound)
      let units = model.text(from: lower, to: upper)
      let result = NSMutableAttributedString(string: String(decoding: units, as: UTF16.self))
      let fontSize = layout.theme.bodySize
      let baseFont = UIFont.systemFont(ofSize: fontSize)
      result.addAttribute(
        .font, value: baseFont, range: NSRange(location: 0, length: result.length))

      for index in lower.paragraph...upper.paragraph {
        let paragraph = model.document.paragraphs[index]
        guard !EditorWritingToolsPlanner.isRestrictedBlock(paragraph.content.block.kind) else {
          continue
        }
        let paragraphStart = model.linearStart(of: index)
        let from = index == lower.paragraph ? lower.offset : 0
        let to = index == upper.paragraph ? min(upper.offset, paragraph.length) : paragraph.length
        guard from < to else { continue }
        let localBounds = from..<to

        for segment in EditorWritingToolsPlanner.fontSegments(
          in: paragraph.content.spans, bounds: localBounds)
        {
          let location = paragraphStart + segment.range.lowerBound - clamped.lowerBound
          let length = segment.range.count
          guard location >= 0, length > 0, location <= result.length - length else { continue }
          let font = Self.writingToolsStyledFont(
            baseFont: baseFont,
            size: fontSize,
            isBold: segment.isBold,
            isItalic: segment.isItalic,
            isCode: segment.isCode
          )
          result.addAttribute(
            .font, value: font, range: NSRange(location: location, length: length))
        }

        for inlineSpan in paragraph.content.spans {
          let clipped = inlineSpan.range.clamped(to: localBounds)
          guard !clipped.isEmpty else { continue }
          let location = paragraphStart + clipped.lowerBound - clamped.lowerBound
          let length = clipped.count
          guard location >= 0, length > 0, location <= result.length - length else { continue }
          let nsRange = NSRange(location: location, length: length)
          switch inlineSpan.style {
          case .strike:
            result.addAttribute(
              .strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: nsRange)
          case .link(let urlString, title: _):
            if let url = URL(string: urlString) {
              result.addAttribute(.link, value: url, range: nsRange)
            }
          default:
            break
          }
        }
      }

      return result
    }

    @discardableResult
    package func applyWritingToolsReplacement(
      _ replacementText: NSAttributedString, to target: Range<Int>
    ) -> Bool {
      guard !isReadOnly else { return false }
      isApplyingWritingTools = true
      defer { isApplyingWritingTools = false }
      let styledLines =
        Self.hasWritingToolsInlineFormatting(in: replacementText)
        ? Self.extractWritingToolsAttributedLines(from: replacementText) : nil
      var isApplied = false
      edit {
        isApplied = EditorWritingToolsPlanner.applyReplacement(
          plainText: replacementText.string,
          styledLines: styledLines,
          to: target,
          in: model,
          isReadOnly: isReadOnly
        )
      }
      return isApplied
    }

    // MARK: - Private methods

    private static func writingToolsStyledFont(
      baseFont: UIFont, size: CGFloat, isBold: Bool, isItalic: Bool, isCode: Bool
    ) -> UIFont {
      if isCode {
        return UIFont.monospacedSystemFont(ofSize: size, weight: .regular)
      }
      var traits: UIFontDescriptor.SymbolicTraits = []
      if isBold { traits.insert(.traitBold) }
      if isItalic { traits.insert(.traitItalic) }
      guard !traits.isEmpty,
        let descriptor = baseFont.fontDescriptor.withSymbolicTraits(traits)
      else { return baseFont }
      return UIFont(descriptor: descriptor, size: size)
    }

    private static func hasWritingToolsInlineFormatting(
      in attributedString: NSAttributedString
    ) -> Bool {
      let fullRange = NSRange(location: 0, length: attributedString.length)
      guard fullRange.length > 0 else { return false }
      var hasFormatting = false
      attributedString.enumerateAttributes(in: fullRange) { attributes, _, stop in
        if !extractWritingToolsInlineStyles(from: attributes).isEmpty {
          hasFormatting = true
          stop.pointee = true
        }
      }
      return hasFormatting
    }

    private static func extractWritingToolsInlineStyles(
      from attributes: [NSAttributedString.Key: Any]
    ) -> Set<InlineStyle> {
      var styles = Set<InlineStyle>()
      if let font = attributes[.font] as? UIFont {
        let traits = font.fontDescriptor.symbolicTraits
        if traits.contains(.traitMonoSpace) {
          styles.insert(.code)
        } else {
          if traits.contains(.traitBold) { styles.insert(.bold) }
          if traits.contains(.traitItalic) { styles.insert(.italic) }
        }
      }
      if let strike = attributes[.strikethroughStyle] as? Int, strike != 0 {
        styles.insert(.strike)
      } else if let strikeNumber = attributes[.strikethroughStyle] as? NSNumber,
        strikeNumber.intValue != 0
      {
        styles.insert(.strike)
      }
      if let url = attributes[.link] as? URL {
        let raw = url.absoluteString
        if !raw.isEmpty {
          styles.insert(.link(raw, title: nil))
        }
      } else if let raw = attributes[.link] as? String, !raw.isEmpty {
        styles.insert(.link(raw, title: nil))
      }
      return styles
    }

    private static func extractWritingToolsAttributedLines(
      from attributedString: NSAttributedString
    ) -> [EditorWritingToolsPlanner.StyledLine] {
      let string = attributedString.string as NSString
      let total = string.length
      var lines: [EditorWritingToolsPlanner.StyledLine] = []
      var lineStart = 0
      var index = 0

      func appendLine(from start: Int, to end: Int) {
        let length = end - start
        var units = [UInt16](repeating: 0, count: length)
        if length > 0 {
          string.getCharacters(&units, range: NSRange(location: start, length: length))
        }
        var spans: [InlineSpan] = []
        if length > 0 {
          attributedString.enumerateAttributes(
            in: NSRange(location: start, length: length)
          ) { attributes, subrange, _ in
            let styles = extractWritingToolsInlineStyles(from: attributes)
            guard !styles.isEmpty else { return }
            let localLower = subrange.location - start
            let localUpper = localLower + subrange.length
            guard localLower >= 0, localUpper <= length, localLower < localUpper else { return }
            for style in styles {
              spans.append(InlineSpan(localLower..<localUpper, style))
            }
          }
        }
        lines.append(EditorWritingToolsPlanner.StyledLine(units: units, spans: spans))
      }

      while index < total {
        let codeUnit = string.character(at: index)
        if codeUnit == 0x0D {
          appendLine(from: lineStart, to: index)
          if index + 1 < total && string.character(at: index + 1) == 0x0A {
            index += 2
          } else {
            index += 1
          }
          lineStart = index
        } else if codeUnit == 0x0A {
          appendLine(from: lineStart, to: index)
          index += 1
          lineStart = index
        } else {
          index += 1
        }
      }
      appendLine(from: lineStart, to: total)
      return lines
    }
  }
#endif
