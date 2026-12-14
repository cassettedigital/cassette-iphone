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
}
