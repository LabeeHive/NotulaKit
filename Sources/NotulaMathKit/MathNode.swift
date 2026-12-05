public indirect enum MathNode: Hashable, Sendable {
  case symbol(String)
  case number(String)
  case operatorSymbol(String)
  case text(String)
  case space(Double)
  case sequence([MathNode])
  case fraction(numerator: MathNode, denominator: MathNode)
  case squareRoot(MathNode)
  case script(base: MathNode, superscript: MathNode?, subscript: MathNode?)
  case delimited(open: String, close: String, body: MathNode)
}
