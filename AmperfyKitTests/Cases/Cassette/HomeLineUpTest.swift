//
//  HomeLineUpTest.swift
//  AmperfyKitTests (Cassette fork)
//
//  Card #1822 and BUG card #1826: where each of the cloud's rows is drawn on the phone (and in the
//  car), the rows drawn as one (Lately, Playlists), and the phone's Home choices.
//

@testable import AmperfyKit
import XCTest

class HomeLineUpTest: XCTestCase {
  /// The line-up of card #1822, as the composer sends it (compose.ts on claude/home-prefs-1218).
  let lineUp = #"""
  {"version":1,"madeAt":"2026-12-18T22:00:00Z","day":"2026-12-18","slot":"weekday-evening","madeOn":"2026-12-18","shelves":[],
   "rows":[
    {"id":"resume","kind":"resume","shout":"Lately","answer":"","record":null,"song":null,"playlist":null},
    {"id":"on-repeat","kind":"records","shout":"On repeat","answer":"","joins":"resume","records":[]},
    {"id":"recently-added","kind":"records","shout":"Just added","answer":"","records":[]},
    {"id":"playlists","kind":"playlists","shout":"Playlists","answer":"","playlists":[]},
    {"id":"made-for-you","kind":"mixes","shout":"Playlists","answer":"made for you","joins":"playlists","mixes":[]},
    {"id":"deeper-near","kind":"records","shout":"Deeper in","answer":"your groove","records":[]},
    {"id":"deeper-far","kind":"records","shout":"Out of","answer":"your groove","records":[]},
    {"id":"a-while","kind":"records","shout":"Haven’t played","answer":"in a while","records":[]},
    {"id":"from-your-mixes","kind":"records","shout":"Give it","answer":"a full listen","records":[]},
    {"id":"never-played","kind":"records","shout":"Never played","answer":"","records":[]},
    {"id":"new","kind":"new","shout":"New from","answer":"artists you follow","records":[]},
    {"id":"artists","kind":"artists","shout":"Artists","answer":"","artists":[]},
    {"id":"all-shelves","kind":"all-shelves","shout":"All shelves","answer":"today","count":5},
    {"id":"radio","kind":"stations","shout":"Radio","answer":"","stations":["kexp"]}
   ]}
  """#

  private func decode(_ json: String) throws -> HomeAnswer {
    try JSONDecoder().decode(HomeAnswer.self, from: Data(json.utf8))
  }

  func testEveryRowOfTheNewLineUpHasAPlace() throws {
    let placed = HomeLineUp.place(try decode(lineUp).rows)
    XCTAssertEqual(placed.map(\.id), [
      "resume", "on-repeat", "recently-added", "playlists", "made-for-you", "deeper-near", "deeper-far",
      "a-while", "from-your-mixes", "never-played", "new", "artists", "all-shelves", "radio",
    ])
    let section = Dictionary(uniqueKeysWithValues: placed.map { ($0.id, $0.section) })
    XCTAssertEqual(section["resume"], .resume)
    XCTAssertEqual(section["on-repeat"], .onRepeat)
    XCTAssertEqual(section["recently-added"], .recentlyAdded)
    XCTAssertEqual(section["playlists"], .yourPlaylists)
    XCTAssertEqual(section["made-for-you"], .moodDoors)
    XCTAssertEqual(section["from-your-mixes"], .fromYourMixes)
    XCTAssertEqual(section["radio"], .radios)
  }

  func testRecordsRowsTheBuildHasNoRowForTakeTheFreePlacesInOrder() throws {
    // BUG card #1826: they used to be dropped
    let placed = HomeLineUp.place(try decode(lineUp).rows)
    let section = Dictionary(uniqueKeysWithValues: placed.map { ($0.id, $0.section) })
    XCTAssertEqual(section["deeper-near"], .cloudRecords1)
    XCTAssertEqual(section["deeper-far"], .cloudRecords2)
    XCTAssertEqual(section["a-while"], .cloudRecords3)
    XCTAssertEqual(section["never-played"], .cloudRecords4)
  }

  func testAKindThisBuildDoesntKnowIsLeftOut() throws {
    let json = lineUp.replacingOccurrences(of: #""kind":"new""#, with: #""kind":"something-newer""#)
    let placed = HomeLineUp.place(try decode(json).rows)
    XCTAssertFalse(placed.contains { $0.id == "new" })
  }

  // MARK: - New from artists you follow

  let newRow = #"""
  {"version":1,"madeAt":"2026-12-18T22:00:00Z","day":"2026-12-18","slot":"weekday-evening","madeOn":"2026-12-18","shelves":[],
   "rows":[{"id":"new","kind":"new","shout":"New from","answer":"artists you follow","records":[
    {"id":41,"slug":"a-new-one","title":"A New One","artist":"Some Band","artistSlug":"some-band",
     "cover":"https://media.cassette.digital/covers/41.jpg",
     "coverRef":{"src":"https://media.cassette.digital/i/{rung}/c/41","kind":"cover","w":1200,"h":1200},
     "released":"2026-12-12"},
    {"id":42,"title":"No slug, so it can't be opened"},
    {"id":43,"slug":"no-cover","title":"No Cover","artist":"Other Band","artistSlug":null,"cover":null,"coverRef":null,
     "released":"2026-12-01"}
   ]}]}
  """#

  func testTheNewRowIsDrawnInItsOwnPlace() throws {
    // the Mac's window draws it (Shelves.tsx `case "new"`); the phone did not, so the line-up differed
    let placed = HomeLineUp.place(try decode(newRow).rows)
    XCTAssertEqual(placed, [.init(id: "new", section: .newFromArtists, joins: nil)])
  }

  func testANewRecordReadsFromItsOwnFieldsAndOneThatDoesntIsLeftOut() throws {
    guard case let .newRecords(records) = try decode(newRow).rows.first?.content else {
      return XCTFail("the new row did not read")
    }
    XCTAssertEqual(records.map(\.id), [41, 43])
    XCTAssertEqual(records[0].slug, "a-new-one")
    XCTAssertEqual(records[0].artist, "Some Band")
    XCTAssertEqual(records[0].coverRef?.url(rung: 240), "https://media.cassette.digital/i/240/c/41")
    XCTAssertNil(records[1].coverRef)
  }

  func testTheNewRowSurvivesTheKeptCopy() throws {
    let answer = try decode(newRow)
    XCTAssertEqual(try JSONDecoder().decode(HomeAnswer.self, from: JSONEncoder().encode(answer)), answer)
  }

  func testLatelyAndPlaylistsAreEachDrawnAsOneRow() throws {
    let placed = HomeLineUp.place(try decode(lineUp).rows)
    let joins = Dictionary(uniqueKeysWithValues: placed.map { ($0.id, $0.joins) })
    XCTAssertEqual(joins["on-repeat"], .resume)
    XCTAssertEqual(joins["made-for-you"], .yourPlaylists)
    XCTAssertEqual(placed.filter { $0.joins != nil }.count, 2)
    XCTAssertTrue(HomeLineUp.joinsRows(try decode(lineUp)))
  }

  func testAnAnswerWithoutJoinsDrawsAsBefore() throws {
    let old = lineUp.replacingOccurrences(of: #""joins":"resume","#, with: "")
      .replacingOccurrences(of: #""joins":"playlists","#, with: "")
    let answer = try decode(old)
    XCTAssertFalse(HomeLineUp.joinsRows(answer))
    XCTAssertTrue(HomeLineUp.place(answer.rows).allSatisfy { $0.joins == nil })
  }

  func testAJoinWhoseRowIsMissingDrawsOnItsOwn() throws {
    let json = #"""
    {"version":1,"rows":[
      {"id":"on-repeat","kind":"records","shout":"On repeat","answer":"","joins":"resume","records":[]},
      {"id":"made-for-you","kind":"mixes","shout":"Playlists","answer":"made for you","joins":"nowhere","mixes":[]}
    ]}
    """#
    let placed = HomeLineUp.place(try decode(json).rows)
    XCTAssertEqual(placed.map(\.joins), [nil, nil])
  }

  func testAPairThisBuildDoesntDrawAsOneStaysTwoRows() throws {
    // records inside your playlists, or a mix inside Resume: not a pair this build draws as one
    let json = #"""
    {"version":1,"rows":[
      {"id":"resume","kind":"resume","shout":"Lately","answer":""},
      {"id":"playlists","kind":"playlists","shout":"Playlists","answer":"","playlists":[]},
      {"id":"x","kind":"records","shout":"X","answer":"","joins":"playlists","records":[]},
      {"id":"made-for-you","kind":"mixes","shout":"P","answer":"","joins":"resume","mixes":[]}
    ]}
    """#
    let placed = HomeLineUp.place(try decode(json).rows)
    XCTAssertTrue(placed.allSatisfy { $0.joins == nil })
  }

  func testPastTheLastFreePlaceARecordsRowIsLeftOut() throws {
    let rows = (1 ... 8).map { #"{"id":"extra-\#($0)","kind":"records","shout":"Extra","answer":"","records":[]}"# }
    let placed = HomeLineUp.place(try decode(#"{"version":1,"rows":[\#(rows.joined(separator: ","))]}"#).rows)
    XCTAssertEqual(placed.map(\.section), HomeSection.cloudRecordsSlots)
  }

  func testASecondRowForATakenSectionIsLeftOut() throws {
    let json = #"""
    {"version":1,"rows":[
      {"id":"radio","kind":"stations","shout":"Radio","answer":"","stations":[]},
      {"id":"radio-2","kind":"stations","shout":"More radio","answer":"","stations":[]}
    ]}
    """#
    XCTAssertEqual(HomeLineUp.place(try decode(json).rows).map(\.id), ["radio"])
  }

  func testJoinsSurviveTheKeptCopy() throws {
    let answer = try decode(lineUp)
    let again = try JSONDecoder().decode(HomeAnswer.self, from: JSONEncoder().encode(answer))
    XCTAssertEqual(again, answer)
    XCTAssertEqual(again.rows.first { $0.id == "on-repeat" }?.joins, "resume")
  }

  func testTheNewSectionsKeepEveryOlderOrdinal() {
    // HomeSection is kept by its number (accountSettings.homeSections): only ever appended
    XCTAssertEqual(HomeSection.saved.rawValue, 25)
    XCTAssertEqual(HomeSection.cloudRecords1.rawValue, 26)
    XCTAssertEqual(HomeSection.cloudRecords6.rawValue, 31)
    XCTAssertEqual(HomeSection.newFromArtists.rawValue, 32)
    XCTAssertFalse(HomeSection.defaultValue.contains(.newFromArtists))
    XCTAssertFalse(HomeSection.defaultValue.contains { HomeSection.cloudRecordsSlots.contains($0) })
  }

  // MARK: - Home's choices

  private var rows: [(id: String, joins: String?)] {
    [
      ("resume", nil), ("on-repeat", "resume"), ("recently-added", nil), ("playlists", nil),
      ("made-for-you", "playlists"), ("deeper-near", nil), ("a-while", nil), ("radio", nil),
    ]
  }

  private let allDrawn: Set<String> = ["resume", "recently-added", "playlists", "deeper-near", "a-while", "radio"]

  func testOnlyTheMiddleRowsCanBeOrdered() {
    XCTAssertEqual(HomePrefsEdit.orderable(rows), ["recently-added", "playlists", "deeper-near", "a-while"])
  }

  func testMoveUpAndDown() {
    XCTAssertEqual(
      HomePrefsEdit.moved("deeper-near", by: -1, rows: rows, drawn: allDrawn),
      ["recently-added", "deeper-near", "playlists", "a-while"]
    )
    XCTAssertEqual(
      HomePrefsEdit.moved("recently-added", by: 1, rows: rows, drawn: allDrawn),
      ["playlists", "recently-added", "deeper-near", "a-while"]
    )
  }

  func testAMoveSkipsARowThePhoneIsntDrawing() {
    // deeper-near holds nothing on this phone: a-while moving up passes it
    let drawn = allDrawn.subtracting(["deeper-near"])
    XCTAssertEqual(
      HomePrefsEdit.moved("a-while", by: -1, rows: rows, drawn: drawn),
      ["recently-added", "a-while", "playlists", "deeper-near"]
    )
  }

  func testNoMovePastTheEnds() {
    XCTAssertNil(HomePrefsEdit.moved("recently-added", by: -1, rows: rows, drawn: allDrawn))
    XCTAssertNil(HomePrefsEdit.moved("a-while", by: 1, rows: rows, drawn: allDrawn))
    // Lately and Radio are not moved by a person
    XCTAssertNil(HomePrefsEdit.moved("resume", by: 1, rows: rows, drawn: allDrawn))
    XCTAssertNil(HomePrefsEdit.moved("radio", by: -1, rows: rows, drawn: allDrawn))
  }

  func testWhatCanBeHidden() {
    XCTAssertFalse(HomePrefsEdit.canHide("resume"))
    XCTAssertFalse(HomePrefsEdit.canHide("on-repeat"))
    XCTAssertFalse(HomePrefsEdit.canHide("playlists"))
    XCTAssertTrue(HomePrefsEdit.canHide("deeper-far"))
    XCTAssertTrue(HomePrefsEdit.canHide("radio"))
  }

  func testAChoiceKeepsEveryOtherPartOfTheSet() {
    let held: [String: Any] = [
      "openTo": "albums", "order": ["a-while"], "hidden": ["never-played"], "pins": [["kind": "playlist", "id": "p1"]],
      "madeForYou": false, "less": [], "notInLately": ["k0"], "somethingNewer": 3,
    ]
    let hidden = HomePrefsEdit.hiding("deeper-far", in: held)
    XCTAssertEqual(hidden["hidden"] as? [String], ["never-played", "deeper-far"])
    XCTAssertEqual(hidden["openTo"] as? String, "albums")
    XCTAssertEqual(hidden["madeForYou"] as? Bool, false)
    XCTAssertEqual(hidden["somethingNewer"] as? Int, 3)
    XCTAssertEqual((hidden["pins"] as? [[String: String]])?.first?["id"], "p1")
    // hiding twice keeps one
    XCTAssertEqual(HomePrefsEdit.hiding("deeper-far", in: hidden)["hidden"] as? [String], ["never-played", "deeper-far"])

    XCTAssertEqual(HomePrefsEdit.notInLately("k1", in: held)["notInLately"] as? [String], ["k0", "k1"])
    XCTAssertEqual(HomePrefsEdit.ordering(["x", "y"], in: held)["order"] as? [String], ["x", "y"])
  }

  func testLessLikeThisIsOneEntryPerRecord() {
    let at = Date(timeIntervalSince1970: 1_800_000_000)
    let once = HomePrefsEdit.lessLike(record: "artist|album", at: at, in: [:])
    let twice = HomePrefsEdit.lessLike(record: "artist|album", at: at.addingTimeInterval(60), in: once)
    let less = twice["less"] as? [[String: Any]]
    XCTAssertEqual(less?.count, 1)
    XCTAssertEqual(less?.first?["kind"] as? String, "record")
    XCTAssertEqual(less?.first?["key"] as? String, "artist|album")
    XCTAssertNotNil(less?.first?["at"] as? String)
    // the cloud accepts the set as JSON
    XCTAssertTrue(JSONSerialization.isValidJSONObject(twice))
  }
}
