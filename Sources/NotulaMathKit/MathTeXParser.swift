public enum MathTeXParser {
  private struct ParserState {
    private enum PeekedEnvironment {
      case missing
      case unclosed
      case found(name: String, closeBraceIndex: Int)
    }

    private let characters: [Character]
    private let utf16Offsets: [Int]
    private var index = 0
    private(set) var errors: [MathSyntaxError] = []
    private var environmentStack: [(name: String, range: Range<Int>)] = []
    private var matchingCloseBraces: [Int]?

    init(source: String) {
      let chars = Array(source)
      var offsets: [Int] = []
      offsets.reserveCapacity(chars.count + 1)
      var currentOffset = 0
      for ch in chars {
        offsets.append(currentOffset)
        currentOffset += ch.utf16.count
      }
      offsets.append(currentOffset)
      self.characters = chars
      self.utf16Offsets = offsets
    }

    mutating func parseSequence(
      stopAtBrace: Bool, stopAtRight: Bool, depth: Int
    ) -> (node: MathNode, isBraceClosed: Bool) {
      guard depth < MathTeXParser.maxDepth else {
        return (.sequence([]), false)
      }
      var nodes: [MathNode] = []
      var isBraceClosed = false
      sequenceLoop: while index < characters.count {
        skipWhitespace()
        guard index < characters.count else { break sequenceLoop }

        let current = characters[index]
        if current == "}" {
          if stopAtBrace {
            index += 1
            isBraceClosed = true
            break sequenceLoop
          }
          errors.append(
            MathSyntaxError(
              kind: .unexpectedClosingBrace, range: utf16Range(index..<(index + 1))))
          index += 1
          continue sequenceLoop
        }

        if stopAtRight && isLookingAtRightCommand() {
          break sequenceLoop
        }

        if current == "^" || current == "_" {
          let base = nodes.isEmpty ? MathNode.sequence([]) : nodes.removeLast()
          let scripted = parseScripts(base: base, depth: depth + 1)
          nodes.append(scripted)
          continue sequenceLoop
        }

        let atom = parseAtom(depth: depth + 1)
        skipWhitespace()
        if index < characters.count && (characters[index] == "^" || characters[index] == "_") {
          let scripted = parseScripts(base: atom, depth: depth + 1)
          nodes.append(scripted)
        } else {
          nodes.append(atom)
        }
      }

      if nodes.count == 1 {
        return (nodes[0], isBraceClosed)
      }
      return (.sequence(nodes), isBraceClosed)
    }

    mutating func finalizeDiagnostics() {
      for entry in environmentStack {
        errors.append(
          MathSyntaxError(kind: .unclosedEnvironment(name: entry.name), range: entry.range))
      }
      environmentStack.removeAll()
    }

    private mutating func parseScripts(base: MathNode, depth: Int) -> MathNode {
      var currentBase: MathNode
      var superscript: MathNode?
      var subscriptNode: MathNode?
      if case .script(let existingBase, let existingSup, let existingSub) = base {
        currentBase = existingBase
        superscript = existingSup
        subscriptNode = existingSub
      } else {
        currentBase = base
      }

      var currentDepth = depth
      var probe = currentBase
      while currentDepth < MathTeXParser.maxDepth, case .script(let innerBase, _, _) = probe {
        currentDepth += 1
        probe = innerBase
      }

      scriptLoop: while index < characters.count {
        skipWhitespace()
        guard index < characters.count else { break scriptLoop }
        let ch = characters[index]
        if ch == "^" || ch == "_" {
          let operatorIndex = index
          let operatorText = String(ch)
          index += 1
          let value: MathNode
          if isMissingScriptArgument() {
            errors.append(
              MathSyntaxError(
                kind: .missingScriptArgument(operator: operatorText),
                range: utf16Range(operatorIndex..<(operatorIndex + 1))))
            value = .sequence([])
          } else {
            value = parseArgument(depth: min(currentDepth + 1, MathTeXParser.maxDepth))
          }
          if ch == "^" {
            if superscript == nil {
              superscript = value
            } else if currentDepth + 1 < MathTeXParser.maxDepth {
              currentBase = .script(
                base: currentBase, superscript: superscript, subscript: subscriptNode)
              currentDepth += 1
              superscript = value
              subscriptNode = nil
            }
          } else {
            if subscriptNode == nil {
              subscriptNode = value
            } else if currentDepth + 1 < MathTeXParser.maxDepth {
              currentBase = .script(
                base: currentBase, superscript: superscript, subscript: subscriptNode)
              currentDepth += 1
              superscript = nil
              subscriptNode = value
            }
          }
        } else {
          break scriptLoop
        }
      }
      return .script(base: currentBase, superscript: superscript, subscript: subscriptNode)
    }

    private mutating func parseArgument(depth: Int) -> MathNode {
      skipWhitespace()
      guard index < characters.count else {
        return .sequence([])
      }
      guard depth < MathTeXParser.maxDepth else {
        index += 1
        return .sequence([])
      }
      if characters[index] == "{" {
        return parseBracedSequence(braceIndex: index, depth: depth)
      }
      return parseAtom(depth: depth + 1)
    }

    private mutating func parseBracedSequence(braceIndex: Int, depth: Int) -> MathNode {
      index += 1
      let result = parseSequence(stopAtBrace: true, stopAtRight: false, depth: depth + 1)
      if !result.isBraceClosed {
        errors.append(
          MathSyntaxError(
            kind: .unclosedBrace, range: utf16Range(braceIndex..<(braceIndex + 1))))
      }
      return result.node
    }

    private mutating func parseAtom(depth: Int) -> MathNode {
      guard index < characters.count else {
        return .sequence([])
      }
      let current = characters[index]
      if current == "{" {
        return parseBracedSequence(braceIndex: index, depth: depth)
      }
      if current == "\\" {
        return parseCommand(depth: depth)
      }
      if current.isNumber {
        return parseNumber()
      }
      if MathTeXParser.asciiOperators.contains(current) {
        index += 1
        return .operatorSymbol(String(current))
      }
      index += 1
      return .symbol(String(current))
    }

    private mutating func parseNumber() -> MathNode {
      let start = index
      var hasDot = false
      while index < characters.count {
        let ch = characters[index]
        if ch.isNumber {
          index += 1
        } else if ch == "." && !hasDot && index + 1 < characters.count
          && characters[index + 1].isNumber
        {
          hasDot = true
          index += 1
        } else {
          break
        }
      }
      return .number(String(characters[start..<index]))
    }

    private mutating func parseCommand(depth: Int) -> MathNode {
      let commandStart = index
      index += 1
      guard index < characters.count else {
        errors.append(
          MathSyntaxError(
            kind: .unknownCommand(name: ""), range: utf16Range(commandStart..<index)))
        return .symbol("\\")
      }
      let name = readCommandName()
      let commandEnd = index
      let commandRange = utf16Range(commandStart..<commandEnd)

      if name == "frac" || name == "dfrac" || name == "tfrac" {
        if isMissingCommandArgument() {
          errors.append(
            MathSyntaxError(kind: .missingArgument(command: name), range: commandRange))
          return .fraction(numerator: .sequence([]), denominator: .sequence([]))
        }
        let numerator = parseArgument(depth: depth + 1)
        if isMissingCommandArgument() {
          errors.append(
            MathSyntaxError(kind: .missingArgument(command: name), range: commandRange))
          return .fraction(numerator: numerator, denominator: .sequence([]))
        }
        let denominator = parseArgument(depth: depth + 1)
        return .fraction(numerator: numerator, denominator: denominator)
      }

      if name == "sqrt" {
        skipWhitespace()
        if index < characters.count && characters[index] == "[" {
          skipBracketGroup()
        }
        if isMissingCommandArgument() {
          errors.append(
            MathSyntaxError(kind: .missingArgument(command: name), range: commandRange))
          return .squareRoot(.sequence([]))
        }
        let radicand = parseArgument(depth: depth + 1)
        return .squareRoot(radicand)
      }

      if name == "text" || name == "mathrm" || name == "operatorname" {
        return .text(parseRawGroup(commandName: name, commandRange: commandRange))
      }

      if name == "left" {
        let openResult = parseDelimiter()
        if !openResult.hasDelimiter {
          errors.append(
            MathSyntaxError(kind: .missingArgument(command: "left"), range: commandRange))
        }
        let openEnd = openResult.hasDelimiter ? openResult.endIndex : commandEnd
        let bodyResult = parseSequence(stopAtBrace: false, stopAtRight: true, depth: depth + 1)
        var closeDelimiter = ""
        if isLookingAtRightCommand() {
          let rightStart = index
          index += 6
          let rightEnd = index
          let closeResult = parseDelimiter()
          if !closeResult.hasDelimiter {
            errors.append(
              MathSyntaxError(
                kind: .missingArgument(command: "right"),
                range: utf16Range(rightStart..<rightEnd)))
          }
          closeDelimiter = closeResult.delimiter
        } else {
          errors.append(
            MathSyntaxError(
              kind: .unmatchedDelimiter("\\left"), range: utf16Range(commandStart..<openEnd)))
        }
        return .delimited(open: openResult.delimiter, close: closeDelimiter, body: bodyResult.node)
      }

      if name == "right" {
        let closeResult = parseDelimiter()
        let closeEnd = closeResult.hasDelimiter ? closeResult.endIndex : commandEnd
        errors.append(
          MathSyntaxError(
            kind: .unmatchedDelimiter("\\right"), range: utf16Range(commandStart..<closeEnd)))
        return closeResult.delimiter.isEmpty ? .sequence([]) : .symbol(closeResult.delimiter)
      }

      if name == "begin" {
        validateBeginEnvironment(commandStart: commandStart, commandRange: commandRange)
        return .symbol("\\begin")
      }

      if name == "end" {
        validateEndEnvironment(commandStart: commandStart, commandRange: commandRange)
        return .symbol("\\end")
      }

      if MathTeXParser.twoArgumentPassthroughCommands.contains(name) {
        validatePeekedArguments(count: 2, commandName: name, commandRange: commandRange)
        return .symbol("\\" + name)
      }

      if let width = MathTeXParser.spaceCommands[name] {
        return .space(width)
      }

      if let greek = MathTeXParser.greekLetters[name] {
        return .symbol(greek)
      }

      if let op = MathTeXParser.mathOperators[name] {
        return .operatorSymbol(op)
      }

      if MathTeXParser.functionNames.contains(name) {
        return .text(name)
      }

      if let literal = MathTeXParser.escapedLiterals[name] {
        return .symbol(literal)
      }

      errors.append(MathSyntaxError(kind: .unknownCommand(name: name), range: commandRange))
      return .symbol("\\" + name)
    }

    private mutating func validateBeginEnvironment(commandStart: Int, commandRange: Range<Int>) {
      switch peekEnvironmentArgument() {
      case .missing:
        errors.append(
          MathSyntaxError(kind: .missingArgument(command: "begin"), range: commandRange))
      case .unclosed:
        break
      case .found(let envName, let closeBraceIndex):
        let fullRange = utf16Range(commandStart..<(closeBraceIndex + 1))
        if envName.allSatisfy(\.isWhitespace) {
          errors.append(
            MathSyntaxError(kind: .missingArgument(command: "begin"), range: fullRange))
        } else {
          environmentStack.append((name: envName, range: fullRange))
        }
      }
    }

    private mutating func validateEndEnvironment(commandStart: Int, commandRange: Range<Int>) {
      switch peekEnvironmentArgument() {
      case .missing:
        errors.append(
          MathSyntaxError(kind: .missingArgument(command: "end"), range: commandRange))
      case .unclosed:
        break
      case .found(let envName, let closeBraceIndex):
        let fullRange = utf16Range(commandStart..<(closeBraceIndex + 1))
        if envName.allSatisfy(\.isWhitespace) {
          errors.append(
            MathSyntaxError(kind: .missingArgument(command: "end"), range: fullRange))
        } else if environmentStack.isEmpty {
          errors.append(
            MathSyntaxError(kind: .unexpectedEndEnvironment(name: envName), range: fullRange))
        } else if environmentStack.last?.name == envName {
          environmentStack.removeLast()
        } else if let matchIndex = environmentStack.lastIndex(where: { $0.name == envName }) {
          for unclosed in environmentStack[(matchIndex + 1)...] {
            errors.append(
              MathSyntaxError(
                kind: .unclosedEnvironment(name: unclosed.name), range: unclosed.range))
          }
          environmentStack.removeSubrange(matchIndex...)
        } else {
          let expected = environmentStack.removeLast()
          errors.append(
            MathSyntaxError(
              kind: .mismatchedEnvironment(expected: expected.name, actual: envName),
              range: fullRange))
        }
      }
    }

    private mutating func matchingCloseBrace(at openBraceIndex: Int) -> Int? {
      if matchingCloseBraces == nil {
        var matches = [Int](repeating: -1, count: characters.count)
        var openStack: [Int] = []
        for position in 0..<characters.count {
          let ch = characters[position]
          if ch == "{" {
            openStack.append(position)
          } else if ch == "}", let openIndex = openStack.popLast() {
            matches[openIndex] = position
          }
        }
        matchingCloseBraces = matches
      }
      guard let matches = matchingCloseBraces, openBraceIndex < matches.count else {
        return nil
      }
      let closeIndex = matches[openBraceIndex]
      return closeIndex >= 0 ? closeIndex : nil
    }

    private mutating func peekEnvironmentArgument() -> PeekedEnvironment {
      var probe = index
      while probe < characters.count && characters[probe].isWhitespace {
        probe += 1
      }
      guard probe < characters.count && characters[probe] == "{" else {
        return .missing
      }
      guard let closeIndex = matchingCloseBrace(at: probe) else {
        return .unclosed
      }
      return .found(
        name: String(characters[(probe + 1)..<closeIndex]), closeBraceIndex: closeIndex)
    }

    private mutating func validatePeekedArguments(
      count: Int, commandName: String, commandRange: Range<Int>
    ) {
      var probe = index
      for _ in 0..<count {
        while probe < characters.count && characters[probe].isWhitespace {
          probe += 1
        }
        guard probe < characters.count else {
          errors.append(
            MathSyntaxError(kind: .missingArgument(command: commandName), range: commandRange))
          return
        }
        let ch = characters[probe]
        if ch == "}" || isLookingAtRightCommand(at: probe) {
          errors.append(
            MathSyntaxError(kind: .missingArgument(command: commandName), range: commandRange))
          return
        }
        if ch == "{" {
          if let closeIndex = matchingCloseBrace(at: probe) {
            probe = closeIndex + 1
          } else {
            probe = characters.count
          }
        } else if ch == "\\" {
          probe += 1
          if probe < characters.count {
            if characters[probe].isLetter {
              while probe < characters.count && characters[probe].isLetter {
                probe += 1
              }
            } else {
              probe += 1
            }
          }
        } else {
          probe += 1
        }
      }
    }

    private mutating func readCommandName() -> String {
      guard index < characters.count else { return "" }
      let first = characters[index]
      if !first.isLetter {
        index += 1
        return String(first)
      }
      let start = index
      while index < characters.count && characters[index].isLetter {
        index += 1
      }
      return String(characters[start..<index])
    }

    private mutating func parseDelimiter() -> (
      delimiter: String, hasDelimiter: Bool, endIndex: Int
    ) {
      skipWhitespace()
      guard index < characters.count else { return ("", false, index) }
      let ch = characters[index]
      if ch == "." {
        index += 1
        return ("", true, index)
      }
      if ch == "\\" {
        index += 1
        let name = readCommandName()
        return (MathTeXParser.delimiterCommands[name] ?? name, true, index)
      }
      index += 1
      return (String(ch), true, index)
    }

    private mutating func parseRawGroup(commandName: String, commandRange: Range<Int>) -> String {
      skipWhitespace()
      guard index < characters.count && characters[index] != "}" else {
        errors.append(
          MathSyntaxError(kind: .missingArgument(command: commandName), range: commandRange))
        return ""
      }
      if characters[index] != "{" {
        let ch = characters[index]
        index += 1
        return String(ch)
      }
      let braceIndex = index
      index += 1
      var braceDepth = 1
      var result = ""
      while index < characters.count && braceDepth > 0 {
        let ch = characters[index]
        index += 1
        if ch == "{" {
          braceDepth += 1
          result.append(ch)
        } else if ch == "}" {
          braceDepth -= 1
          if braceDepth > 0 {
            result.append(ch)
          }
        } else {
          result.append(ch)
        }
      }
      if braceDepth > 0 {
        errors.append(
          MathSyntaxError(
            kind: .unclosedBrace, range: utf16Range(braceIndex..<(braceIndex + 1))))
      }
      return result
    }

    private mutating func skipBracketGroup() {
      guard index < characters.count && characters[index] == "[" else { return }
      let bracketStart = index
      index += 1
      var bracketDepth = 1
      while index < characters.count && bracketDepth > 0 {
        let ch = characters[index]
        index += 1
        if ch == "[" {
          bracketDepth += 1
        } else if ch == "]" {
          bracketDepth -= 1
        }
      }
      if bracketDepth > 0 {
        errors.append(
          MathSyntaxError(
            kind: .unmatchedDelimiter("["),
            range: utf16Range(bracketStart..<(bracketStart + 1))))
      }
    }

    private mutating func isMissingCommandArgument() -> Bool {
      skipWhitespace()
      guard index < characters.count else { return true }
      let ch = characters[index]
      return ch == "}" || isLookingAtRightCommand()
    }

    private mutating func isMissingScriptArgument() -> Bool {
      skipWhitespace()
      guard index < characters.count else { return true }
      let ch = characters[index]
      return ch == "}" || ch == "^" || ch == "_" || isLookingAtRightCommand()
    }

    private mutating func skipWhitespace() {
      while index < characters.count && characters[index].isWhitespace {
        index += 1
      }
    }

    private func utf16Range(_ charRange: Range<Int>) -> Range<Int> {
      utf16Offsets[charRange.lowerBound]..<utf16Offsets[charRange.upperBound]
    }

    private func isLookingAtRightCommand() -> Bool {
      isLookingAtRightCommand(at: index)
    }

    private func isLookingAtRightCommand(at position: Int) -> Bool {
      let pattern: [Character] = ["\\", "r", "i", "g", "h", "t"]
      guard position + pattern.count <= characters.count else { return false }
      let hasMismatch = (0..<pattern.count).contains {
        characters[position + $0] != pattern[$0]
      }
      if hasMismatch {
        return false
      }
      let nextIndex = position + pattern.count
      if nextIndex < characters.count && characters[nextIndex].isLetter {
        return false
      }
      return true
    }
  }

  private static let maxDepth = 64

  private static let twoArgumentPassthroughCommands: Set<String> = [
    "overset", "underset", "binom", "dbinom", "tbinom", "stackrel",
  ]

  private static let greekLetters: [String: String] = [
    "alpha": "α",
    "beta": "β",
    "gamma": "γ",
    "delta": "δ",
    "epsilon": "ϵ",
    "varepsilon": "ε",
    "zeta": "ζ",
    "eta": "η",
    "theta": "θ",
    "vartheta": "ϑ",
    "iota": "ι",
    "kappa": "κ",
    "lambda": "λ",
    "mu": "μ",
    "nu": "ν",
    "xi": "ξ",
    "omicron": "ο",
    "pi": "π",
    "varpi": "ϖ",
    "rho": "ρ",
    "varrho": "ϱ",
    "sigma": "σ",
    "varsigma": "ς",
    "tau": "τ",
    "upsilon": "υ",
    "phi": "ϕ",
    "varphi": "φ",
    "chi": "χ",
    "psi": "ψ",
    "omega": "ω",
    "Gamma": "Γ",
    "Delta": "Δ",
    "Theta": "Θ",
    "Lambda": "Λ",
    "Xi": "Ξ",
    "Pi": "Π",
    "Sigma": "Σ",
    "Upsilon": "Υ",
    "Phi": "Φ",
    "Psi": "Ψ",
    "Omega": "Ω",
  ]

  private static let mathOperators: [String: String] = [
    "sum": "∑",
    "int": "∫",
    "iint": "∬",
    "iiint": "∭",
    "oint": "∮",
    "prod": "∏",
    "coprod": "∐",
    "infty": "∞",
    "pm": "±",
    "mp": "∓",
    "times": "×",
    "cdot": "·",
    "div": "÷",
    "ast": "∗",
    "star": "⋆",
    "circ": "∘",
    "bullet": "•",
    "leq": "≤",
    "le": "≤",
    "geq": "≥",
    "ge": "≥",
    "neq": "≠",
    "ne": "≠",
    "approx": "≈",
    "equiv": "≡",
    "sim": "∼",
    "simeq": "≃",
    "cong": "≅",
    "propto": "∝",
    "ll": "≪",
    "gg": "≫",
    "to": "→",
    "rightarrow": "→",
    "leftarrow": "←",
    "leftrightarrow": "↔",
    "Rightarrow": "⇒",
    "Leftarrow": "⇐",
    "Leftrightarrow": "⇔",
    "mapsto": "↦",
    "implies": "⇒",
    "iff": "⇔",
    "in": "∈",
    "notin": "∉",
    "ni": "∋",
    "subset": "⊂",
    "subseteq": "⊆",
    "supset": "⊃",
    "supseteq": "⊇",
    "cup": "∪",
    "cap": "∩",
    "setminus": "∖",
    "emptyset": "∅",
    "varnothing": "∅",
    "forall": "∀",
    "exists": "∃",
    "nexists": "∄",
    "neg": "¬",
    "lnot": "¬",
    "land": "∧",
    "lor": "∨",
    "partial": "∂",
    "nabla": "∇",
    "dots": "…",
    "ldots": "…",
    "cdots": "⋯",
    "vdots": "⋮",
    "ddots": "⋱",
    "angle": "∠",
    "perp": "⊥",
    "parallel": "∥",
    "triangle": "△",
    "therefore": "∴",
    "because": "∵",
    "hbar": "ℏ",
    "ell": "ℓ",
    "Re": "ℜ",
    "Im": "ℑ",
    "aleph": "ℵ",
    "wp": "℘",
    "prime": "′",
    "deg": "°",
  ]

  private static let functionNames: Set<String> = [
    "sin", "cos", "tan", "cot", "sec", "csc",
    "arcsin", "arccos", "arctan",
    "sinh", "cosh", "tanh",
    "log", "ln", "exp",
    "lim", "limsup", "liminf",
    "sup", "inf", "max", "min",
    "det", "gcd", "arg", "dim", "hom", "ker", "Pr",
  ]

  private static let delimiterCommands: [String: String] = [
    "{": "{",
    "}": "}",
    "|": "‖",
    "langle": "⟨",
    "rangle": "⟩",
    "lfloor": "⌊",
    "rfloor": "⌋",
    "lceil": "⌈",
    "rceil": "⌉",
    "lvert": "|",
    "rvert": "|",
    "lVert": "‖",
    "rVert": "‖",
    "backslash": "\\",
  ]

  private static let spaceCommands: [String: Double] = [
    ",": 0.17,
    ":": 0.22,
    ";": 0.28,
    "!": -0.17,
    " ": 0.28,
    "quad": 1.0,
    "qquad": 2.0,
  ]

  private static let escapedLiterals: [String: String] = [
    "{": "{",
    "}": "}",
    "%": "%",
    "$": "$",
    "&": "&",
    "#": "#",
    "_": "_",
    "|": "‖",
    "\\": "\\",
  ]

  private static let asciiOperators: Set<Character> = [
    "+", "-", "=", "<", ">", "*", "/", "!", ",", ";", ":", "|",
  ]

  public static func parse(_ source: String) -> MathNode {
    parseWithDiagnostics(source).node
  }

  public static func parseWithDiagnostics(_ source: String) -> MathParseResult {
    var parser = ParserState(source: source)
    let result = parser.parseSequence(stopAtBrace: false, stopAtRight: false, depth: 0)
    parser.finalizeDiagnostics()
    return MathParseResult(node: result.node, errors: parser.errors)
  }
}
