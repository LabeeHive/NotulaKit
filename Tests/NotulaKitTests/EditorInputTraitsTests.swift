import Testing

@testable import NotulaKit

struct EditorInputTraitsTests {
  @Test func default_Values_MatchExistingEditorDefaults() {
    // Arrange
    let defaults = EditorInputTraits.default

    // Act
    let initialized = EditorInputTraits()

    // Assert
    #expect(defaults == initialized)
    #expect(defaults.spellChecking == .automatic)
    #expect(defaults.grammarChecking == .automatic)
    #expect(defaults.autocorrection == .automatic)
    #expect(defaults.smartQuotes == .disabled)
    #expect(defaults.smartDashes == .disabled)
    #expect(defaults.smartInsertDelete == .disabled)
    #expect(defaults.textReplacement == .disabled)
    #expect(defaults.inlinePrediction == .disabled)
  }

  @Test func init_CustomValues_PreservesEveryTraitAndEquatable() {
    // Arrange
    let first = EditorInputTraits(
      spellChecking: .disabled,
      grammarChecking: .enabled,
      autocorrection: .enabled,
      smartQuotes: .enabled,
      smartDashes: .automatic,
      smartInsertDelete: .enabled,
      textReplacement: .enabled,
      inlinePrediction: .enabled
    )
    let second = EditorInputTraits(
      spellChecking: .disabled,
      grammarChecking: .enabled,
      autocorrection: .enabled,
      smartQuotes: .enabled,
      smartDashes: .automatic,
      smartInsertDelete: .enabled,
      textReplacement: .enabled,
      inlinePrediction: .enabled
    )

    // Act
    var mutated = second
    mutated.inlinePrediction = .disabled

    // Assert
    #expect(first == second)
    #expect(first != mutated)
    #expect(first.spellChecking == .disabled)
    #expect(first.grammarChecking == .enabled)
    #expect(first.autocorrection == .enabled)
    #expect(first.smartQuotes == .enabled)
    #expect(first.smartDashes == .automatic)
    #expect(first.smartInsertDelete == .enabled)
    #expect(first.textReplacement == .enabled)
    #expect(first.inlinePrediction == .enabled)
  }

  @Test func sendable_TraitValues_UsableAcrossConcurrencyBoundary() {
    // Arrange
    let traits = EditorInputTraits(spellChecking: .enabled, smartQuotes: .enabled)
    let traitSet: Set<EditorTextInputTrait> = [.automatic, .enabled, .disabled]

    // Act
    let roundTripped = verifySendable(traits)

    // Assert
    #expect(roundTripped == traits)
    #expect(traitSet.count == 3)
  }

  private func verifySendable<T: Sendable>(_ value: T) -> T {
    value
  }
}
