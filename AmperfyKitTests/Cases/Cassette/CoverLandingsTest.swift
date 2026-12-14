//
//  CoverLandingsTest.swift
//  AmperfyKitTests (Cassette fork)
//
//  The second hostile read (2026-12-14): CarPlay's Made for You row started a disk read for every
//  missing mood cover on every rebuild and rebuilt itself on every landing, once for each rebuild
//  that had asked, so six covers at a cold connect could rebuild it dozens of times. These drive the
//  row's rule the way the car does (a rebuild asks for every cover not in memory; a redraw is a
//  rebuild) and count the reads and the redraws.
//
//  This program is free software: you can redistribute it and/or modify
//  it under the terms of the GNU General Public License as published by
//  the Free Software Foundation, either version 3 of the License, or
//  (at your option) any later version.
//
//  This program is distributed in the hope that it will be useful,
//  but WITHOUT ANY WARRANTY; without even the implied warranty of
//  MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
//  GNU General Public License for more details.
//
//  You should have received a copy of the GNU General Public License
//  along with this program.  If not, see <http://www.gnu.org/licenses/>.
//

@testable import AmperfyKit
import XCTest

// MARK: - CarRow

/// The car's Made for You row, as far as its covers go: each rebuild asks for every cover not in
/// memory, and each redraw is a rebuild. A cover's read waits until the test lets it land.
@MainActor
private final class CarRow {
  let landings: CoverLandings
  let covers: [String]
  var inMemory = Set<String>()
  var reads = [String: Int]()
  var redraws = 0
  private var gates = [String: CheckedContinuation<Bool, Never>]()

  init(covers count: Int, landings: CoverLandings) {
    self.covers = (0 ..< count).map { "cover-\($0 + 1)" }
    self.landings = landings
  }

  func rebuild() {
    for cover in covers where !inMemory.contains(cover) {
      landings.read(cover, { [unowned self] in
        reads[cover, default: 0] += 1
        return await withCheckedContinuation { gates[cover] = $0 }
      }, redraw: { [unowned self] in
        redraws += 1
        rebuild()
      })
    }
  }

  /// The covers' reads end: `found` ones bring their picture into memory.
  func land(_ landing: [String], found: Bool = true) async {
    for cover in landing {
      if found { inMemory.insert(cover) }
      gates.removeValue(forKey: cover)?.resume(returning: found)
    }
    await settle()
  }

  /// Lets every read that ended run its landing.
  func settle() async {
    for _ in 0 ..< 20 {
      await Task.yield()
    }
  }
}

// MARK: - CoverLandingsTest

@MainActor
final class CoverLandingsTest: XCTestCase {
  private var scheduled = [@MainActor () -> ()]()

  private func landings() -> CoverLandings {
    CoverLandings(delay: 1) { [unowned self] _, run in scheduled.append(run) }
  }

  /// The burst's wait is over: what was scheduled runs.
  private func elapse() {
    let due = scheduled
    scheduled = []
    for run in due {
      run()
    }
  }

  private func row(_ count: Int) -> CarRow {
    CarRow(covers: count, landings: landings())
  }

  /// Six covers on disk at a cold connect, the row rebuilt three times before any lands (Home's
  /// rows arriving): each cover is read once, and when they land together the row is drawn once.
  func testCoversLandingTogetherDrawTheRowOnce() async {
    let row = row(6)
    row.rebuild()
    row.rebuild()
    row.rebuild()
    await row.settle()
    XCTAssertEqual(row.reads.count, 6)
    XCTAssertEqual(row.reads.values.max(), 1, "a cover being read is read again")

    await row.land(row.covers)
    XCTAssertEqual(row.redraws, 1, "the row is drawn once per cover that lands, or more")
    elapse()
    await row.settle()
    XCTAssertEqual(row.redraws, 1, "a burst that drew at once draws again when its wait is up")
    XCTAssertEqual(row.reads.values.max(), 1, "the redraw reads covers already in memory")
    XCTAssertTrue(scheduled.isEmpty)
  }

  /// The same six covers landing one at a time, each after the burst's wait: one redraw for each,
  /// and a redraw never starts a second read of a cover still on its way.
  func testCoversLandingOneByOneDrawOncePerLanding() async {
    let row = row(6)
    row.rebuild()
    await row.settle()
    for (index, cover) in row.covers.enumerated() {
      await row.land([cover])
      elapse()
      await row.settle()
      XCTAssertEqual(row.redraws, index + 1, "landing \(index + 1)")
    }
    XCTAssertEqual(row.redraws, 6)
    XCTAssertEqual(row.reads.count, 6)
    XCTAssertEqual(row.reads.values.max(), 1, "a redraw read a cover still on its way again")
  }

  /// A burst of five landing within one wait, then the sixth later: two redraws.
  func testTwoBurstsDrawTwice() async {
    let row = row(6)
    row.rebuild()
    await row.settle()
    await row.land(Array(row.covers.prefix(5)))
    XCTAssertEqual(row.redraws, 0, "the first of a burst draws before the rest arrive")
    elapse()
    await row.settle()
    XCTAssertEqual(row.redraws, 1)
    await row.land([row.covers[5]])
    XCTAssertEqual(row.redraws, 2, "the last cover being read draws at once")
    elapse()
    await row.settle()
    XCTAssertEqual(row.redraws, 2)
  }

  /// A cover not on the phone draws nothing, and is read again by the next rebuild.
  func testACoverNotOnThePhoneDrawsNothing() async {
    let row = row(2)
    row.rebuild()
    await row.settle()
    await row.land(row.covers, found: false)
    elapse()
    await row.settle()
    XCTAssertEqual(row.redraws, 0)
    row.rebuild()
    await row.settle()
    XCTAssertEqual(row.reads.values.max(), 2, "a cover that wasn't there is never asked again")
    await row.land(row.covers, found: false)
  }

  /// BUG-460's record covers downloading in a burst: one redraw for the burst.
  func testRecordCoversDownloadingInABurstDrawOnce() {
    let landings = landings()
    let row = CarRow(covers: 0, landings: landings)
    for _ in 0 ..< 10 {
      landings.landed { row.redraws += 1 }
    }
    XCTAssertEqual(scheduled.count, 1)
    elapse()
    XCTAssertEqual(row.redraws, 1)
    landings.landed { row.redraws += 1 }
    elapse()
    XCTAssertEqual(row.redraws, 2, "a later download draws again")
  }

  /// The car disconnects: a redraw still waiting, or a read still on its way, draws nothing.
  func testNothingDrawsAfterTheCarDisconnects() async {
    let row = row(2)
    row.rebuild()
    await row.settle()
    await row.land([row.covers[0]])
    XCTAssertEqual(scheduled.count, 1)
    row.landings.reset()
    elapse()
    await row.land([row.covers[1]])
    XCTAssertEqual(row.redraws, 0)
    XCTAssertTrue(row.landings.reading.isEmpty)
  }
}
