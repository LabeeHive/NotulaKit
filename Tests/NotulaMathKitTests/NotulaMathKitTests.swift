import CoreGraphics
import NotulaKit
import NotulaMathKit
import Testing

struct NotulaMathKitTests {
  private struct PixelStats {
    let nonZeroCount: Int
    let averageLuminance: Double
  }

  @Test func parse_Fraction_BuildsFractionNode() {
    // Arrange
    let source = "\\frac{a}{b}"

    // Act
    let node = MathTeXParser.parse(source)

    // Assert
    #expect(node == .fraction(numerator: .symbol("a"), denominator: .symbol("b")))
  }

  @Test func parse_SquareRoot_BuildsSquareRootNode() {
    // Arrange
    let source = "\\sqrt{x+1}"

    // Act
    let node = MathTeXParser.parse(source)

    // Assert
    #expect(
      node == .squareRoot(.sequence([.symbol("x"), .operatorSymbol("+"), .number("1")])))
  }

  @Test func parse_Scripts_BuildsSuperscriptAndSubscript() {
    // Arrange
    let superOnly = "x^2"
    let subOnly = "x_i"
    let combined = "x_i^2"

    // Act
    let superNode = MathTeXParser.parse(superOnly)
    let subNode = MathTeXParser.parse(subOnly)
    let combinedNode = MathTeXParser.parse(combined)

    // Assert
    #expect(
      superNode == .script(base: .symbol("x"), superscript: .number("2"), subscript: nil))
    #expect(
      subNode == .script(base: .symbol("x"), superscript: nil, subscript: .symbol("i")))
    #expect(
      combinedNode
        == .script(base: .symbol("x"), superscript: .number("2"), subscript: .symbol("i")))
  }

  @Test func parse_GreekLettersAndOperators_ConvertsToUnicode() {
    // Arrange
    let source = "\\alpha + \\beta \\leq \\Gamma \\times \\infty \\Rightarrow \\forall \\partial"

    // Act
    let node = MathTeXParser.parse(source)

    // Assert
    #expect(
      node
        == .sequence([
          .symbol("α"),
          .operatorSymbol("+"),
          .symbol("β"),
          .operatorSymbol("≤"),
          .symbol("Γ"),
          .operatorSymbol("×"),
          .operatorSymbol("∞"),
          .operatorSymbol("⇒"),
          .operatorSymbol("∀"),
          .operatorSymbol("∂"),
        ]))
  }

  @Test func parse_TextAndSpacing_ProducesTextAndSpaceNodes() {
    // Arrange
    let source = "x \\, \\text{if } n \\; \\quad \\geq 0"

    // Act
    let node = MathTeXParser.parse(source)

    // Assert
    #expect(
      node
        == .sequence([
          .symbol("x"),
          .space(0.17),
          .text("if "),
          .symbol("n"),
          .space(0.28),
          .space(1.0),
          .operatorSymbol("≥"),
          .number("0"),
        ]))
  }

  @Test func parse_DelimitedExpression_BuildsDelimitedNode() {
    // Arrange
    let source = "\\left(\\frac{1}{2}\\right)"

    // Act
    let node = MathTeXParser.parse(source)

    // Assert
    #expect(
      node
        == .delimited(
          open: "(", close: ")",
          body: .fraction(numerator: .number("1"), denominator: .number("2"))))
  }

  @Test func parse_NestedExpressions_BuildsExpectedAST() {
    // Arrange
    let quadratic = "x = \\frac{-b \\pm \\sqrt{b^2 - 4ac}}{2a}"
    let euler = "e^{i\\pi} + 1 = 0"
    let summation = "\\sum_{i=1}^{n} i^2"

    // Act
    let quadraticNode = MathTeXParser.parse(quadratic)
    let eulerNode = MathTeXParser.parse(euler)
    let summationNode = MathTeXParser.parse(summation)

    // Assert
    if case .sequence(let elements) = quadraticNode {
      #expect(elements.count == 3)
      if case .fraction(let num, _) = elements[2] {
        if case .sequence(let numParts) = num {
          let hasSquareRoot = numParts.contains {
            if case .squareRoot = $0 { return true }
            return false
          }
          #expect(hasSquareRoot)
        } else {
          Issue.record("Expected sequence numerator")
        }
      } else {
        Issue.record("Expected fraction node")
      }
    } else {
      Issue.record("Expected sequence for quadratic formula")
    }

    #expect(
      eulerNode
        == .sequence([
          .script(
            base: .symbol("e"),
            superscript: .sequence([.symbol("i"), .symbol("π")]),
            subscript: nil),
          .operatorSymbol("+"),
          .number("1"),
          .operatorSymbol("="),
          .number("0"),
        ]))

    #expect(
      summationNode
        == .sequence([
          .script(
            base: .operatorSymbol("∑"),
            superscript: .symbol("n"),
            subscript: .sequence([.symbol("i"), .operatorSymbol("="), .number("1")])),
          .script(base: .symbol("i"), superscript: .number("2"), subscript: nil),
        ]))
  }

  @Test func parse_MalformedLaTeX_FallsBackSafelyWithoutCrash() {
    // Arrange
    let malformedInputs = [
      "{a + b",
      "a + b\\",
      "\\frac{a}",
      "\\frac",
      "\\sqrt",
      "\\left(a + b",
      "\\unknowncmd + x^",
      "{{{}}}}}^^^___",
      "",
    ]

    // Act
    let results = malformedInputs.map { MathTeXParser.parse($0) }

    // Assert
    #expect(results.count == malformedInputs.count)
    #expect(
      results[1] == .sequence([.symbol("a"), .operatorSymbol("+"), .symbol("b"), .symbol("\\")]))
    #expect(results[2] == .fraction(numerator: .symbol("a"), denominator: .sequence([])))
  }

  @Test func parse_ValidScriptCombinations_BuildsExpectedScriptAST() {
    // Arrange
    let supThenSub = "x^2_i"
    let nestedSup = "a^{b^c}"

    // Act
    let supThenSubResult = MathTeXParser.parseWithDiagnostics(supThenSub)
    let nestedSupResult = MathTeXParser.parseWithDiagnostics(nestedSup)

    // Assert
    #expect(supThenSubResult.errors.isEmpty)
    #expect(
      supThenSubResult.node
        == .script(base: .symbol("x"), superscript: .number("2"), subscript: .symbol("i")))
    #expect(nestedSupResult.errors.isEmpty)
    #expect(
      nestedSupResult.node
        == .script(
          base: .symbol("a"),
          superscript: .script(base: .symbol("b"), superscript: .symbol("c"), subscript: nil),
          subscript: nil))
  }

  @Test func parse_DeeplyChainedScripts_BoundsASTDepth() {
    // Arrange
    let maxAllowedDepth = 128
    let inputs = [
      "a" + String(repeating: "^a", count: 20_000),
      "a" + String(repeating: "_a", count: 20_000),
      "a" + String(repeating: "^", count: 50_000),
    ]

    // Act
    let depths = inputs.map { astDepth(of: MathTeXParser.parse($0)) }

    // Assert
    for depth in depths {
      #expect(depth > 0)
      #expect(depth <= maxAllowedDepth)
    }
  }

  @Test func parseWithDiagnostics_DeeplyChainedScripts_BoundsASTDepth() {
    // Arrange
    let maxAllowedDepth = 128
    let chainedSuperscripts = "a" + String(repeating: "^a", count: 20_000)
    let chainedSubscripts = "a" + String(repeating: "_a", count: 20_000)
    let bareSuperscripts = "a" + String(repeating: "^", count: 50_000)

    // Act
    let supResult = MathTeXParser.parseWithDiagnostics(chainedSuperscripts)
    let subResult = MathTeXParser.parseWithDiagnostics(chainedSubscripts)
    let bareResult = MathTeXParser.parseWithDiagnostics(bareSuperscripts)
    let supDepth = astDepth(of: supResult.node)
    let subDepth = astDepth(of: subResult.node)
    let bareDepth = astDepth(of: bareResult.node)

    // Assert
    #expect(supDepth > 0)
    #expect(supDepth <= maxAllowedDepth)
    #expect(subDepth > 0)
    #expect(subDepth <= maxAllowedDepth)
    #expect(bareDepth > 0)
    #expect(bareDepth <= maxAllowedDepth)
    #expect(!bareResult.errors.isEmpty)
  }

  @Test func parse_ReenteredAndMixedChainedScripts_BoundsASTDepth() throws {
    // Arrange
    let maxAllowedDepth = 128
    let renderer = NotulaMathRenderer()
    let inputs = [
      "a" + String(repeating: "}^a", count: 20_000),
      "a" + String(repeating: "^a_a", count: 20_000),
      "a" + String(repeating: "}_a^a", count: 10_000),
    ]

    // Act
    let parsedDepths = inputs.map { astDepth(of: MathTeXParser.parseWithDiagnostics($0).node) }
    let measured = inputs.map { source in
      renderer.measure(
        MathRenderRequest(
          latex: source, isDisplay: false, fontSize: 16, themeIdentifier: 1, maxWidth: 400))
    }

    // Assert
    for depth in parsedDepths {
      #expect(depth > 0)
      #expect(depth <= maxAllowedDepth)
    }
    for maybeMetrics in measured {
      let metrics = try #require(maybeMetrics)
      #expect(metrics.width.isFinite)
      #expect(metrics.width > 0)
      #expect(metrics.ascent.isFinite)
      #expect(metrics.ascent > 0)
      #expect(metrics.descent.isFinite)
      #expect(metrics.descent >= 0)
    }
  }

  @Test func parse_CompoundExpressionsWithChainedScripts_BoundsDepthAndPreservesValidForms() throws
  {
    // Arrange
    let maxAllowedDepth = 128
    let renderer = NotulaMathRenderer()
    let validInputs = [
      "\\frac{a^2}{b_i}",
      "\\sqrt{x^2_i}",
      "\\left(a^{b^c}\\right)^2_i",
    ]
    let chainedInputs = [
      "\\frac{a}{b}" + String(repeating: "^a", count: 20_000),
      "\\sqrt{x}" + String(repeating: "_a", count: 20_000),
      "\\left(x\\right)" + String(repeating: "^a_a", count: 20_000),
    ]

    // Act
    let validResults = validInputs.map { MathTeXParser.parseWithDiagnostics($0) }
    let chainedDepths = chainedInputs.map { astDepth(of: MathTeXParser.parse($0)) }
    let chainedMetrics = chainedInputs.map { source in
      renderer.measure(
        MathRenderRequest(
          latex: source, isDisplay: true, fontSize: 16, themeIdentifier: 1, maxWidth: 400))
    }

    // Assert
    for result in validResults {
      #expect(result.errors.isEmpty)
    }
    for depth in chainedDepths {
      #expect(depth > 0)
      #expect(depth <= maxAllowedDepth)
    }
    for maybeMetrics in chainedMetrics {
      let metrics = try #require(maybeMetrics)
      #expect(metrics.width.isFinite)
      #expect(metrics.width > 0)
      #expect(metrics.ascent.isFinite)
      #expect(metrics.ascent > 0)
      #expect(metrics.descent.isFinite)
      #expect(metrics.descent >= 0)
    }
  }

  @Test(arguments: ["\\binom{", "\\begin{"])
  func parseWithDiagnostics_UnclosedBracesOnPeekCommands_ScalesLinearly(token: String) {
    // Arrange
    let smallInput = String(repeating: token, count: 1_500)
    let largeInput = String(repeating: token, count: 6_000)
    let clock = ContinuousClock()
    _ = MathTeXParser.parseWithDiagnostics(String(repeating: token, count: 100))

    // Act
    let smallStart = clock.now
    let smallResult = MathTeXParser.parseWithDiagnostics(smallInput)
    let smallElapsed = clock.now - smallStart

    let largeStart = clock.now
    let largeResult = MathTeXParser.parseWithDiagnostics(largeInput)
    let largeElapsed = clock.now - largeStart

    // Assert
    #expect(!smallResult.errors.isEmpty)
    #expect(!largeResult.errors.isEmpty)
    #expect(
      largeElapsed < max(smallElapsed * 8, .milliseconds(50)),
      "token: \(token), small: \(smallElapsed), large: \(largeElapsed)")
  }

  @Test func measure_DisplayStyle_IsLargerThanInline() {
    // Arrange
    let renderer = NotulaMathRenderer()
    let inlineRequest = MathRenderRequest(
      latex: "x^2 + y^2 = r^2", isDisplay: false, fontSize: 16, themeIdentifier: 1, maxWidth: 400)
    let displayRequest = MathRenderRequest(
      latex: "x^2 + y^2 = r^2", isDisplay: true, fontSize: 16, themeIdentifier: 1, maxWidth: 400)

    // Act
    let inlineMetrics = renderer.measure(inlineRequest)
    let displayMetrics = renderer.measure(displayRequest)

    // Assert
    #expect(inlineMetrics != nil)
    #expect(displayMetrics != nil)
    if let inline = inlineMetrics, let display = displayMetrics {
      #expect(display.width > inline.width)
      #expect((display.ascent + display.descent) > (inline.ascent + inline.descent))
    }
  }

  @Test func measure_Fraction_IsTallerThanSingleSymbol() {
    // Arrange
    let renderer = NotulaMathRenderer()
    let symbolRequest = MathRenderRequest(
      latex: "x", isDisplay: false, fontSize: 16, themeIdentifier: 1, maxWidth: 400)
    let fractionRequest = MathRenderRequest(
      latex: "\\frac{a+b}{c+d}", isDisplay: false, fontSize: 16, themeIdentifier: 1, maxWidth: 400)

    // Act
    let symbolMetrics = renderer.measure(symbolRequest)
    let fractionMetrics = renderer.measure(fractionRequest)

    // Assert
    #expect(symbolMetrics != nil)
    #expect(fractionMetrics != nil)
    if let symbol = symbolMetrics, let fraction = fractionMetrics {
      let symbolHeight = symbol.ascent + symbol.descent
      let fractionHeight = fraction.ascent + fraction.descent
      #expect(fractionHeight > symbolHeight)
      #expect(fraction.width > symbol.width)
    }
  }

  @Test func measure_CacheEviction_ContinuesWorkingBeyondCapacity() {
    // Arrange
    let renderer = NotulaMathRenderer(cacheCapacity: 2)

    // Act
    let first = renderer.measure(
      MathRenderRequest(
        latex: "a", isDisplay: false, fontSize: 14, themeIdentifier: 1, maxWidth: 200))
    let second = renderer.measure(
      MathRenderRequest(
        latex: "b", isDisplay: false, fontSize: 14, themeIdentifier: 1, maxWidth: 200))
    let third = renderer.measure(
      MathRenderRequest(
        latex: "c", isDisplay: false, fontSize: 14, themeIdentifier: 1, maxWidth: 200))
    let firstAgain = renderer.measure(
      MathRenderRequest(
        latex: "a", isDisplay: false, fontSize: 14, themeIdentifier: 1, maxWidth: 200))

    // Assert
    #expect(first != nil)
    #expect(second != nil)
    #expect(third != nil)
    #expect(first == firstAgain)
  }

  @Test func measure_DeeplyChainedScripts_ReturnsFinitePositiveMetrics() throws {
    // Arrange
    let renderer = NotulaMathRenderer()
    let inputs = [
      "a" + String(repeating: "^a", count: 20_000),
      "a" + String(repeating: "_a", count: 20_000),
      "a" + String(repeating: "^", count: 50_000),
    ]

    // Act
    let results = inputs.map { source in
      renderer.measure(
        MathRenderRequest(
          latex: source, isDisplay: false, fontSize: 16, themeIdentifier: 1, maxWidth: 400))
    }

    // Assert
    for maybeMetrics in results {
      let metrics = try #require(maybeMetrics)
      #expect(metrics.width.isFinite)
      #expect(metrics.width > 0)
      #expect(metrics.ascent.isFinite)
      #expect(metrics.ascent > 0)
      #expect(metrics.descent.isFinite)
      #expect(metrics.descent >= 0)
    }
  }

  @Test(arguments: [CGFloat.infinity, 1e308, .nan, -10])
  func measure_NonFiniteOrOverflowFontSize_ReturnsFinitePositiveMetrics(fontSize: CGFloat) throws {
    // Arrange
    let renderer = NotulaMathRenderer()
    let request = MathRenderRequest(
      latex: "x+y", isDisplay: true, fontSize: fontSize, themeIdentifier: 1, maxWidth: 400)

    // Act
    let maybeMetrics = renderer.measure(request)

    // Assert
    let metrics = try #require(maybeMetrics)
    #expect(metrics.width.isFinite)
    #expect(metrics.width > 0)
    #expect(metrics.ascent.isFinite)
    #expect(metrics.ascent > 0)
    #expect(metrics.descent.isFinite)
    #expect(metrics.descent >= 0)
  }

  @Test func draw_OffscreenContext_ProducesNonEmptyPixelsInLightAndDarkThemes() {
    // Arrange
    let renderer = NotulaMathRenderer()
    let request = MathRenderRequest(
      latex: "x = \\frac{-b \\pm \\sqrt{b^2 - 4ac}}{2a}",
      isDisplay: true, fontSize: 18, themeIdentifier: 1, maxWidth: 320)
    let lightTheme = NoteTheme.standard(dark: false, bodySize: 16)
    let darkTheme = NoteTheme.standard(dark: true, bodySize: 16)

    // Act
    let lightPixels = renderPixels(renderer: renderer, request: request, theme: lightTheme)
    let darkPixels = renderPixels(renderer: renderer, request: request, theme: darkTheme)

    // Assert
    #expect(lightPixels.nonZeroCount > 0)
    #expect(darkPixels.nonZeroCount > 0)
    #expect(lightPixels.averageLuminance < darkPixels.averageLuminance)
  }

  @Test func draw_DeeplyChainedScripts_ProducesNonEmptyPixels() {
    // Arrange
    let renderer = NotulaMathRenderer()
    let theme = NoteTheme.standard(dark: false, bodySize: 16)
    let inputs = [
      "a" + String(repeating: "^a", count: 20_000),
      "a" + String(repeating: "_a", count: 20_000),
      "a" + String(repeating: "^", count: 50_000),
    ]

    // Act
    let pixelStats = inputs.map { source in
      renderPixels(
        renderer: renderer,
        request: MathRenderRequest(
          latex: source, isDisplay: false, fontSize: 16, themeIdentifier: 1, maxWidth: 320),
        theme: theme)
    }

    // Assert
    for stats in pixelStats {
      #expect(stats.nonZeroCount > 0)
    }
  }

  @Test func measureAndDraw_LongFormulaExceedingMaxWidth_FitsWithinBounds() throws {
    // Arrange
    let renderer = NotulaMathRenderer()
    let maxWidth: CGFloat = 120
    let request = MathRenderRequest(
      latex: "a + b + c + d + e + f + g + h + i + j + k + l + m + n",
      isDisplay: true, fontSize: 16, themeIdentifier: 1, maxWidth: maxWidth)
    let theme = NoteTheme.standard(dark: false, bodySize: 16)
    let canvasWidth = 320
    let canvasHeight = 120
    let bytesPerRow = canvasWidth * 4
    var buffer = [UInt8](repeating: 0, count: canvasHeight * bytesPerRow)
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue
    let context = try #require(
      CGContext(
        data: &buffer, width: canvasWidth, height: canvasHeight, bitsPerComponent: 8,
        bytesPerRow: bytesPerRow, space: colorSpace, bitmapInfo: bitmapInfo))
    context.translateBy(x: 0, y: CGFloat(canvasHeight))
    context.scaleBy(x: 1, y: -1)
    let drawRect = CGRect(x: 20, y: 0, width: maxWidth, height: CGFloat(canvasHeight))

    // Act
    let metrics = try #require(renderer.measure(request))
    renderer.draw(
      request, in: context, rect: drawRect, baseline: CGFloat(canvasHeight) * 0.55, theme: theme)
    var insideCount = 0
    var outsideCount = 0
    for y in 0..<canvasHeight {
      for x in 0..<canvasWidth {
        let alpha = buffer[y * bytesPerRow + x * 4 + 3]
        if alpha > 0 {
          if x >= Int(drawRect.minX) && x < Int(drawRect.maxX) {
            insideCount += 1
          } else {
            outsideCount += 1
          }
        }
      }
    }

    // Assert
    #expect(metrics.width.isFinite)
    #expect(metrics.width > 0)
    #expect(metrics.width <= maxWidth)
    #expect(insideCount > 0)
    #expect(outsideCount == 0)
  }

  private func renderPixels(
    renderer: NotulaMathRenderer, request: MathRenderRequest, theme: NoteTheme
  ) -> PixelStats {
    let width = 320
    let height = 120
    let bytesPerRow = width * 4
    var buffer = [UInt8](repeating: 0, count: height * bytesPerRow)
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue
    guard
      let context = CGContext(
        data: &buffer, width: width, height: height, bitsPerComponent: 8,
        bytesPerRow: bytesPerRow, space: colorSpace, bitmapInfo: bitmapInfo)
    else {
      return PixelStats(nonZeroCount: 0, averageLuminance: 0)
    }

    context.translateBy(x: 0, y: CGFloat(height))
    context.scaleBy(x: 1, y: -1)

    let rect = CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height))
    renderer.draw(request, in: context, rect: rect, baseline: CGFloat(height) * 0.55, theme: theme)

    var nonZeroCount = 0
    var luminanceSum = 0.0
    for offset in stride(from: 0, to: buffer.count, by: 4) {
      let alpha = buffer[offset + 3]
      if alpha > 0 {
        nonZeroCount += 1
        let red = Double(buffer[offset])
        let green = Double(buffer[offset + 1])
        let blue = Double(buffer[offset + 2])
        luminanceSum += (0.299 * red + 0.587 * green + 0.114 * blue) / Double(alpha)
      }
    }
    let avgLuminance = nonZeroCount > 0 ? luminanceSum / Double(nonZeroCount) : 0
    return PixelStats(nonZeroCount: nonZeroCount, averageLuminance: avgLuminance)
  }

  private func astDepth(of root: MathNode) -> Int {
    var maxDepth = 0
    var stack = [(root, 1)]
    while let (node, depth) = stack.popLast() {
      if depth > maxDepth {
        maxDepth = depth
      }
      switch node {
      case .symbol, .number, .operatorSymbol, .text, .space:
        break
      case .sequence(let children):
        for child in children {
          stack.append((child, depth + 1))
        }
      case .fraction(let numerator, let denominator):
        stack.append((numerator, depth + 1))
        stack.append((denominator, depth + 1))
      case .squareRoot(let radicand):
        stack.append((radicand, depth + 1))
      case .script(let base, let superscript, let subscriptNode):
        stack.append((base, depth + 1))
        if let superscript {
          stack.append((superscript, depth + 1))
        }
        if let subscriptNode {
          stack.append((subscriptNode, depth + 1))
        }
      case .delimited(_, _, let body):
        stack.append((body, depth + 1))
      }
    }
    return maxDepth
  }
}
