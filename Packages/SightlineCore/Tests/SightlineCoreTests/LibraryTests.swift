import SightlineCore
import XCTest

final class LibraryTests: XCTestCase {
    private var library: Library!

    override func setUp() {
        library = Library(directory: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: library.directory)
    }

    func testSavesListsNewestFirstAndDeletes() throws {
        let old = Script(text: "# Old one\nHello", created: Date(timeIntervalSince1970: 1))
        let new = Script(text: "New one", created: Date(timeIntervalSince1970: 2))
        try library.save(old)
        try library.save(new)
        XCTAssertEqual(library.scripts().map(\.title), ["New one", "Old one"])
        try library.delete(new)
        XCTAssertEqual(library.scripts(), [old])
    }

    func testANameReplacesTheFirstLineUntilItIsCleared() throws {
        var script = Script(text: "# Hook\nHello")
        script.rename("  Pricing video ")
        try library.save(script)
        XCTAssertEqual(library.scripts().map(\.title), ["Pricing video"])
        script.rename(" ")
        XCTAssertEqual(script.title, "Hook")
    }

    func testAnUnreadableFileIsSkippedAndKept() throws {
        try library.save(Script(text: "Good"))
        let bad = library.scriptsDirectory.appending(path: "bad.json")
        try Data("{".utf8).write(to: bad)
        XCTAssertEqual(library.scripts().map(\.text), ["Good"])
        XCTAssertTrue(FileManager.default.fileExists(atPath: bad.path))
    }

    func testImportsScriptsFromTheFirstVersionOnceInOrder() throws {
        try FileManager.default.createDirectory(at: library.directory, withIntermediateDirectories: true)
        let old = """
            [{"id":"6F0F5C3E-0B1B-4C58-9C5B-0E6E7B6F0001","text":"First"},
             {"id":"6F0F5C3E-0B1B-4C58-9C5B-0E6E7B6F0002","text":"Second"}]
            """
        try Data(old.utf8).write(to: library.directory.appending(path: "scripts.json"))
        try library.importOldScripts()
        XCTAssertEqual(library.scripts().map(\.text), ["First", "Second"])
        try library.delete(library.scripts()[0])
        try library.importOldScripts()
        XCTAssertEqual(library.scripts().map(\.text), ["Second"])
    }
}
