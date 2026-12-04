/// Applies only fields changed from the snapshot taken when an editor opened.
public struct EditChanges<Record: AnyObject, Fields> {
    private let record: Record
    private let original: Fields
    private let draft: Fields
    public private(set) var hasChanges = false

    public init(_ record: Record, original: Fields, draft: Fields) {
        self.record = record
        self.original = original
        self.draft = draft
    }

    public mutating func apply<Value: Equatable>(
        _ field: KeyPath<Fields, Value>, to destination: ReferenceWritableKeyPath<Record, Value>
    ) {
        let value = draft[keyPath: field]
        guard value != original[keyPath: field], value != record[keyPath: destination] else { return }
        record[keyPath: destination] = value
        hasChanges = true
    }

    public mutating func apply<Value: Equatable>(
        _ field: KeyPath<Fields, Value>, update: (Value) -> Void
    ) {
        let value = draft[keyPath: field]
        guard value != original[keyPath: field] else { return }
        update(value)
        hasChanges = true
    }
}
