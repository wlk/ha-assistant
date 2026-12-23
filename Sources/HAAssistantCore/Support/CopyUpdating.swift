/// Value types that are changed by making an updated copy, never in place.
public protocol CopyUpdating {}

extension CopyUpdating {
    public func setting<Value>(_ keyPath: WritableKeyPath<Self, Value>, to value: Value) -> Self {
        var copy = self
        copy[keyPath: keyPath] = value
        return copy
    }
}
