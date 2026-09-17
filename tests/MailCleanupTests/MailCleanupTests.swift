import XCTest
@testable import MailCleanupCore

final class ParseCountsTests: XCTestCase {
    func testReadsAllThree() {
        let text = """
        Rules: would erase 3 messages
        Junk: none found
        Trash: would erase 12 messages
        """
        XCTAssertEqual(Report.parseCounts(text), Counts(rules: 3, junk: 0, trash: 12))
    }

    func testIgnoresDetailLines() {
        let text = """
          Work/Inbox: 99
        Junk: would erase 1 messages
        """
        XCTAssertEqual(Report.parseCounts(text), Counts(rules: 0, junk: 1, trash: 0))
    }
}

final class ParseDetailsTests: XCTestCase {
    func testSectionsAndAccounts() {
        let text = """
        Rules: would erase 3 messages
          Work/Inbox: 3
        Junk: none found
        Trash: would erase 12 messages
          Work/Trash: 10
          Home/Deleted Messages: 2
        """
        XCTAssertEqual(Report.parseDetails(text), [
            Detail(section: "Rules", account: "Work", mailbox: "Inbox", count: 3),
            Detail(section: "Trash", account: "Work", mailbox: "Trash", count: 10),
            Detail(section: "Trash", account: "Home", mailbox: "Deleted Messages", count: 2),
        ])
    }

    func testEmptyWhenNothingWouldErase() {
        XCTAssertEqual(Report.parseDetails("Junk: none found\n"), [])
    }
}

final class RulesFileTests: XCTestCase {
    var store: RulesStore!
    var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("mail-cleanup-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        store = RulesStore(url: dir.appendingPathComponent("rules.txt"))
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
    }

    func testLoadSkipsCommentsBlanksAndJunk() throws {
        try Data("# c\n\nfrom:a@b.c\nbogus line\nsubject:Hi there\n".utf8).write(to: store.url, options: .atomic)
        XCTAssertEqual(store.load(), ["from:a@b.c", "subject:Hi there"])
    }

    func testLoadMissingFile() {
        XCTAssertEqual(store.load(), [])
    }

    func testAddCreatesFileWithHeader() {
        store.add(kind: "from", text: "x@y.z")
        let body = (try? String(contentsOf: store.url)) ?? ""
        XCTAssertTrue(body.hasPrefix("#"))
        XCTAssertTrue(body.hasSuffix("from:x@y.z\n"))
        XCTAssertEqual(store.load(), ["from:x@y.z"])
    }

    func testAddAppendsNewlineWhenMissing() throws {
        try Data("from:a@b.c".utf8).write(to: store.url, options: .atomic)
        store.add(kind: "subject", text: "News")
        XCTAssertEqual(store.load(), ["from:a@b.c", "subject:News"])
    }

    func testRemoveOnlyRemovesExactLine() throws {
        try Data("from:a@b.c\nfrom:a@b.com\n".utf8).write(to: store.url, options: .atomic)
        store.remove("from:a@b.c")
        XCTAssertEqual(store.load(), ["from:a@b.com"])
    }

    func testRemoveMissingFileIsNoop() {
        store.remove("from:nobody")
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.url.path))
    }

    func testLoadAcceptsKeepAndOlder() throws {
        try Data("keep:boss@work.com\nfrom:x@y.z older:30d\n".utf8).write(to: store.url, options: .atomic)
        XCTAssertEqual(store.load(), ["keep:boss@work.com", "from:x@y.z older:30d"])
    }
}

final class SenderTests: XCTestCase {
    func testAddressFromDisplayName() {
        XCTAssertEqual(Senders.address(from: "Jane Doe <Jane@Example.com>"), "jane@example.com")
    }

    func testAddressBare() {
        XCTAssertEqual(Senders.address(from: "bare@example.com"), "bare@example.com")
    }

    func testAddressAngleOnly() {
        XCTAssertEqual(Senders.address(from: "  <x@y.z>  "), "x@y.z")
    }

    func testTopSendersTalliesByAddress() {
        let dump = "A <a@x.com>\nB <b@x.com>\na@x.com\n\nA2 <A@X.COM>\n"
        let top = Senders.top(dump)
        XCTAssertEqual(top.map(\.address), ["a@x.com", "b@x.com"])
        XCTAssertEqual(top.map(\.count), [3, 1])
    }

    func testTopSendersLimit() {
        let dump = (0..<20).map { "u\($0)@x.com" }.joined(separator: "\n")
        XCTAssertEqual(Senders.top(dump, limit: 5).count, 5)
    }
}

final class MeasureTests: XCTestCase {
    func testPerMode() {
        XCTAssertEqual(Counts.measure(mode: .rules, rules: 3, junk: 4, trash: 5), 3)
        XCTAssertEqual(Counts.measure(mode: .junk, rules: 3, junk: 4, trash: 5), 4)
        XCTAssertEqual(Counts.measure(mode: .trash, rules: 3, junk: 4, trash: 5), 5)
        XCTAssertEqual(Counts.measure(mode: .all, rules: 3, junk: 4, trash: 5), 12)
    }

    func testTreatsNilAsZero() {
        XCTAssertEqual(Counts.measure(mode: .all, rules: nil, junk: nil, trash: nil), 0)
    }
}

final class LaunchIntentTests: XCTestCase {
    func testNoArgsIsMenubar() {
        XCTAssertEqual(LaunchIntent.parse(arguments: [], envArgs: nil), .menubar)
        XCTAssertEqual(LaunchIntent.parse(arguments: [], envArgs: ""), .menubar)
    }

    func testHelpFlags() {
        XCTAssertEqual(LaunchIntent.parse(arguments: ["-h"], envArgs: nil), .help)
        XCTAssertEqual(LaunchIntent.parse(arguments: ["--help"], envArgs: nil), .help)
    }

    func testCommandLineArgsAreOneshot() {
        XCTAssertEqual(
            LaunchIntent.parse(arguments: ["--all", "--quiet"], envArgs: nil),
            .oneshot(args: ["--all", "--quiet"])
        )
    }

    func testEnvArgsAreOneshotWhenNoArgv() {
        XCTAssertEqual(
            LaunchIntent.parse(arguments: [], envArgs: " --junk --dry-run "),
            .oneshot(args: ["--junk", "--dry-run"])
        )
    }

    func testArgvWinsOverEnv() {
        XCTAssertEqual(
            LaunchIntent.parse(arguments: ["--trash"], envArgs: "--all --quiet"),
            .oneshot(args: ["--trash"])
        )
    }
}
