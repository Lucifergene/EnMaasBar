import Foundation

enum DevKeyArgumentError: Error, Equatable {
    case missingPath
}

enum DevKeyArgument {
    static let flag = "--dev-key"

    static func parse(_ arguments: [String]) throws -> URL? {
        guard let index = arguments.firstIndex(of: flag) else {
            return nil
        }
        guard index + 1 < arguments.count else {
            throw DevKeyArgumentError.missingPath
        }
        return URL(fileURLWithPath: arguments[index + 1])
    }
}
