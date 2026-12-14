//
//  MixCoverFilesTest.swift
//  AmperfyKitTests (Cassette fork)
//
//  The hostile read (2026-12-14): the mood mixes' covers were saved under their whole address, so
//  moving the cloud to www named every one afresh and each was fetched again after the update, with
//  build 15's files left unused. A cover is named by its path and query alone, and the old folder is
//  removed once. And the launch's note of what it drew is asked first, so a cover drawn after the
//  launch does no file work on the main thread.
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

final class MixCoverFilesTest: XCTestCase {
  private func address(_ text: String) throws -> URL {
    try XCTUnwrap(URL(string: text))
  }

  func testACoverKeepsItsFileWhenTheHostMoves() throws {
    let bare = try address("https://cassette.digital/api/covers/mix/focus?variant=v3&s=480")
    let www = try address("https://www.cassette.digital/api/covers/mix/focus?variant=v3&s=480")
    let local = try address("http://localhost:3300/api/covers/mix/focus?variant=v3&s=480")
    XCTAssertEqual(MixCoverFiles.name(for: bare), MixCoverFiles.name(for: www))
    XCTAssertEqual(MixCoverFiles.name(for: www), MixCoverFiles.name(for: local))
    XCTAssertTrue(MixCoverFiles.name(for: www).hasSuffix(".jpg"))
  }

  func testEachCoverHasItsOwnFile() throws {
    let names = try [
      "https://www.cassette.digital/api/covers/mix/focus?variant=v3&s=480",
      "https://www.cassette.digital/api/covers/mix/focus?variant=v4&s=480",
      "https://www.cassette.digital/api/covers/mix/focus?variant=v3&s=800",
      "https://www.cassette.digital/api/covers/mix/wind-down?variant=v3&s=480",
    ].map { try MixCoverFiles.name(for: address($0)) }
    XCTAssertEqual(
      Set(names).count,
      names.count,
      "a day's variant, a size or another mix shares a file"
    )
  }

  func testTheOldFolderIsRemovedAndNothingElse() throws {
    let caches = FileManager.default.temporaryDirectory
      .appendingPathComponent("MixCoverFilesTest-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: caches) }
    let old = caches.appendingPathComponent(MixCoverFiles.legacyFolderName, isDirectory: true)
    let new = caches.appendingPathComponent(MixCoverFiles.folderName, isDirectory: true)
    let other = caches.appendingPathComponent("cassette-covers", isDirectory: true)
    for dir in [old, new, other] {
      try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
      try Data([0xFF, 0xD8]).write(to: dir.appendingPathComponent("a.jpg"))
    }
    XCTAssertNotEqual(MixCoverFiles.folderName, MixCoverFiles.legacyFolderName)
    XCTAssertTrue(MixCoverFiles.removeLegacy(inCaches: caches))
    XCTAssertFalse(
      FileManager.default.fileExists(atPath: old.path),
      "build 15's covers stay on the phone unused"
    )
    XCTAssertTrue(FileManager.default.fileExists(atPath: new.appendingPathComponent("a.jpg").path))
    XCTAssertTrue(
      FileManager.default
        .fileExists(atPath: other.appendingPathComponent("a.jpg").path)
    )
    // once: nothing left to remove
    XCTAssertFalse(MixCoverFiles.removeLegacy(inCaches: caches))
  }

  func testTheLaunchSaysWhenItStopsNoting() throws {
    let defaults = try XCTUnwrap(UserDefaults(suiteName: "MixCoverFilesTest-\(UUID().uuidString)"))
    let pictures = LaunchPictures(defaults: defaults, defaultsKey: "notes")
    XCTAssertTrue(pictures.isNoting, "a launch notes from its first picture")
    pictures.note(.init(kind: "mix", maxPixel: 480, id: "a", source: "/nowhere/a.jpg"))
    XCTAssertTrue(pictures.isNoting, "and through its first screen")
    pictures.closeNotes()
    XCTAssertFalse(pictures.isNoting, "a picture drawn after the launch has nothing to note")
  }
}
