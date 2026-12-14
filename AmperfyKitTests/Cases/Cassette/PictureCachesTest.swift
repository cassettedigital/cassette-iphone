//
//  PictureCachesTest.swift
//  AmperfyKitTests (Cassette fork)
//
//  Board #1499 (2026-12-14): pictures decoded on the main thread outside the decoders (All Shelves
//  read three full-size covers per row there, CarPlay decoded every row again on each redraw), and
//  only the cover cache emptied on a memory warning. Every picture cache is made through
//  PictureCaches now, with a byte cap, and empties on a memory warning; the source scan fails when
//  a decode shape that runs on the main thread comes back.
//

@testable import AmperfyKit
import MediaPlayer
import UIKit
import XCTest

@MainActor
final class PictureCachesTest: XCTestCase {
  private static func picture(_ side: CGFloat) -> UIImage {
    UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { context in
      UIColor.orange.setFill()
      context.fill(CGRect(x: 0, y: 0, width: side, height: side))
    }
  }

  func testAMemoryWarningEmptiesEveryPictureCache() async throws {
    let made = PictureCaches.make("test pictures", megabytes: 4)
    made.keep(Self.picture(40), forKey: "a")
    let coverKey = CoverDecodeKey(path: "/nowhere/picture-caches-test.jpg", maxPixel: 120)
    CoverBitmapCache.shared.set(Self.picture(40), for: coverKey)
    XCTAssertNotNil(made.object(forKey: "a"))
    XCTAssertNotNil(CoverBitmapCache.shared.image(for: coverKey))
    XCTAssertTrue(PictureCaches.names.contains("covers"))
    XCTAssertTrue(PictureCaches.names.contains("test pictures"))

    NotificationCenter.default.post(name: UIApplication.didReceiveMemoryWarningNotification, object: nil)
    for _ in 0 ..< 50 where made.object(forKey: "a") != nil {
      try await Task.sleep(nanoseconds: 10_000_000)
    }
    XCTAssertNil(made.object(forKey: "a"), "a cache made through PictureCaches empties")
    XCTAssertNil(CoverBitmapCache.shared.image(for: coverKey), "the cover cache empties")
  }

  func testACacheCountsBytes() {
    let picture = Self.picture(40)
    let pixels = Int(40 * picture.scale)
    XCTAssertGreaterThanOrEqual(PictureCaches.cost(picture), pixels * pixels * 4, "a picture costs its bitmap's bytes")
    let made = PictureCaches.make("test cap", megabytes: 3, countLimit: 7)
    XCTAssertEqual(made.totalCostLimit, 3 * 1024 * 1024)
    XCTAssertEqual(made.countLimit, 7)
  }

  /// Every picture cache goes through PictureCaches: one made with NSCache directly would hold its
  /// pictures through a memory warning.
  func testNoPictureCacheIsMadeOutsidePictureCaches() throws {
    let hits = try AppSource.offenders(
      matching: #"NSCache<NSString, UIImage>\(\)"#,
      except: ["AmperfyKit/Screens/PictureCaches.swift", "AmperfyKit/Screens/LibraryEntityImage.swift"]
    )
    XCTAssertEqual(hits, [], "make picture caches with PictureCaches.make")
  }

  /// The decode shapes that ran on the main thread: a whole file read into a picture, and covers
  /// kept out of the shared cache. Pictures are decoded by the decoders (CoverImageStore,
  /// CassetteImageLoader, the ambient decoder), at their frame's size, off the main thread.
  func testNoMainThreadDecodeShapeComesBack() throws {
    XCTAssertEqual(try AppSource.offenders(matching: #"UIImage\(contentsOfFile:"#), [])
    XCTAssertEqual(try AppSource.offenders(matching: #"useCache: false"#), [])
    // Both read bytes that just arrived, off the main thread: a picked playlist cover that could
    // not be written (EntityImageView) and a song file's own picture (EmbeddedArtworkExtractor).
    XCTAssertEqual(
      try AppSource.offenders(
        matching: #"UIImage\(data:"#,
        except: ["AmperfyKit/Screens/EntityImageView.swift", "AmperfyKit/Player/EmbeddedArtworkExtractor.swift"]
      ),
      []
    )
  }

  // MARK: The hostile read (2026-12-14)

  private final class Box<T>: @unchecked Sendable {
    var value: T
    init(_ value: T) { self.value = value }
  }

  /// The lock screen's cover, asked the way MediaPlayer asks it (off the main thread).
  private func lockScreenCover(_ artwork: MPMediaItemArtwork) async -> UIImage? {
    let box = Box(artwork)
    return await Task.detached { box.value.image(at: CGSize(width: 400, height: 400)) }.value
  }

  /// The lock screen's cover (1200 pixels at its top rung, held as long as the song plays) empties on a
  /// memory warning with every other picture, and is decoded again when next asked.
  func testTheLockScreenCoverEmptiesOnAMemoryWarning() async throws {
    let folder = FileManager.default.temporaryDirectory
      .appendingPathComponent("PictureCachesTest-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let path = folder.appendingPathComponent("cover.png").path
    try XCTUnwrap(Self.picture(64).pngData()).write(to: URL(fileURLWithPath: path))
    let placeholder = Self.picture(8)
    let artwork = NowPlayingInfoCenterHandler.coverArtwork(fullPath: path, placeholder: placeholder)

    let asked = await lockScreenCover(artwork)
    let first = try XCTUnwrap(asked)
    let askedAgain = await lockScreenCover(artwork)
    let again = try XCTUnwrap(askedAgain)
    XCTAssertFalse(first === placeholder, "the cover decodes")
    XCTAssertTrue(first === again, "asked again, the cover is kept")
    XCTAssertTrue(
      PictureCaches.names.contains("lock screen cover"),
      "the lock screen's cover is not a picture cache"
    )

    NotificationCenter.default.post(
      name: UIApplication.didReceiveMemoryWarningNotification,
      object: nil
    )
    var after = await lockScreenCover(artwork)
    for _ in 0 ..< 50 where after === first {
      try await Task.sleep(nanoseconds: 10_000_000)
      after = await lockScreenCover(artwork)
    }
    XCTAssertNotNil(after)
    XCTAssertFalse(after === first, "a memory warning leaves the lock screen's cover held")
    withExtendedLifetime(artwork) {}
  }

  /// The cloud pictures' purge forgets where each picture came from and which sizes are held, with the
  /// pictures: kept, they named pictures no longer in memory.
  func testTheCloudPicturesPurgeForgetsWhatItKeptBesideThem() throws {
    let loader = try AppSource.text("Amperfy/Screens/ViewController/CassetteImageLoader.swift")
    XCTAssertTrue(
      loader.contains("PictureCaches.register(\"cloud pictures\")"),
      "the cloud pictures empty alone"
    )
    let purge = try XCTUnwrap(
      AppSource.body(of: "private func purge()", in: loader),
      "no purge of its own"
    )
    for part in ["cache.removeAllObjects()", "sourceOf.removeAll()", "rungsInMemory.removeAll()"] {
      XCTAssertTrue(
        purge.contains(part),
        "a memory warning leaves \(part.components(separatedBy: ".")[0]) full"
      )
    }
  }

  /// A mix cover drawn after the launch (every memory hit from then on) does no file work on the main
  /// thread: the launch's note is asked first, and each address's file is worked out once.
  func testAMixCoverDrawnAfterTheLaunchDoesNoFileWork() throws {
    let row = try AppSource.text("Amperfy/SwiftUI/Mixtape/MoodDoorRow.swift")
    let note = try XCTUnwrap(AppSource.body(of: "private static func noteShown(", in: row))
    let asked = try XCTUnwrap(
      note.range(of: "LaunchPictures.shared.isNoting"),
      "every hit works out a file name"
    )
    let file = try XCTUnwrap(note.range(of: "fileURL(for:"))
    XCTAssertLessThan(
      asked.lowerBound,
      file.lowerBound,
      "the file name is worked out before the launch is asked"
    )
    let name = try XCTUnwrap(AppSource.body(
      of: "private static func fileURL(for address: URL)",
      in: row
    ))
    XCTAssertFalse(name.contains("createDirectory"), "the folder is made again on every ask")
    XCTAssertFalse(name.contains("SHA256"), "the address is hashed again on every ask")
    // each address's name worked out once (MixCoverFilesTest counts it)
    XCTAssertTrue(
      name.contains("files?.file(for: address)"),
      "the file name is worked out on every draw"
    )
  }

  /// A mix's covers and a cover's light key are read from disk once, not on every configure.
  func testCoverFilesAreNotReadOnEveryDraw() throws {
    let row = try AppSource.text("Amperfy/SwiftUI/Mixtape/MoodDoorRow.swift")
    let paths = try XCTUnwrap(AppSource.body(
      of: "static func coverPaths(of mix: HomeManager.MadeForYouMix)",
      in: row
    ))
    XCTAssertTrue(
      paths.contains("CoverFileMemo.paths("),
      "a mix's covers are looked for on disk on every draw"
    )
    XCTAssertFalse(paths.contains("fileExists"), "a mix's covers are looked for on disk twice")
    let cell = try AppSource.text("Amperfy/Screens/View/Collection/ResumeCardCell.swift")
    let key = try XCTUnwrap(AppSource.body(of: "var key: String {", in: cell))
    XCTAssertFalse(
      key.contains("CoverTint.cacheKey("),
      "the Resume card reads its covers' dates on every configure"
    )
    XCTAssertTrue(key.contains("CoverFileMemo.tintKey("))
  }

  /// Card #1574 (BUG-1410): the car reads a mix's drawn cover off the main thread, never decoding it on
  /// the car's redraw.
  func testTheCarDecodesNoMixCoverOnTheMainThread() throws {
    let car = try AppSource.text("Amperfy/CarPlay/CarPlayHomeTabExtension.swift")
    XCTAssertFalse(
      car.contains("MixCoverCache.diskImage("),
      "the car decodes a mix cover on the main thread"
    )
    XCTAssertTrue(car.contains("MixCoverCache.fromDisk("), "the car never draws a mix's cover")
  }

  /// The car's Made for You row reads each missing mix cover once at a time and is drawn again once
  /// for a burst of them (CoverLandings, which CoverLandingsTest runs): it started a read for every
  /// missing cover on every rebuild and rebuilt itself on every landing, once per rebuild that asked,
  /// so a cold connect could rebuild it dozens of times (the second hostile read, 2026-12-14).
  func testTheCarDrawsItsMixRowOncePerBurstOfCovers() throws {
    let car = try AppSource.text("Amperfy/CarPlay/CarPlayHomeTabExtension.swift")
    let rebuild = try XCTUnwrap(AppSource.body(of: "private func rebuildMoodTiles()", in: car))
    XCTAssertTrue(
      rebuild.contains("session.moodLandings.read("),
      "the row reads a cover already on its way again"
    )
    XCTAssertFalse(rebuild.contains("Task {"), "the row reads its covers by a rule of its own")
    XCTAssertEqual(
      car.components(separatedBy: "redrawMoodRowForArrivedCovers()").count - 1,
      2,
      "the row is drawn again outside its once-per-burst rule"
    )
    let scene = try AppSource.text("Amperfy/CarPlay/CarPlaySceneDelegate.swift")
    XCTAssertFalse(scene.contains("moodRedrawPending"), "two rules draw the row once per burst")
    XCTAssertTrue(
      scene.contains("session.moodLandings.landed {"),
      "the record covers draw the row by a rule of their own"
    )
    XCTAssertTrue(scene.contains("session.moodLandings.reset()"))
  }
}
