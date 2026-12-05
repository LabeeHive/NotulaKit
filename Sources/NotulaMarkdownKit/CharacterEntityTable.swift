enum CharacterEntityTable {
  private static let named: [String: [UInt16]] = [
    "amp": [0x0026],
    "lt": [0x003C],
    "gt": [0x003E],
    "quot": [0x0022],
    "apos": [0x0027],
    "nbsp": [0x00A0],
    "copy": [0x00A9],
    "reg": [0x00AE],
    "trade": [0x2122],
    "mdash": [0x2014],
    "ndash": [0x2013],
    "hellip": [0x2026],
    "lsquo": [0x2018],
    "rsquo": [0x2019],
    "ldquo": [0x201C],
    "rdquo": [0x201D],
    "laquo": [0x00AB],
    "raquo": [0x00BB],
    "bull": [0x2022],
    "middot": [0x00B7],
    "times": [0x00D7],
    "divide": [0x00F7],
    "plusmn": [0x00B1],
    "deg": [0x00B0],
    "sect": [0x00A7],
    "para": [0x00B6],
    "euro": [0x20AC],
    "pound": [0x00A3],
    "yen": [0x00A5],
    "cent": [0x00A2],
    "larr": [0x2190],
    "rarr": [0x2192],
    "uarr": [0x2191],
    "darr": [0x2193],
    "harr": [0x2194],
    "lArr": [0x21D0],
    "rArr": [0x21D2],
    "uArr": [0x21D1],
    "dArr": [0x21D3],
    "hArr": [0x21D4],
    "AElig": [0x00C6],
    "aelig": [0x00E6],
    "Dcaron": [0x010E],
    "Auml": [0x00C4],
    "Ouml": [0x00D6],
    "Uuml": [0x00DC],
    "auml": [0x00E4],
    "ouml": [0x00F6],
    "uuml": [0x00FC],
    "szlig": [0x00DF],
    "aacute": [0x00E1],
    "agrave": [0x00E0],
    "acirc": [0x00E2],
    "eacute": [0x00E9],
    "egrave": [0x00E8],
    "ecirc": [0x00EA],
    "iacute": [0x00ED],
    "oacute": [0x00F3],
    "uacute": [0x00FA],
    "ccedil": [0x00E7],
    "ntilde": [0x00F1],
    "Aacute": [0x00C1],
    "Eacute": [0x00C9],
    "Ccedil": [0x00C7],
    "Ntilde": [0x00D1],
    "frac12": [0x00BD],
    "frac14": [0x00BC],
    "frac34": [0x00BE],
    "HilbertSpace": [0x210B],
    "DifferentialD": [0x2146],
    "ClockwiseContourIntegral": [0x2232],
    "ngE": [0x2267, 0x0338],
    "iexcl": [0x00A1],
    "iquest": [0x00BF],
    "brvbar": [0x00A6],
    "not": [0x00AC],
    "shy": [0x00AD],
    "macr": [0x00AF],
    "sup1": [0x00B9],
    "sup2": [0x00B2],
    "sup3": [0x00B3],
    "micro": [0x00B5],
    "ordf": [0x00AA],
    "ordm": [0x00BA],
    "ensp": [0x2002],
    "emsp": [0x2003],
    "thinsp": [0x2009],
    "zwnj": [0x200C],
    "zwj": [0x200D],
    "dagger": [0x2020],
    "Dagger": [0x2021],
    "permil": [0x2030],
    "prime": [0x2032],
    "Prime": [0x2033],
    "lsaquo": [0x2039],
    "rsaquo": [0x203A],
    "minus": [0x2212],
    "le": [0x2264],
    "ge": [0x2265],
    "ne": [0x2260],
    "asymp": [0x2248],
    "equiv": [0x2261],
    "infin": [0x221E],
    "sum": [0x2211],
    "prod": [0x220F],
    "radic": [0x221A],
    "int": [0x222B],
    "part": [0x2202],
    "nabla": [0x2207],
    "empty": [0x2205],
    "isin": [0x2208],
    "notin": [0x2209],
    "sub": [0x2282],
    "sup": [0x2283],
    "cap": [0x2229],
    "cup": [0x222A],
    "and": [0x2227],
    "or": [0x2228],
    "forall": [0x2200],
    "exist": [0x2203],
    "there4": [0x2234],
    "alpha": [0x03B1],
    "beta": [0x03B2],
    "gamma": [0x03B3],
    "delta": [0x03B4],
    "epsilon": [0x03B5],
    "theta": [0x03B8],
    "lambda": [0x03BB],
    "mu": [0x03BC],
    "pi": [0x03C0],
    "sigma": [0x03C3],
    "tau": [0x03C4],
    "phi": [0x03C6],
    "omega": [0x03C9],
    "Gamma": [0x0393],
    "Delta": [0x0394],
    "Theta": [0x0398],
    "Lambda": [0x039B],
    "Pi": [0x03A0],
    "Sigma": [0x03A3],
    "Phi": [0x03A6],
    "Omega": [0x03A9],
    "spades": [0x2660],
    "clubs": [0x2663],
    "hearts": [0x2665],
    "diams": [0x2666],
    "loz": [0x25CA],
    "num": [0x0023],
    "dollar": [0x0024],
    "percnt": [0x0025],
    "ast": [0x002A],
    "commat": [0x0040],
    "lsqb": [0x005B],
    "bsol": [0x005C],
    "rsqb": [0x005D],
    "lowbar": [0x005F],
    "grave": [0x0060],
    "lcub": [0x007B],
    "verbar": [0x007C],
    "rcub": [0x007D],
    "tilde": [0x02DC],
  ]

  static func decode(_ source: [UInt16], from start: Int) -> (units: [UInt16], end: Int)? {
    let count = source.count
    guard start + 3 < count, source[start] == 0x26 else { return nil }
    let next = start + 1
    if source[next] == 0x23 {
      return decodeNumeric(source, from: next + 1)
    }
    guard isASCIILetter(source[next]) else { return nil }
    var cursor = next + 1
    while cursor < count, cursor - next < 32, CharacterClass.isAlphanumeric(source[cursor]) {
      cursor += 1
    }
    guard cursor - next >= 2, cursor < count, source[cursor] == 0x3B else { return nil }
    let name = String(decoding: source[next..<cursor], as: UTF16.self)
    guard let units = named[name] else { return nil }
    return (units, cursor + 1)
  }

  private static func decodeNumeric(
    _ source: [UInt16], from start: Int
  ) -> (units: [UInt16], end: Int)? {
    let count = source.count
    guard start < count else { return nil }
    if source[start] == 0x78 || source[start] == 0x58 {
      var cursor = start + 1
      let digitsStart = cursor
      var value: UInt32 = 0
      while cursor < count, cursor - digitsStart < 6, let digit = hexDigitValue(source[cursor]) {
        value = (value << 4) | digit
        cursor += 1
      }
      guard cursor > digitsStart, cursor < count, source[cursor] == 0x3B else { return nil }
      return (utf16Units(for: value), cursor + 1)
    }
    var cursor = start
    var value: UInt32 = 0
    while cursor < count, cursor - start < 7, CharacterClass.isDigit(source[cursor]) {
      value = value * 10 + UInt32(source[cursor] - 0x30)
      cursor += 1
    }
    guard cursor > start, cursor < count, source[cursor] == 0x3B else { return nil }
    return (utf16Units(for: value), cursor + 1)
  }

  private static func utf16Units(for codePoint: UInt32) -> [UInt16] {
    guard codePoint != 0, let scalar = Unicode.Scalar(codePoint) else {
      return [0xFFFD]
    }
    return Array(scalar.utf16)
  }

  private static func isASCIILetter(_ unit: UInt16) -> Bool {
    (0x41...0x5A).contains(unit) || (0x61...0x7A).contains(unit)
  }

  private static func hexDigitValue(_ unit: UInt16) -> UInt32? {
    switch unit {
    case 0x30...0x39:
      UInt32(unit - 0x30)
    case 0x41...0x46:
      UInt32(unit - 0x41 + 10)
    case 0x61...0x66:
      UInt32(unit - 0x61 + 10)
    default:
      nil
    }
  }
}
