import Foundation
import os

/// Thin wrapper over `os.Logger` that writes every message as public, so device logs stay readable.
package struct AppLogger: Sendable {
    private let logger: Logger

    package init(subsystem: String = appSubsystem, category: String) {
        logger = Logger(subsystem: subsystem, category: category)
    }

    package func notice(_ message: @autoclosure () -> String) {
        let message = message()
        logger.notice("\(message, privacy: .public)")
    }

    package func error(_ message: @autoclosure () -> String) {
        let message = message()
        logger.error("\(message, privacy: .public)")
    }

    package func debug(_ message: @autoclosure () -> String) {
        let message = message()
        logger.debug("\(message, privacy: .public)")
    }
}
