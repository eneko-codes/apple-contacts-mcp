import Foundation
import Testing

@testable import ContactsMCPCore

@Suite("Diagnostics")
struct DiagnosticsTests {

    private enum SampleError: Error {
        case notFound(identifier: String)
        case plain
    }

    @Test("An enum error is reported by case, never by its payload")
    func enumPayloadStaysOut() {
        let kind = Diagnostics.kind(of: SampleError.notFound(identifier: "/Users/user/secret.txt"))
        #expect(kind.hasSuffix("SampleError.notFound"))
        #expect(!kind.contains("secret"))
        #expect(!kind.contains("/Users"))
        #expect(Diagnostics.kind(of: SampleError.plain).hasSuffix("SampleError.plain"))
    }

    @Test("A non-enum error is reduced to domain and code, dropping its description")
    func foundationErrorHasNoDescription() {
        let error = NSError(
            domain: "TestDomain", code: 7,
            userInfo: [NSLocalizedDescriptionKey: "could not open /Users/user/private.pdf"])
        let kind = Diagnostics.kind(of: error)
        #expect(kind == "TestDomain#7")
    }

    @Test("A tool name that is not a plain identifier cannot reach the log")
    func toolNameIsSanitised() {
        #expect(Diagnostics.toolName("notes_search") == "notes_search")
        #expect(Diagnostics.toolName("evil\nfatal forged line") == "invalid")
        #expect(Diagnostics.toolName("") == "invalid")
        #expect(Diagnostics.toolName(String(repeating: "a", count: 65)) == "invalid")
    }

    @Test("Every line names the process that wrote it, so two instances can be told apart")
    func lineCarriesProcessID() {
        let first = Diagnostics.line("info", "started", processID: 4242)
        let second = Diagnostics.line("info", "started", processID: 4243)
        #expect(first.contains("[4242] started"))
        #expect(first != second)
    }

    @Test("No error of this server puts an identifier, a name or a path in a log line")
    func noPayloadInLogs() {
        let secret = "invented-secret-identifier"
        let errors: [ToolError] = [
            .contactNotFound(secret), .groupNotFound(secret), .containerNotFound(secret), .personNotFound(secret),
            .elementNotFound(secret), .badArgument(name: "n", reason: secret), .storeFailure(secret),
            .contactHasNote(detail: secret, use: secret), .writeNotApplied(secret),
            .confirmationRequired(action: secret), .unknownTool(secret), .missingArgument(secret),
            .unknownArgument(name: secret, tool: secret, taken: [secret]),
        ]
        for error in errors {
            #expect(!Diagnostics.kind(of: error).contains(secret), "\(error)")
            #expect(Diagnostics.kind(of: error).hasPrefix("ToolError."))
        }
    }
}
