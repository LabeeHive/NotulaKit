import XCTest

final class NoteEditorUITests: XCTestCase {
  private struct SelectionSnapshot: Equatable {
    var range: Range<Int>
    var startHandle: CGPoint?
    var endHandle: CGPoint?
    var midpoint: CGPoint?
  }

  private let boldSample = "a **太字の中** b\n2行目はそのまま"

  // MARK: Helpers

  override func setUp() {
    continueAfterFailure = false
  }

  // MARK: Typing

  func testTypingWithKeyboardAppendsToLastLine() {
    // Arrange
    let app = launch(["--sample", "bold"])
    tapEndOfDocument(app)

    // Act
    app.typeText("xyz")

    // Assert
    XCTAssertEqual(export(app), boldSample + "xyz")
  }

  func testDeleteKeyRemovesTypedCharacters() {
    // Arrange
    let app = launch(["--sample", "bold"])
    tapEndOfDocument(app)
    app.typeText("xyz")

    // Act
    app.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 3))

    // Assert
    XCTAssertEqual(export(app), boldSample)
  }

  func testReturnKeyStartsNewParagraph() {
    // Arrange
    let app = launch(["--sample", "bold"])
    tapEndOfDocument(app)

    // Act
    app.typeText("\nnext")

    // Assert
    XCTAssertEqual(export(app), boldSample + "\nnext")
  }

  func testBackspaceAtStartOfNewParagraphJoinsAndKeepsEditing() {
    // Arrange
    let app = launch(["--sample", "bold"])
    tapEndOfDocument(app)
    app.typeText("\n")
    XCTAssertTrue(waitForExport(app, boldSample + "\n"))

    // Act
    app.typeText(XCUIKeyboardKey.delete.rawValue)
    XCTAssertTrue(waitForExport(app, boldSample))
    app.typeText("xyz")

    // Assert
    XCTAssertTrue(waitForExport(app, boldSample + "xyz"))
  }

  func testTapAtTopLeftPlacesCaretBeforeFirstCharacter() {
    // Arrange
    let app = launch(["--sample", "bold"])
    let editor = app.descendants(matching: .any)["editor"]
    tapEndOfDocument(app)

    // Act
    editor.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 2, dy: 2)).tap()
    app.typeText("z")

    // Assert
    XCTAssertEqual(export(app), "z" + boldSample)
  }

  // MARK: Tapping

  func testTapOnCheckboxTogglesTask() {
    // Arrange
    let app = launch(["--sample", "gfm", "--checkbox-probe"])
    let editor = app.descendants(matching: .any)["editor"]
    let before = export(app)
    XCTAssertTrue(before.contains("- [ ] https://github.com/"))
    let checkboxes = checkboxPoints(app)
    XCTAssertGreaterThan(checkboxes.count, 1, "missing checkbox geometry for the second task")
    let secondCheckbox = checkboxes.indices.contains(1) ? checkboxes[1] : .zero

    // Act
    editorCoordinate(editor, point: secondCheckbox).tap()

    // Assert
    let after = export(app)
    XCTAssertEqual(
      after,
      before.replacingOccurrences(
        of: "- [ ] https://github.com/", with: "- [x] https://github.com/"))
  }

  // MARK: Undo gestures

  func testThreeFingerDoubleTapUndoesTyping() {
    // Arrange
    let app = launch(["--sample", "bold"])
    let editor = app.descendants(matching: .any)["editor"]
    tapEndOfDocument(app)
    app.typeText("xyz")
    XCTAssertEqual(export(app), boldSample + "xyz")

    // Act
    editor.tap(withNumberOfTaps: 2, numberOfTouches: 3)

    // Assert
    XCTAssertTrue(waitForExport(app, boldSample))
  }

  // MARK: Selection and edit menu

  func testLongPressSelectionCopyAndPasteThroughEditMenu() throws {
    try checkCopyPaste(
      expandingSelection: true, destination: 17,
      expected: "a **太字の中** b\n2行目はそのまま**太字の中** b")
  }

  func testDoubleTapSelectionCopyAndPasteThroughEditMenu() throws {
    try checkCopyPaste(
      expandingSelection: false, destination: 17,
      expected: "a **太字の中** b\n2行目はそのまま**太字**")
  }

  func testLongPressSelectionCopyAndPasteInMiddleOfParagraph() throws {
    try checkCopyPaste(
      expandingSelection: true, destination: 12,
      expected: "a **太字の中** b\n2行目**太字の中** bはそのまま")
  }

  func testDoubleTapSelectionCopyAndPasteInMiddleOfParagraph() throws {
    try checkCopyPaste(
      expandingSelection: false, destination: 12,
      expected: "a **太字の中** b\n2行目**太字**はそのまま")
  }

  func testLongPressSelectionCopyAndPasteAtStartOfParagraph() throws {
    try checkCopyPaste(
      expandingSelection: true, destination: 9,
      expected: "a **太字の中** b\n**太字の中** b2行目はそのまま")
  }

  func testDoubleTapSelectionCopyAndPasteAtStartOfParagraph() throws {
    try checkCopyPaste(
      expandingSelection: false, destination: 9,
      expected: "a **太字の中** b\n**太字**2行目はそのまま")
  }

  func testSelectAllCutAndUndoThroughEditMenu() {
    // Arrange
    let app = launch(["--sample", "bold"])
    let editor = app.descendants(matching: .any)["editor"]
    tapEndOfDocument(app)

    // Act
    editor.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.4)).tap()
    let selectAllButton = menuButton(in: app, titles: ["Select All", "すべて選択"], timeout: 5)
    XCTAssertNotNil(selectAllButton, "edit menu Select All action did not appear")
    selectAllButton?.tap()

    var cutButton = menuButton(in: app, titles: ["Cut", "カット"], timeout: 2)
    if cutButton == nil {
      editor.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 48, dy: 28)).tap()
      cutButton = menuButton(in: app, titles: ["Cut", "カット"], timeout: 5)
    }
    XCTAssertNotNil(cutButton, "edit menu Cut action did not appear")
    cutButton?.tap()
    XCTAssertTrue(waitForExport(app, ""))

    editor.tap(withNumberOfTaps: 2, numberOfTouches: 3)

    // Assert
    XCTAssertTrue(waitForExport(app, boldSample))
  }

  // MARK: Japanese input

  func testKanaCompositionStaysOutOfMarkdownUntilCandidateIsChosen() {
    // Arrange
    let app = launch(["--sample", "bold"])
    tapEndOfDocument(app)
    XCTAssertTrue(switchToJapaneseKeyboard(app), "the Japanese Kana keyboard is not enabled")
    defer { _ = switchToEnglishKeyboard(app) }

    // Act
    for (key, taps) in [("な", 2), ("は", 5), ("わ", 3)] {
      for _ in 0..<taps { app.keys[key].tap() }
    }
    let composing = export(app)
    let candidate = app.cells.staticTexts["日本"].firstMatch
    XCTAssertTrue(candidate.waitForExistence(timeout: 5))
    candidate.tap()

    // Assert
    XCTAssertEqual(composing, boldSample)
    XCTAssertEqual(export(app), boldSample + "日本")
  }

  // MARK: Performance

  func testScrollingLargeNoteHitches() {
    let app = launch(["--stress", "3000"])
    let editor = app.descendants(matching: .any)["editor"]
    let options = XCTMeasureOptions()
    options.invocationOptions = [.manuallyStop]
    measure(metrics: [XCTOSSignpostMetric.scrollingAndDecelerationMetric], options: options) {
      editor.swipeUp(velocity: .fast)
      stopMeasuring()
      editor.swipeDown(velocity: .fast)
    }
  }

  func testScrollingFramePacing() {
    // Arrange
    let app = XCUIApplication()
    app.launchArguments = ["--stress", "3000", "--frame-probe"]
    app.launch()
    let editor = app.descendants(matching: .any)["editor"]
    XCTAssertTrue(editor.waitForExistence(timeout: 10))

    // Act
    for _ in 0..<5 {
      editor.swipeUp(velocity: .fast)
    }
    for _ in 0..<5 {
      editor.swipeDown(velocity: .fast)
    }
    waitForFrameReportToSettle(app)

    // Assert
    let report = app.staticTexts["frames"].value as? String ?? ""
    let attachment = XCTAttachment(string: report)
    attachment.name = "frame pacing"
    attachment.lifetime = .keepAlways
    add(attachment)
    let numbers = report.split(separator: " ").compactMap { Double($0) }
    XCTAssertEqual(numbers.count, 5, report)
    let frames = numbers.first ?? 0
    let late = numbers.count > 1 ? numbers[1] : .infinity
    XCTAssertGreaterThan(frames, 600, report)
    XCTAssertLessThanOrEqual(late, frames * 0.005, report)
  }

  func testLaunchTime() {
    measure(metrics: [XCTApplicationLaunchMetric()]) {
      let app = XCUIApplication()
      app.launchArguments = ["--stress", "3000"]
      app.launch()
    }
  }

  private func checkCopyPaste(
    expandingSelection: Bool, destination: Int, expected: String
  ) throws {
    // Arrange
    let app = launch(["--sample", "bold", "--selection-probe"])
    let editor = app.descendants(matching: .any)["editor"]
    tapEndOfDocument(app)
    _ = switchToEnglishKeyboard(app)
    let source = expandingSelection ? 2..<8 : 2..<4
    XCTAssertEqual(export(app), boldSample, "initial Markdown")

    // Act
    if expandingSelection {
      try expandSelection(in: app, editor: editor)
    } else {
      characterCoordinate(in: app, editor: editor, offset: 2).doubleTap()
      if let select = menuButton(in: app, titles: ["Select", "選択"], timeout: 1.5),
        menuButton(in: app, titles: ["Copy", "コピー"], timeout: 0.5) == nil
      {
        select.tap()
      }
    }
    let selection = try XCTUnwrap(
      waitForSelection(app) { $0.range == source && $0.midpoint != nil },
      "selection probe did not report a source range")
    XCTAssertEqual(selection.range, source, "selection before Copy")
    try copyCurrentSelection(in: app, editor: editor, selection: selection)
    XCTAssertEqual(export(app), boldSample, "Copy changed the source")
    try paste(in: app, editor: editor, at: destination)

    // Assert
    XCTAssertTrue(
      waitForExport(app, expected),
      "Paste at \(destination) expected \(expected), got \(export(app))")
    let end = destination + source.count
    let caret = waitForSelection(app) { $0.range == end..<end }
    XCTAssertEqual(caret?.range, end..<end, "caret after Paste at \(destination)")
    editor.tap(withNumberOfTaps: 2, numberOfTouches: 3)
    XCTAssertTrue(
      waitForExport(app, boldSample),
      "one Undo after Paste at \(destination) expected \(boldSample), got \(export(app))")
  }

  private func expandSelection(in app: XCUIApplication, editor: XCUIElement) throws {
    let target = caretCoordinate(in: app, editor: editor, offset: 2)
    let end = caretCoordinate(in: app, editor: editor, offset: 8)
    target.press(forDuration: 0.8)
    var select = menuButton(in: app, titles: ["Select", "選択"], timeout: 1.0)
    if select == nil, let snapshot = selectionSnapshot(app), snapshot.range.isEmpty {
      let caret = caretCoordinate(in: app, editor: editor, offset: snapshot.range.lowerBound)
      select = openEditMenu(in: app, at: caret, titles: ["Select", "選択"])
    }
    if let select, menuButton(in: app, titles: ["Copy", "コピー"], timeout: 0.5) == nil {
      select.tap()
    }
    let initial = waitForSelection(app) { !$0.range.isEmpty && $0.endHandle != nil }
    let handle = try XCTUnwrap(
      initial?.endHandle,
      "long press produced no end handle, Select found \(select != nil), "
        + "selection \(String(describing: initial?.range))")
    editorCoordinate(editor, point: handle).press(forDuration: 0.25, thenDragTo: end)
  }

  private func launch(_ arguments: [String]) -> XCUIApplication {
    let app = XCUIApplication()
    app.launchArguments = arguments + ["--export-probe"]
    app.launch()
    XCTAssertTrue(app.descendants(matching: .any)["editor"].waitForExistence(timeout: 10))
    return app
  }

  private func tapEndOfDocument(_ app: XCUIApplication) {
    let editor = app.descendants(matching: .any)["editor"]
    editor.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.4)).tap()
    XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "no software keyboard")
    let onboarding = app.buttons["Continue"]
    if onboarding.waitForExistence(timeout: 2) {
      onboarding.tap()
    }
  }

  private func export(_ app: XCUIApplication) -> String {
    app.staticTexts["export"].label
  }

  private func waitForExport(_ app: XCUIApplication, _ expected: String) -> Bool {
    let predicate = NSPredicate(format: "label == %@", expected)
    let expectation = XCTNSPredicateExpectation(
      predicate: predicate, object: app.staticTexts["export"])
    return XCTWaiter.wait(for: [expectation], timeout: 5) == .completed
  }

  private func menuButton(
    in app: XCUIApplication, titles: [String], timeout: TimeInterval
  ) -> XCUIElement? {
    let deadline = Date().addingTimeInterval(timeout)
    repeat {
      for title in titles {
        let menuItem = app.menuItems[title].firstMatch
        if menuItem.exists && menuItem.isHittable { return menuItem }
        let button = app.buttons[title].firstMatch
        if button.exists && button.isHittable { return button }
      }
      RunLoop.current.run(until: Date().addingTimeInterval(0.1))
    } while Date() < deadline
    return nil
  }

  private func editorCoordinate(_ editor: XCUIElement, point: CGPoint) -> XCUICoordinate {
    editor.coordinate(withNormalizedOffset: .zero).withOffset(
      CGVector(dx: point.x, dy: point.y))
  }

  private func caretPoints(_ app: XCUIApplication) -> [CGPoint] {
    let probe = app.staticTexts["carets"]
    XCTAssertTrue(probe.waitForExistence(timeout: 5), "caret geometry probe did not appear")
    let raw = probe.label
    return raw.split(separator: " ").compactMap { pair in
      let parts = pair.split(separator: ",")
      guard parts.count == 2, let x = Double(parts[0]), let y = Double(parts[1]) else {
        return nil
      }
      return CGPoint(x: x, y: y)
    }
  }

  private func checkboxPoints(_ app: XCUIApplication) -> [CGPoint] {
    let probe = app.staticTexts["checkboxes"]
    XCTAssertTrue(probe.waitForExistence(timeout: 5), "checkbox geometry probe did not appear")
    return probe.label.split(separator: " ").compactMap { pair in
      let parts = pair.split(separator: ",")
      guard parts.count == 2, let x = Double(parts[0]), let y = Double(parts[1]) else {
        return nil
      }
      return CGPoint(x: x, y: y)
    }
  }

  private func waitForFrameReportToSettle(_ app: XCUIApplication, timeout: TimeInterval = 15) {
    let probe = app.staticTexts["frames"]
    let deadline = Date().addingTimeInterval(timeout)
    var previous = ""
    var stableReads = 0
    repeat {
      let current = probe.value as? String ?? ""
      stableReads = !current.isEmpty && current == previous ? stableReads + 1 : 0
      if stableReads >= 5 { return }
      previous = current
      RunLoop.current.run(until: Date().addingTimeInterval(0.2))
    } while Date() < deadline
  }

  private func caretCoordinate(
    in app: XCUIApplication, editor: XCUIElement, offset: Int
  ) -> XCUICoordinate {
    let points = caretPoints(app)
    XCTAssertGreaterThan(points.count, offset, "missing caret geometry for offset \(offset)")
    let point = points.indices.contains(offset) ? points[offset] : .zero
    return editorCoordinate(editor, point: point)
  }

  private func characterCoordinate(
    in app: XCUIApplication, editor: XCUIElement, offset: Int
  ) -> XCUICoordinate {
    let points = caretPoints(app)
    XCTAssertGreaterThan(
      points.count, offset + 1, "missing character geometry for offset \(offset)")
    guard points.indices.contains(offset + 1) else {
      return editorCoordinate(editor, point: .zero)
    }
    let start = points[offset]
    let end = points[offset + 1]
    return editorCoordinate(editor, point: CGPoint(x: (start.x + end.x) / 2, y: start.y))
  }

  private func selectionSnapshot(_ app: XCUIApplication) -> SelectionSnapshot? {
    let parts = app.staticTexts["selection"].label.split(separator: " ")
    guard parts.count >= 2, let lower = Int(parts[0]), let upper = Int(parts[1]), lower <= upper
    else {
      return nil
    }
    guard parts.count >= 8,
      let startX = Double(parts[2]), let startY = Double(parts[3]),
      let endX = Double(parts[4]), let endY = Double(parts[5]),
      let midX = Double(parts[6]), let midY = Double(parts[7])
    else {
      return SelectionSnapshot(range: lower..<upper)
    }
    return SelectionSnapshot(
      range: lower..<upper,
      startHandle: CGPoint(x: startX, y: startY),
      endHandle: CGPoint(x: endX, y: endY),
      midpoint: CGPoint(x: midX, y: midY))
  }

  private func waitForSelection(
    _ app: XCUIApplication, timeout: TimeInterval = 5,
    matching predicate: (SelectionSnapshot) -> Bool
  ) -> SelectionSnapshot? {
    let deadline = Date().addingTimeInterval(timeout)
    repeat {
      if let snapshot = selectionSnapshot(app), predicate(snapshot) {
        return snapshot
      }
      RunLoop.current.run(until: Date().addingTimeInterval(0.1))
    } while Date() < deadline
    return selectionSnapshot(app)
  }

  private func copyCurrentSelection(
    in app: XCUIApplication, editor: XCUIElement, selection: SelectionSnapshot
  ) throws {
    var copyButton = menuButton(in: app, titles: ["Copy", "コピー"], timeout: 2)
    if copyButton == nil, let midpoint = selection.midpoint {
      editorCoordinate(editor, point: midpoint).tap()
      copyButton = menuButton(in: app, titles: ["Copy", "コピー"], timeout: 5)
    }
    let copy = try XCTUnwrap(copyButton, "edit menu Copy action did not appear")
    XCTAssertEqual(selectionSnapshot(app)?.range, selection.range, "opening Copy changed selection")
    copy.tap()
  }

  private func paste(in app: XCUIApplication, editor: XCUIElement, at offset: Int) throws {
    let target =
      offset == 17
      ? editor.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.4))
      : caretCoordinate(in: app, editor: editor, offset: offset)
    target.tap()
    let expected = offset..<offset
    let placed = waitForSelection(app) { $0.range == expected }
    XCTAssertEqual(placed?.range, expected, "positioning the caret before Paste")
    let titles = ["Paste", "ペースト"]
    let button =
      menuButton(in: app, titles: titles, timeout: 1)
      ?? openEditMenu(in: app, at: target, titles: titles)
    XCTAssertEqual(selectionSnapshot(app)?.range, expected, "opening Paste moved the caret")
    let paste = try XCTUnwrap(
      button,
      "no Paste at \(offset), menu items \(app.menuItems.allElementsBoundByIndex.map(\.label))")
    paste.tap()
  }

  private func openEditMenu(
    in app: XCUIApplication, at target: XCUICoordinate, titles: [String]
  ) -> XCUIElement? {
    for _ in 0..<5 {
      target.tap()
      if let button = menuButton(in: app, titles: titles, timeout: 1.5) {
        return button
      }
    }
    return nil
  }

  private func switchToJapaneseKeyboard(_ app: XCUIApplication) -> Bool {
    let globe = app.buttons["Next keyboard"]
    guard globe.waitForExistence(timeout: 5) else { return false }
    for _ in 0..<4 where !app.keys["空白"].exists && !app.buttons["空白"].exists {
      globe.tap()
    }
    return app.keys["空白"].exists || app.buttons["空白"].exists
  }

  private func switchToEnglishKeyboard(_ app: XCUIApplication) -> Bool {
    if app.keys["space"].exists || app.buttons["space"].exists { return true }
    let globe = app.buttons["Next keyboard"]
    guard globe.waitForExistence(timeout: 5) else { return false }
    for _ in 0..<4 where !app.keys["space"].exists && !app.buttons["space"].exists {
      globe.tap()
    }
    return app.keys["space"].exists || app.buttons["space"].exists
  }
}
