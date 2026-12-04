import Foundation

public struct CommandResult: Sendable {
    public let exitCode: Int32
    public let stdout: Data
    public let stderr: Data

    public var stdoutText: String { String(data: stdout, encoding: .utf8) ?? "" }
    public var stderrText: String { String(data: stderr, encoding: .utf8) ?? "" }
    public var ok: Bool { exitCode == 0 }
}

/// One-shot process execution with captured stdout/stderr and a hard timeout.
public enum CommandRunner {
    @discardableResult
    public static func run(
        _ executable: String,
        _ arguments: [String],
        stdin: Data? = nil,
        environment: [String: String]? = nil,
        timeout: TimeInterval = 120
    ) -> CommandResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        if let environment {
            process.environment = environment
        }

        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe

        var inPipe: Pipe?
        if let stdin {
            let pipe = Pipe()
            process.standardInput = pipe
            inPipe = pipe
        } else {
            process.standardInput = FileHandle.nullDevice
        }

        var outData = Data()
        var errData = Data()
        outPipe.fileHandleForReading.readabilityHandler = { handle in
            outData.append(handle.availableData)
        }
        errPipe.fileHandleForReading.readabilityHandler = { handle in
            errData.append(handle.availableData)
        }

        do {
            try process.run()
        } catch {
            return CommandResult(exitCode: -1, stdout: Data(), stderr: Data(error.localizedDescription.utf8))
        }

        if let stdin, let inPipe {
            inPipe.fileHandleForWriting.write(stdin)
            inPipe.fileHandleForWriting.closeFile()
        }

        let deadline = DispatchTime.now() + timeout
        var timedOut = false
        DispatchQueue.global().async {
            let wait = DispatchTime.now() + timeout
            // Poll so we can enforce the timeout ourselves.
            while process.isRunning && DispatchTime.now() < wait {
                usleep(20_000)
            }
            if process.isRunning {
                timedOut = true
                process.terminate()
            }
            _ = deadline
        }
        process.waitUntilExit()

        outPipe.fileHandleForReading.readabilityHandler = nil
        errPipe.fileHandleForReading.readabilityHandler = nil
        // Drain whatever is left in the pipes.
        outData.append(outPipe.fileHandleForReading.readDataToEndOfFile())
        errData.append(errPipe.fileHandleForReading.readDataToEndOfFile())

        if timedOut {
            return CommandResult(exitCode: -2, stdout: outData, stderr: errData)
        }
        return CommandResult(exitCode: process.terminationStatus, stdout: outData, stderr: errData)
    }
}