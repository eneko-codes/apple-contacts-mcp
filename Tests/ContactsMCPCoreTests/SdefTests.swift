import Foundation
import Testing

@testable import ContactsMCPCore

@Suite("The dictionary of the installed Contacts", .enabled(if: SdefModel.locate() != nil, "Contacts is not installed here"))
struct SdefTests {

    private static let model: SdefModel? = {
        guard let url = SdefModel.locate() else { return nil }
        return try? SdefModel.load(url)
    }()

    private func dictionary() throws -> SdefModel {
        try #require(Self.model, "the scripting dictionary of Contacts could not be read")
    }

    @Test("Every class this server names has the four-character code the dictionary gives it")
    func classCodes() throws {
        let sdef = try dictionary()
        for (name, code) in ContactsTerms.classes {
            #expect(sdef.classes[name]?.code == code.description, "class \(name)")
        }
    }

    @Test("Every command is in the dictionary with its event class, event id and each parameter's code")
    func commands() throws {
        let sdef = try dictionary()
        for command in ContactsTerms.Commands.all {
            let code = command.eventClass.description + command.eventID.description
            if command.name == "get" || command.name == "set" {
                #expect(["coregetd", "coresetd"].contains(code))
                continue
            }
            let found = try #require(
                sdef.commands.first { $0.name == command.name && $0.code == code }, "no command \(command.name) \(code)")
            for (name, parameterCode) in command.parameters {
                #expect(
                    found.parameters.contains { $0.name == name && $0.code == parameterCode.description },
                    "command \(command.name) parameter \(name)")
            }
        }
    }

    @Test("Every element this server reaches through a container is an element of that container")
    func elements() throws {
        let sdef = try dictionary()
        for (owner, element) in ContactsTerms.elementTerms {
            #expect(sdef.holdsElement(element, in: owner), "\(owner) has no element \(element)")
        }
    }

    private func kind(_ term: PropertyTerm, matches found: SdefProperty) -> Bool {
        switch term.kind {
        case .text: return found.types.contains("text") && !found.isList
        case .boolean: return found.types == ["boolean"] && !found.isList
        case .date: return found.types.contains("date") && !found.isList
        case .picture: return found.types.contains("TIFF picture")
        case .oneOf: return found.types.contains("instant message service type")
        case .textOrDate: return found.types.contains("text") && found.types.contains("date")
        }
    }

    @Test("Every property the store reads or sets by code is on its class with the code, the type and the access of the dictionary")
    func propertyTerms() throws {
        let sdef = try dictionary()
        for term in ContactsTerms.propertyTerms {
            guard let found = sdef.property(term.name, of: term.owner) else {
                Issue.record("\(term.owner) has no property \(term.name)")
                continue
            }
            #expect(found.code == term.code.description, "\(term.owner).\(term.name): code")
            #expect(!found.readOnly == term.writable, "\(term.owner).\(term.name): writable")
            #expect(kind(term, matches: found), "\(term.owner).\(term.name): type \(found.types)")
            #expect(!found.hidden, "\(term.owner).\(term.name) is hidden")
        }
    }

    @Test("The instant message services are the enumerators of the dictionary, each with its code")
    func instantMessageServices() throws {
        let sdef = try dictionary()
        let enumeration = try #require(sdef.enumerations["instant message service type"])
        #expect(enumeration.cases.map { $0.name }.sorted() == ContactsTerms.instantMessageServices.map(\.name).sorted())
        for (name, code) in ContactsTerms.instantMessageServices {
            #expect(enumeration.cases.contains { $0.name == name && $0.code == code.description }, Comment(rawValue: name))
        }
        #expect(instantMessageServiceTypes == ContactsTerms.instantMessageServices.map(\.name))
    }

    @Test("Every non-hidden property of the dictionary's classes is exposed by a tool, or named here as left out")
    func nothingIsLeftOut() throws {
        let sdef = try dictionary()
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let resultSources = try ["ContactModel.swift", "Format.swift", "Dispatch.swift"].map {
            try String(contentsOf: root.appending(path: "Sources/ContactsMCPCore/\($0)"), encoding: .utf8)
        }
        let text = (ToolCatalog.all().map { tool -> String in
            let arguments = (tool.inputSchema.objectValue?["properties"]?.objectValue ?? [:]).keys.joined(separator: " ")
            return (tool.description ?? "") + " " + arguments
        } + resultSources).joined(separator: "\n")
        let leftOut: Set = [
            "application.name", "application.frontmost", "application.version", "application.my card",
            "application.selection", "application.default country code", "entry.modification date",
            "entry.creation date", "entry.selected",
        ]
        var missing: [String] = []
        for owner in ["application", "person", "group", "phone", "email", "url", "address", "instant message", "social profile", "related name", "custom date"] {
            for declaring in sdef.chain(of: owner) {
                for property in declaring.properties where !property.hidden {
                    let label = "\(declaring.name).\(property.name)"
                    let word = property.name.replacingOccurrences(of: " ", with: "_")
                    if !leftOut.contains(label) && !text.contains(word) { missing.append(label) }
                }
            }
        }
        #expect(missing.isEmpty, "properties of the dictionary that no tool exposes: \(missing)")
    }

    @Test("The commands this server leaves out are known, and none has a tool")
    func commandsLeftOut() throws {
        let sdef = try dictionary()
        let used = Set(ContactsTerms.Commands.all.map(\.name))
        let rollover: Set = ["action property", "action title", "perform action", "should enable action"]
        let leftOut = Set(sdef.commands.map(\.name)).subtracting(used).subtracting(rollover)
        #expect(leftOut == ["open", "close", "print", "count", "duplicate", "exists", "move"])
        #expect(!ToolCatalog.all().contains { $0.name.contains("duplicate") })
    }
}
