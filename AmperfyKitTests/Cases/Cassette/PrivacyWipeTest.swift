//
//  PrivacyWipeTest.swift
//  AmperfyKitTests (Cassette fork)
//
//  Card #1825: the phone drops its copies of cloud listening when the person moves on the privacy
//  ladder or clears their history, and never on an error.
//

@testable import AmperfyKit
import XCTest

class PrivacyWipeTest: XCTestCase {
  let now = Date(timeIntervalSince1970: 1_800_000_000)

  private func answer(_ json: String) throws -> CassettePrivacyAnswer {
    try JSONDecoder().decode(CassettePrivacyAnswer.self, from: Data(json.utf8))
  }

  private func change(id: Int = 7, to: String, done: Bool = true) -> String {
    let receipt = done ? #"{"removed":{"user_play_history.user_id":12},"left":{}}"# : "null"
    return #"{"level":"\#(to == "clear" ? "everything" : to)","level_at":null,"paused":false,"paused_until":null,"#
      + #""last":{"id":\#(id),"from":"everything","to":"\#(to)","at":"2026-12-18T20:15:03.120Z","receipt":\#(receipt)},"#
      + #""ready":true,"offered":["everything","totals"],"plays":0,"older":0}"#
  }

  func testAFailedReadIsNothingToDo() {
    // a 404 (the route isn't live), a network error or any other failure reaches the rule as nil
    XCTAssertEqual(PrivacyWipe.decide(answer: nil, actedOn: nil), .nothing)
    XCTAssertEqual(PrivacyWipe.decide(answer: nil, actedOn: 3), .nothing)
  }

  func testNotReadyIsNothingToDo() throws {
    let a = try answer(#"{"level":"everything","ready":false,"last":null}"#)
    XCTAssertEqual(PrivacyWipe.decide(answer: a, actedOn: nil), .nothing)
    // even if a change were somehow named
    let named = CassettePrivacyAnswer(
      level: "everything",
      ready: false,
      last: .init(id: 4, from: "everything", to: "clear", at: "2026-12-18T20:15:03Z", isDone: true)
    )
    XCTAssertEqual(PrivacyWipe.decide(answer: named, actedOn: nil), .nothing)
  }

  func testNoChangeYetIsNothingToDo() throws {
    let a = try answer(#"{"level":"everything","ready":true,"last":null,"paused":false}"#)
    XCTAssertEqual(PrivacyWipe.decide(answer: a, actedOn: nil), .nothing)
  }

  func testClearDropsEverythingUpToItsMoment() throws {
    let a = try answer(change(to: "clear"))
    let at = PrivacyWipe.parseDate("2026-12-18T20:15:03.120Z")!
    XCTAssertEqual(PrivacyWipe.decide(answer: a, actedOn: nil, now: now), .clear(id: 7, before: at))
  }

  func testTotalsTrimsToSixtyDays() throws {
    let a = try answer(change(to: "totals"))
    XCTAssertEqual(
      PrivacyWipe.decide(answer: a, actedOn: 6, now: now),
      .totals(id: 7, olderThan: now.addingTimeInterval(-60 * 24 * 3600))
    )
  }

  func testAMoveUpOnlyKeepsTheID() throws {
    let a = try answer(change(to: "everything"))
    XCTAssertEqual(PrivacyWipe.decide(answer: a, actedOn: 6), .remember(id: 7))
  }

  func testAChangeAlreadyActedOnIsNothingToDo() throws {
    for to in ["clear", "totals", "everything"] {
      XCTAssertEqual(PrivacyWipe.decide(answer: try answer(change(to: to)), actedOn: 7), .nothing, to)
    }
  }

  func testAChangeStillRunningWaits() throws {
    // no receipt yet: the cloud is still taking things away, so the phone asks again next time
    let a = try answer(change(to: "clear", done: false))
    XCTAssertEqual(a.last?.isDone, false)
    XCTAssertEqual(PrivacyWipe.decide(answer: a, actedOn: nil), .nothing)
  }

  func testTheLaterRungsThatKeepNoListeningWipeAsClearDoes() throws {
    for to in ["library", "off"] {
      guard case .clear(7, _) = PrivacyWipe.decide(answer: try answer(change(to: to)), actedOn: nil) else {
        return XCTFail(to)
      }
    }
  }

  func testARungThisBuildDoesntKnowIsLeftAlone() throws {
    XCTAssertEqual(PrivacyWipe.decide(answer: try answer(change(to: "somewhere-new")), actedOn: nil), .nothing)
  }

  func testAClearWithAnUnreadableMomentNeverWipes() {
    let a = CassettePrivacyAnswer(
      level: "everything",
      ready: true,
      last: .init(id: 9, from: "everything", to: "clear", at: "yesterday", isDone: true)
    )
    XCTAssertEqual(PrivacyWipe.decide(answer: a, actedOn: nil), .nothing)
  }

  func testAMissingReceiptReadsAsNotDone() throws {
    let a = try answer(#"{"level":"totals","ready":true,"last":{"id":2,"from":"everything","to":"totals","at":"2026-12-18T20:15:03Z"}}"#)
    XCTAssertEqual(a.last?.isDone, false)
  }

  // MARK: - Monthly totals, between changes

  func testTotalsTrimsOnEveryCheckInNotOnlyAtTheChange() throws {
    // the change was acted on long ago: decide has nothing to do, the standing trim still runs
    let a = try answer(change(to: "totals"))
    XCTAssertEqual(PrivacyWipe.decide(answer: a, actedOn: 7, now: now), .nothing)
    XCTAssertEqual(PrivacyWipe.standingTrim(answer: a, now: now), now.addingTimeInterval(-60 * 24 * 3600))
  }

  func testNoStandingTrimAwayFromTotals() throws {
    for level in ["everything", "clear", "library", "off", "somewhere-new"] {
      let a = CassettePrivacyAnswer(level: level, ready: true, last: nil)
      XCTAssertNil(PrivacyWipe.standingTrim(answer: a, now: now), level)
    }
    XCTAssertNil(PrivacyWipe.standingTrim(answer: nil, now: now))
    XCTAssertNil(PrivacyWipe.standingTrim(answer: CassettePrivacyAnswer(level: "totals", ready: false, last: nil), now: now))
  }

  func testNoStandingTrimWhileAChangeRuns() {
    // a change still running may be leaving Monthly totals: the next check-in sees where it landed
    let running = CassettePrivacyAnswer(
      level: "totals",
      ready: true,
      last: .init(id: 8, from: "totals", to: "everything", at: "2026-12-18T20:15:03Z", isDone: false)
    )
    XCTAssertNil(PrivacyWipe.standingTrim(answer: running, now: now))
  }

  @MainActor
  func testAPlayThatAgesPastSixtyDaysGoesAtALaterCheckIn() throws {
    let context = CoreDataHelper().createInMemoryManagedObjectContext()
    let day: TimeInterval = 24 * 3600
    let recent = SongMO(context: context)
    recent.id = "recent"
    recent.lastPlayedDate = now.addingTimeInterval(-10 * day)
    let ageing = SongMO(context: context)
    ageing.id = "ageing"
    ageing.lastPlayedDate = now.addingTimeInterval(-59 * day)
    try context.save()
    let a = CassettePrivacyAnswer(level: "totals", ready: true, last: nil)

    // today: both inside 60 days
    try CassettePrivacyCheck.forgetPlayTimes(before: PrivacyWipe.standingTrim(answer: a, now: now)!, context: context)
    XCTAssertNotNil(ageing.lastPlayedDate)
    XCTAssertNotNil(recent.lastPlayedDate)

    // a check-in three days later: the 59-day-old play is now 62 days old and goes, the recent one stays
    let later = now.addingTimeInterval(3 * day)
    try CassettePrivacyCheck.forgetPlayTimes(before: PrivacyWipe.standingTrim(answer: a, now: later)!, context: context)
    XCTAssertNil(ageing.lastPlayedDate)
    XCTAssertNotNil(recent.lastPlayedDate)
  }
}
