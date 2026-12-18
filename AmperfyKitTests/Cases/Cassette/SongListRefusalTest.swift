//
//  SongListRefusalTest.swift
//  AmperfyKitTests (Cassette fork)
//
//  12-18 (the founder's "Build all six", part 5): the phone says when the website turns it
//  down. From 12-13 to 12-18 the website answered the founder's iPhone's song list with 403
//  not_this_device on every pass, and the phone only printed it. One refused try is not
//  lasting; the same refusal three passes in a row is, and Home's status line says so with
//  its one key, Sign in again. An accepted list clears it.
//
//  This program is free software: you can redistribute it and/or modify
//  it under the terms of the GNU General Public License as published by
//  the Free Software Foundation, either version 3 of the License, or
//  (at your option) any later version.
//

@testable import AmperfyKit
import XCTest

@MainActor
class SongListRefusalTest: XCTestCase {
  override func setUp() async throws {
    clearStatus()
  }

  override func tearDown() async throws {
    clearStatus()
  }

  private func clearStatus() {
    CassetteSyncStatus.recordSongListAnswer(.accepted)
    CassetteSyncStatus.update(active: false, pendingAlbums: 0, hubReachable: true)
    UserDefaults.standard.removeObject(forKey: CassetteRefusalStreak.defaultsKey)
  }

  private func refusedReport(_ status: Int) async {
    _ = try? await CassetteSyncStatus.reportSongList { () async throws -> Int in
      throw CassetteSyncError.http(status)
    }
  }

  // MARK: The streak

  func testOneRefusalIsNotLasting() {
    var streak = CassetteRefusalStreak()
    streak.record(.refused(.notThisDevice))
    XCTAssertNil(streak.lasting)
    streak.record(.refused(.notThisDevice))
    XCTAssertNil(streak.lasting)
    streak.record(.refused(.notThisDevice))
    XCTAssertEqual(streak.lasting, .notThisDevice)
  }

  func testAnAcceptedListClearsIt() {
    var streak = CassetteRefusalStreak()
    for _ in 0 ..< 5 { streak.record(.refused(.signedOut)) }
    streak.record(.accepted)
    XCTAssertNil(streak.lasting)
    XCTAssertEqual(streak.count, 0)
  }

  /// Offline, or the website down, between refusals: it says nothing about the phone.
  func testNoAnswerLeavesItAsItIs() {
    var streak = CassetteRefusalStreak()
    streak.record(.refused(.notThisDevice))
    streak.record(.refused(.notThisDevice))
    streak.record(.noAnswer)
    XCTAssertNil(streak.lasting)
    streak.record(.refused(.notThisDevice))
    XCTAssertEqual(streak.lasting, .notThisDevice)
  }

  func testAnotherRefusalStartsOver() {
    var streak = CassetteRefusalStreak()
    streak.record(.refused(.notThisDevice))
    streak.record(.refused(.notThisDevice))
    streak.record(.refused(.signedOut))
    XCTAssertNil(streak.lasting)
    XCTAssertEqual(streak.refusal, .signedOut)
    XCTAssertEqual(streak.count, 1)
  }

  func testOnlyA401OrA403IsARefusal() {
    XCTAssertEqual(CassetteRefusalStreak.answer(for: CassetteSyncError.http(401)), .refused(.signedOut))
    XCTAssertEqual(CassetteRefusalStreak.answer(for: CassetteSyncError.http(403)), .refused(.notThisDevice))
    XCTAssertEqual(CassetteRefusalStreak.answer(for: CassetteSyncError.http(500)), .noAnswer)
    XCTAssertEqual(CassetteRefusalStreak.answer(for: CassetteSyncError.http(400)), .noAnswer)
    XCTAssertEqual(CassetteRefusalStreak.answer(for: CassetteSyncError.invalidResponse), .noAnswer)
    XCTAssertEqual(CassetteRefusalStreak.answer(for: URLError(.notConnectedToInternet)), .noAnswer)
  }

  /// A phone opened for a minute a day still gets there.
  func testItIsKeptAcrossLaunches() throws {
    let defaults = try XCTUnwrap(UserDefaults(suiteName: "SongListRefusalTest"))
    defer { defaults.removePersistentDomain(forName: "SongListRefusalTest") }
    var streak = CassetteRefusalStreak()
    streak.record(.refused(.notThisDevice))
    streak.record(.refused(.notThisDevice))
    streak.save(to: defaults)
    var next = CassetteRefusalStreak.load(from: defaults)
    XCTAssertEqual(next, streak)
    next.record(.refused(.notThisDevice))
    XCTAssertEqual(next.lasting, .notThisDevice)
  }

  // MARK: The report keeps the answer (the old code only printed it)

  func testARefusedSongListAddsUpToHomesLine() async {
    await refusedReport(403)
    await refusedReport(403)
    XCTAssertNil(CassetteSyncStatus.refusalLine(), "two refusals are not lasting")
    await refusedReport(403)
    XCTAssertEqual(CassetteSyncStatus.lastingRefusal, .notThisDevice)
    XCTAssertEqual(CassetteSyncStatus.refusalLine()?.key, "Sign in again")

    let accepted = try? await CassetteSyncStatus.reportSongList { 42 }
    XCTAssertEqual(accepted, 42)
    XCTAssertNil(CassetteSyncStatus.refusalLine(), "an accepted list clears the line")
  }

  func testASignedOutPhoneSaysSo() async {
    for _ in 0 ..< CassetteRefusalStreak.lastingAfter { await refusedReport(401) }
    XCTAssertEqual(CassetteSyncStatus.lastingRefusal, .signedOut)
    let line = CassetteSyncStatus.refusalLine()
    XCTAssertEqual(line?.key, "Sign in again")
    XCTAssertEqual(line?.words, "Signed out")
  }

  /// The whole line, key included, fits under Home's title on the narrowest iPhone. A longer
  /// line cut its words off mid-sentence ("Cassette can't see the mu... Sign in again").
  func testEachRefusalLineReadsWhole() async {
    for status in [401, 403] {
      CassetteSyncStatus.recordSongListAnswer(.accepted)
      for _ in 0 ..< CassetteRefusalStreak.lastingAfter { await refusedReport(status) }
      let line = CassetteSyncStatus.statusLine(hubName: "Studio Mac") ?? ""
      XCTAssertFalse(line.isEmpty, "\(status) shows a line")
      XCTAssertLessThanOrEqual(
        line.count, CassetteSyncStatus.refusalLineMostCharacters, "\(status): \(line)"
      )
    }
  }

  func testTheWebsiteDownSaysNothing() async {
    for _ in 0 ..< 10 { await refusedReport(503) }
    XCTAssertNil(CassetteSyncStatus.lastingRefusal)
    XCTAssertNil(CassetteSyncStatus.statusLine(hubName: "Studio Mac"))
  }

  // MARK: Home's one line

  /// The refusal is the one state with something to do, so it leads the line, even mid-sync.
  func testTheRefusalLeadsTheStatusLine() async {
    CassetteSyncStatus.update(active: true, pendingAlbums: 3, hubReachable: true)
    XCTAssertEqual(CassetteSyncStatus.statusLine(hubName: "Studio Mac")?.hasPrefix("Syncing"), true)
    for _ in 0 ..< CassetteRefusalStreak.lastingAfter { await refusedReport(403) }
    let line = CassetteSyncStatus.statusLine(hubName: "Studio Mac")
    XCTAssertEqual(line, "\(CassetteSyncStatus.refusalLine()!.words) · Sign in again")
  }

  func testTheLineComesAndGoesWithANotice() async {
    let posted = expectation(forNotification: .cassetteSyncActiveChanged, object: nil)
    for _ in 0 ..< CassetteRefusalStreak.lastingAfter { await refusedReport(403) }
    await fulfillment(of: [posted], timeout: 1)
  }
}
