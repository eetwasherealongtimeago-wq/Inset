import Foundation
import os

/// Local diagnostics only. Nothing is ever sent anywhere.
enum Log {
    private static let logger = Logger(subsystem: "app.inset.Inset", category: "app")
    static var verbose = ProcessInfo.processInfo.environment["INSET_LOG"] != nil

    static func info(_ message: @autoclosure () -> String) {
        let m = message()
        logger.info("\(m, privacy: .public)")
        if verbose { FileHandle.standardError.write(Data("[Inset] \(m)\n".utf8)) }
    }

    static func debug(_ message: @autoclosure () -> String) {
        guard verbose else { return }
        let m = message()
        logger.debug("\(m, privacy: .public)")
        FileHandle.standardError.write(Data("[Inset] \(m)\n".utf8))
    }
}
