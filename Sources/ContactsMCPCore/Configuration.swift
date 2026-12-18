import Foundation

public enum Configuration {

    public static let contactLimitRange = 1...50
    public static let defaultContactLimit = 15

    public static let containerLimitRange = 1...200
    public static let defaultContainerLimit = 50

    public static let groupLimitRange = 1...200
    public static let defaultGroupLimit = 50

    public static let historyLimitRange = 1...50
    public static let defaultHistoryLimit = 15

    public static let offsetRange = 0...10_000_000

    public static let maxCharactersRange = 1...(ToolStandard.longestResult / 2)
    public static let defaultMaxCharacters = ToolStandard.usualPage

    public static let exportedContactsRange = 1...50
    public static let importedContactsLimit = 100
    public static let vCardCharactersLimit = 2_000_000

    public static let imageFileBytesLimit = 30_000_000

    public static let rowFieldWidth = 80

    public static let callTimeout = Duration.seconds(120)

    public static let eventTimeout = Duration.seconds(30)

    public static let deletedRecordCharacters = ToolStandard.longestResult - 2_000

    public static let storeFailureWidth = 500

    public static let groupsListed = 50

    public static let noticeItemsListed = 5

    public static let transactionAuthorWidth = 80
}
