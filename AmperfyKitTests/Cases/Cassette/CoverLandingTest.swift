//
//  CoverLandingTest.swift
//  AmperfyKitTests (Cassette fork)
//
//  Board #1338 (BUG-1251): when a cover lands, every view showing it hears the landing and asks to
//  drop the old bitmaps; the first ask must not be undone by the next. The page's head (one size)
//  started its decode, the next view's ask dropped it, and the head kept its letter for good.
//

@testable import AmperfyKit
import UIKit
import XCTest

@MainActor
final class CoverLandingTest: XCTestCase {
  private var file: URL!

  override func setUp() async throws {
    file = FileManager.default.temporaryDirectory
      .appendingPathComponent("cover-landing-\(UUID().uuidString).png")
    try Self.png(.orange).write(to: file)
  }

  override func tearDown() async throws {
    LibraryEntityImage.evictCache(forFullPath: file.path)
    try? FileManager.default.removeItem(at: file)
  }

  private static func png(_ color: UIColor) -> Data {
    UIGraphicsImageRenderer(size: CGSize(width: 64, height: 64)).pngData { context in
      color.setFill()
      context.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
    }
  }

  func testEveryViewThatHearsTheLandingKeepsItsOwnDecode() async throws {
    let head = CoverDecodeKey(path: file.path, maxPixel: 800)
    let row = CoverDecodeKey(path: file.path, maxPixel: 120)

    // The page's head hears the landing: it drops the old bitmaps and starts its decode.
    CoverBitmapCache.shared.evict(path: file.path)
    CoverDecoder.enter(head)
    // A song row hears the same landing a moment later and asks to drop them too.
    CoverBitmapCache.shared.evict(path: file.path)
    CoverDecoder.enter(row)

    let headImage = await CoverDecoder.image(for: head)
    let rowImage = await CoverDecoder.image(for: row)
    CoverDecoder.leave(head)
    CoverDecoder.leave(row)
    XCTAssertNotNil(headImage, "the head's decode survives the row's ask")
    XCTAssertNotNil(rowImage)
  }

  func testNewBytesAtTheSamePathStillDropTheOldOnes() async throws {
    let key = CoverDecodeKey(path: file.path, maxPixel: 120)
    CoverBitmapCache.shared.evict(path: file.path)
    CoverDecoder.enter(key)
    let first = await CoverDecoder.image(for: key)
    CoverDecoder.leave(key)
    XCTAssertNotNil(CoverBitmapCache.shared.image(for: key), "the decode is cached")

    // A re-download (a picked cover) writes new bytes at the same path, a moment later.
    try await Task.sleep(nanoseconds: 20_000_000)
    try Self.png(.blue).write(to: file)
    CoverBitmapCache.shared.evict(path: file.path)
    XCTAssertNil(CoverBitmapCache.shared.image(for: key), "the old bitmap is gone")
    XCTAssertNotNil(first)
  }
}
