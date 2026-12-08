import XCTest
@testable import MailCleanupCore

final class ScheduledMoveTests: XCTestCase {
    func testValidSchedule() {
        let base = Date(timeIntervalSince1970: 100)
        var job = ScheduledMove(rule: "Test", days: "5", destination: "Automation Test", interval: 86400, nextDue: base)
        XCTAssertTrue(job.valid)
        job.advance(after: base)
        XCTAssertEqual(job.nextDue, base.addingTimeInterval(86400))
    }
    func testRejectInvalidAgeOrInterval() {
        XCTAssertFalse(ScheduledMove(rule: "Test", days: "0", destination: "Test", interval: 86400, nextDue: Date()).valid)
        XCTAssertFalse(ScheduledMove(rule: "Test", days: "5", destination: "Test", interval: 1, nextDue: Date()).valid)
    }
    func testPersistenceRoundTrip() throws {
        let job = ScheduledMove(rule: "Test", days: "5", destination: "Automation Test", interval: 604800, nextDue: Date())
        XCTAssertEqual(try JSONDecoder().decode(ScheduledMove.self, from: JSONEncoder().encode(job)), job)
    }
}
