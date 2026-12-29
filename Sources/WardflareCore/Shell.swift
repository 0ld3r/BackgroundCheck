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
        let output = Output(), ended = DispatchSemaphore(value: 0), exited = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in exited.signal() }
        do { try process.run() } catch { throw ShellError(message: "\(tool): \(error.localizedDescription)") }
        // Something the tool started can keep the pipe open long after the tool is gone. Reading only when there is
        // something to read means that nothing is left waiting for it.
        let file = pipe.fileHandleForReading.fileDescriptor
        let reader = DispatchSource.makeReadSource(fileDescriptor: file, queue: DispatchQueue(label: "output"))
        reader.setEventHandler {
            var buffer = [UInt8](repeating: 0, count: 65_536)
            let count = read(file, &buffer, buffer.count)
            if count > 0 { output.data.append(contentsOf: buffer[..<count]) } else { reader.cancel(); ended.signal() }
        }
        // The pipe closes when nothing refers to it, which must not happen while it is being read.
        reader.setCancelHandler { withExtendedLifetime(pipe) {} }
        reader.resume()
        let deadline = DispatchTime.now() + timeout
        guard ended.wait(timeout: deadline) == .success, exited.wait(timeout: deadline) == .success else {
            reader.cancel()
            process.terminate()
            DispatchQueue.global().asyncAfter(deadline: .now() + 2) {
                if process.isRunning { kill(process.processIdentifier, SIGKILL) }
            }
            throw ShellError(message: "\(tool): timed out")
        }
        if process.terminationReason == .uncaughtSignal { throw ShellError(message: "\(tool): stopped by a signal") }
        return (process.terminationStatus, String(decoding: output.data, as: UTF8.self))
    }

    /// Written before the semaphore is signalled and read after it.
    private final class Output: @unchecked Sendable { var data = Data() }
}
