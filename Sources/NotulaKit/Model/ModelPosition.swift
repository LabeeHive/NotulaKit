public struct ModelPosition: Equatable, Hashable, Sendable {
  public var id: Int
  public var offset: Int
  public var association: Int

  public init(id: Int, offset: Int, association: Int = 1) {
    self.id = id
    self.offset = offset
    self.association = association
  }
}
