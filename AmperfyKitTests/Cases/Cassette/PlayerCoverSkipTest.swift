//
//  PlayerCoverSkipTest.swift
//  AmperfyKitTests (Cassette fork)
//
//  Board #1497 (2026-12-14): on a skip to another record the player's cover went grey for a moment
//  before the next cover drew. The player now keeps the cover on screen until the next one is
//  decoded, and decodes the song after this one ahead. A list cell still clears, so a reused cell
//  never shows the last record's cover.
//

@testable import AmperfyKit
import UIKit
import XCTest

@MainActor
final class PlayerCoverSkipTest: XCTestCase {
  private var cdHelper: CoreDataHelper!
  private var library: LibraryStorage!
  private var account: Account!
  private var files = [URL]()

  override func setUp() async throws {
    cdHelper = CoreDataHelper()
    library = cdHelper.createSeededStorage()
    account = library.getAccount(info: TestAccountInfo.create1())
  }

  override func tearDown() async throws {
    for file in files {
      LibraryEntityImage.evictCache(forFullPath: file.path)
      try? CacheFileManager.shared.removeItem(at: file, accountInfo: account.info)
    }
    files = []
  }

  /// An album whose cover is a flat `color` square on disk.
  private func album(_ color: UIColor) throws -> Album {
    let data = UIGraphicsImageRenderer(size: CGSize(width: 600, height: 600)).pngData { context in
      color.setFill()
      context.fill(CGRect(x: 0, y: 0, width: 600, height: 600))
    }
    let rel = URL(string: "player-cover-skip-\(UUID().uuidString)")!
    let abs = try XCTUnwrap(CacheFileManager.shared.getAbsoluteAmperfyPath(relFilePath: rel))
    try CacheFileManager.shared.writeDataExcludedFromBackup(data: data, to: abs, accountInfo: account.info)
    files.append(abs)
    let album = library.createAlbum(account: account)
    album.artwork = library.createArtwork(account: account)
    album.artwork?.relFilePath = rel
    album.artwork?.status = .CustomImage
    XCTAssertNotNil(album.imagePath(setting: .serverArtworkOnly))
    return album
  }

  private func makeView() -> LibraryEntityImage {
    LibraryEntityImage(frame: CGRect(x: 0, y: 0, width: 120, height: 120))
  }

  /// Lays the view out and waits until its picture changes from `from`; every picture seen on the
  /// way is recorded.
  private func waitForChange(
    _ view: LibraryEntityImage, from: UIImage?, seen: inout [UIImage]
  ) async throws -> UIImage? {
    view.frame = CGRect(x: 0, y: 0, width: 120, height: 120)
    view.setNeedsLayout()
    view.layoutIfNeeded()
    for _ in 0 ..< 200 {
      if let image = view.image, image !== from {
        if seen.last !== image { seen.append(image) }
        return image
      }
      try await Task.sleep(nanoseconds: 10_000_000)
    }
    return nil
  }

  func testTheCoverStaysUntilTheNextOneIsDecoded() async throws {
    let first = try album(.red)
    let second = try album(.blue)
    let view = makeView()
    var seen = [UIImage]()

    view.display(entity: first, keepingCurrentPicture: true)
    let placeholder = view.image
    let firstCover = try await waitForChange(view, from: placeholder, seen: &seen)
    XCTAssertNotNil(firstCover, "the first cover is decoded")

    view.display(entity: second, keepingCurrentPicture: true)
    XCTAssertTrue(view.image === firstCover, "the first cover stays while the second is decoded")
    seen = [firstCover!]
    let secondCover = try await waitForChange(view, from: firstCover, seen: &seen)
    XCTAssertNotNil(secondCover)
    XCTAssertEqual(seen.count, 2, "straight from one cover to the next, nothing between")
  }

  func testAListCellStillClears() async throws {
    let first = try album(.red)
    let second = try album(.green)
    let view = makeView()
    var seen = [UIImage]()

    view.display(entity: first)
    let firstCover = try await waitForChange(view, from: view.image, seen: &seen)
    XCTAssertNotNil(firstCover)

    view.display(entity: second)
    XCTAssertFalse(view.image === firstCover, "a reused cell never shows the last record's cover")
  }

  func testTheNextCoverDecodedAheadDrawsAtOnce() async throws {
    let first = try album(.red)
    let next = try album(.yellow)
    let view = makeView()
    var seen = [UIImage]()

    view.display(entity: first, keepingCurrentPicture: true)
    let firstCover = try await waitForChange(view, from: view.image, seen: &seen)
    XCTAssertNotNil(firstCover)

    view.prefetch(entity: next)
    for _ in 0 ..< 200 {
      try await Task.sleep(nanoseconds: 10_000_000)
      if CoverDecoderProbe.isCached(view: view, entity: next) { break }
    }
    view.display(entity: next, keepingCurrentPicture: true)
    XCTAssertFalse(view.image === firstCover, "the skip draws the next cover in the same moment")
    XCTAssertNotNil(view.image)
  }
}

/// Reads whether a view's cover for `entity` is already decoded, at the view's own size.
@MainActor
enum CoverDecoderProbe {
  static func isCached(view: LibraryEntityImage, entity: AbstractLibraryEntity) -> Bool {
    guard let path = entity.imagePath(setting: .serverArtworkOnly) else { return false }
    let key = CoverImageStore.decodeKey(
      forFullPath: path,
      size: view.bounds.size,
      scale: view.traitCollection.displayScale,
      aspect: CassetteKitTokens.Images.assumedCoverAspect
    )
    return CoverBitmapCache.shared.image(for: key) != nil
  }
}
