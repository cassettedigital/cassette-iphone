//
//  PictureSizeTest.swift
//  AmperfyKitTests (Cassette fork)
//
//  Board #1498 (2026-12-14): pictures asked for at the wrong size. The lock screen and Control Centre
//  got the 480 thumb whatever size they drew it at (soft on the lock screen's big cover), decoded on the
//  main thread; the full player's radio picture was asked at 800 for a frame needing 1200. The speed check
//  (BuildTools/ios-speed) measures every picture it sees against its frame; these hold the two fixes.
//

@testable import AmperfyKit
import MediaPlayer
import XCTest

final class PictureSizeTest: XCTestCase {
  private var folder: URL!

  override func setUpWithError() throws {
    folder = FileManager.default.temporaryDirectory.appendingPathComponent("PictureSizeTest-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  }

  override func tearDownWithError() throws {
    try? FileManager.default.removeItem(at: folder)
  }

  /// A cover file bigger than the ladder's top rung, the way a hub can still hand one over.
  private func coverFile(side: CGFloat = 2400) throws -> String {
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    let image = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { context in
      UIColor.systemTeal.setFill()
      context.fill(CGRect(x: 0, y: 0, width: side, height: side))
    }
    let file = folder.appendingPathComponent("cover.jpg")
    try XCTUnwrap(image.jpegData(compressionQuality: 0.8)).write(to: file)
    return file.path
  }

  private func pixels(_ image: UIImage) -> Int {
    image.cgImage.map { max($0.width, $0.height) } ?? 0
  }

  private let placeholder = UIGraphicsImageRenderer(size: CGSize(width: 10, height: 10)).image { _ in }

  func testTheLockScreenGetsTheCoverAtTheSizeItDrawsIt() throws {
    let artwork = NowPlayingInfoCenterHandler.coverArtwork(fullPath: try coverFile(), placeholder: placeholder)
    XCTAssertEqual(artwork.bounds.width, CGFloat(CoverImageStore.topRung), "offers the ladder's top rung")

    // The lock screen's big cover (about 400 pt at 3x) reads the top rung; it was the 480 thumb.
    let big = try XCTUnwrap(artwork.image(at: CGSize(width: 400, height: 400)))
    XCTAssertEqual(pixels(big), CoverImageStore.topRung)

    // A small one (the Control Centre tile) reads the rung its size needs, never the 2400 original.
    let small = try XCTUnwrap(artwork.image(at: CGSize(width: 60, height: 60)))
    XCTAssertEqual(pixels(small), CoverImageStore.decodePixels(for: CGSize(width: 60, height: 60), scale: 3, aspect: 1))
    XCTAssertLessThan(pixels(small), pixels(big))
  }

  func testTheLockScreenAskingAgainDecodesNothing() throws {
    let artwork = NowPlayingInfoCenterHandler.coverArtwork(fullPath: try coverFile(), placeholder: placeholder)
    let first = artwork.image(at: CGSize(width: 400, height: 400))
    let again = artwork.image(at: CGSize(width: 400, height: 400))
    XCTAssertTrue(first === again, "the same rung is decoded once")
  }

  func testACoverThatIsGoneGivesThePlaceholder() {
    let artwork = NowPlayingInfoCenterHandler.coverArtwork(
      fullPath: folder.appendingPathComponent("gone.jpg").path,
      placeholder: placeholder
    )
    XCTAssertTrue(artwork.image(at: CGSize(width: 400, height: 400)) === placeholder)
  }

  /// The full player's radio picture is about the screen's width: asked at the size it is drawn, not
  /// the loader's 800 default. Its callers live in the app target, so this reads them.
  func testTheFullPlayerAsksForItsRadioPictureAtItsOwnSize() throws {
    let radios = try XCTUnwrap(AppSource.swiftFiles().first { $0.path == "Amperfy/Screens/ViewController/RadiosVC.swift" })
    let text = radios.lines.joined(separator: "\n")
    XCTAssertTrue(text.contains("image(for: src, side: CassetteImageLoader.playerSide)"), "the song on the air")
    XCTAssertTrue(text.contains("side: CGFloat = CassetteImageLoader.playerSide"), "a station's mark")
    let unsized = radios.lines.enumerated().filter {
      $0.element.range(of: #"CassetteImageLoader\.shared\.(image|cachedImage)\(for: src\)"#, options: .regularExpression) != nil
    }
    XCTAssertEqual(unsized.map { "RadiosVC.swift:\($0.offset + 1)" }, [], "ask at the frame's size")
  }
}
