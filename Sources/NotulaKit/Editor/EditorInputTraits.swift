public struct EditorInputTraits: Equatable, Sendable {
  public static let `default` = EditorInputTraits()

  public var spellChecking: EditorTextInputTrait
  public var grammarChecking: EditorTextInputTrait
  public var autocorrection: EditorTextInputTrait
  public var smartQuotes: EditorTextInputTrait
  public var smartDashes: EditorTextInputTrait
  public var smartInsertDelete: EditorTextInputTrait
  public var textReplacement: EditorTextInputTrait
  public var inlinePrediction: EditorTextInputTrait

  public init(
    spellChecking: EditorTextInputTrait = .automatic,
    grammarChecking: EditorTextInputTrait = .automatic,
    autocorrection: EditorTextInputTrait = .automatic,
    smartQuotes: EditorTextInputTrait = .disabled,
    smartDashes: EditorTextInputTrait = .disabled,
    smartInsertDelete: EditorTextInputTrait = .disabled,
    textReplacement: EditorTextInputTrait = .disabled,
    inlinePrediction: EditorTextInputTrait = .disabled
  ) {
    self.spellChecking = spellChecking
    self.grammarChecking = grammarChecking
    self.autocorrection = autocorrection
    self.smartQuotes = smartQuotes
    self.smartDashes = smartDashes
    self.smartInsertDelete = smartInsertDelete
    self.textReplacement = textReplacement
    self.inlinePrediction = inlinePrediction
  }
}
