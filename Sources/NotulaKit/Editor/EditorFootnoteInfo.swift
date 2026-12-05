public struct EditorFootnoteInfo: Equatable, Hashable, Sendable {
  public let identifier: String
  public let reference: FootnoteReference
  public let referencePosition: TextPosition
  public let referenceParagraphID: Int
  public let referenceRange: Range<Int>
  public let definitionParagraphRange: ClosedRange<Int>?
  public let definitionParagraphID: Int?
  public let definitionBody: [String]
  public let isDefined: Bool
  public let isDuplicateDefinition: Bool
  public let duplicateDefinitionRanges: [ClosedRange<Int>]
  public let allReferencePositions: [TextPosition]
  public let allReferenceParagraphIDs: [Int]
  public let revision: Int

  public init(
    identifier: String,
    reference: FootnoteReference,
    referencePosition: TextPosition,
    referenceParagraphID: Int,
    referenceRange: Range<Int>,
    definitionParagraphRange: ClosedRange<Int>?,
    definitionParagraphID: Int?,
    definitionBody: [String],
    isDefined: Bool,
    isDuplicateDefinition: Bool,
    duplicateDefinitionRanges: [ClosedRange<Int>],
    allReferencePositions: [TextPosition],
    allReferenceParagraphIDs: [Int],
    revision: Int
  ) {
    self.identifier = identifier
    self.reference = reference
    self.referencePosition = referencePosition
    self.referenceParagraphID = referenceParagraphID
    self.referenceRange = referenceRange
    self.definitionParagraphRange = definitionParagraphRange
    self.definitionParagraphID = definitionParagraphID
    self.definitionBody = definitionBody
    self.isDefined = isDefined
    self.isDuplicateDefinition = isDuplicateDefinition
    self.duplicateDefinitionRanges = duplicateDefinitionRanges
    self.allReferencePositions = allReferencePositions
    self.allReferenceParagraphIDs = allReferenceParagraphIDs
    self.revision = revision
  }
}
