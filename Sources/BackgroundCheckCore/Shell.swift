import Foundation

public struct ShellError: Error { public let message: String }

enum Shell {
    /// Runs a tool and returns its combined output. Throws if it cannot start or runs too long,
    /// so the caller can keep its previous state instead of treating silence as "nothing there".
    @discardableResult
    static func run(_ tool: String, _ arguments: [String], timeout: TimeInterval = 20) throws -> (status: Int32, output: String) {
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.standardOutput = pipe
        process.standardError = pipe
        do { try process.run() } catch { throw ShellError(message: "\(tool): \(error.localizedDescription)") }
        let timer = DispatchWorkItem { if process.isRunning { process.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: timer)
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        timer.cancel()
        if process.terminationReason == .uncaughtSignal { throw ShellError(message: "\(tool): timed out") }
        return (process.terminationStatus, String(decoding: data, as: UTF8.self))
    }
}
