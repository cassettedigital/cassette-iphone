//
//  CoverQueueTest.swift
//  AmperfyKitTests (Cassette fork)
//
//  Board #1337 (BUG-1250): the cover on screen goes first, no cover is fetched twice, and a
//  cover the server says it doesn't have isn't asked for again this run. A real DownloadManager
//  on an in-memory library; the delegate holds each fetch open so the line can be read.
//

@testable import AmperfyKit
import CoreData
import XCTest

// MARK: - HeldCoverDelegate

/// Records the order fetches start in and holds each one until the test lets it go.
final class HeldCoverDelegate: DownloadManagerDelegate, @unchecked Sendable {
  private let lock = NSLock()
  private var _started = [String]()
  private var gates = [CheckedContinuation<(), Never>]()
  /// Ids whose fetch hands back a file that the server's answer says holds nothing.
  var nothingAt = Set<String>()
  let fileWithNothing: URL

  init() {
    self.fileWithNothing = FileManager.default.temporaryDirectory
      .appendingPathComponent("cover-queue-nothing-\(UUID().uuidString).xml")
    try? Data("<error code=\"70\"/>".utf8).write(to: fileWithNothing)
  }

  var started: [String] { lock.withLock { _started } }

  var requestPredicate: NSPredicate { DownloadMO.onlyArtworksPredicate }
  var parallelDownloadsCount: Int { 2 }
  var newestAskFirst: Bool { true }

  func prepareDownload(
    downloadInfo: DownloadElementInfo,
    storage: AsyncCoreDataAccessWrapper
  ) async throws
    -> URL {
    let id = try await storage.performAndGet { companion in
      Artwork(managedObject: companion.context.object(with: downloadInfo.objectId) as! ArtworkMO)
        .id
    }
    lock.withLock { _started.append(id) }
    if nothingAt.contains(id) { return fileWithNothing }
    await withCheckedContinuation { gate in
      lock.withLock { gates.append(gate) }
    }
    throw DownloadError.fetchFailed
  }

  /// Lets the oldest held fetch end. Returns false when none is held.
  @discardableResult
  func letOneGo() -> Bool {
    let gate: CheckedContinuation<(), Never>? = lock.withLock {
      gates.isEmpty ? nil : gates.removeFirst()
    }
    gate?.resume()
    return gate != nil
  }

  func letAllGo() { while letOneGo() {} }

  func validateDownloadedData(fileURL: URL?, downloadURL: URL?) -> ResponseError? {
    guard let downloadURL, downloadURL == fileWithNothing else { return nil }
    return ResponseError(type: .api, statusCode: 70, message: "Artwork not found")
  }

  func saysNothingThere(_ error: ResponseError) -> Bool { error.statusCode == 70 }

  func completedDownload(
    downloadInfo: DownloadElementInfo,
    fileURL: URL,
    fileMimeType: String?,
    storage: AsyncCoreDataAccessWrapper
  ) async {}

  func failedDownload(
    downloadInfo: DownloadElementInfo,
    storage: AsyncCoreDataAccessWrapper
  ) async {}
}

// MARK: - CoverQueueTest

@MainActor
final class CoverQueueTest: XCTestCase {
  var cdHelper: CoreDataHelper!
  var library: LibraryStorage!
  var account: Account!
  var delegate: HeldCoverDelegate!
  var manager: DownloadManager!

  override func setUp() async throws {
    cdHelper = CoreDataHelper()
    library = cdHelper.createSeededStorage()
    account = library.getAccount(info: TestAccountInfo.create1())
    let storage = PersistentStorage(coreDataManager: MOCK_CoreDataManager(
      persistentContainer: cdHelper.persistentContainer
    ))
    let delegate = HeldCoverDelegate()
    self.delegate = delegate
    let requestManager = DownloadRequestManager(
      accountObjectId: account.managedObject.objectID,
      storage: storage.async,
      getDownloadDelegateCB: { delegate }
    )
    manager = DownloadManager(
      name: "CoverQueueTest",
      storage: storage.async,
      requestManager: requestManager,
      getDownloadDelegateCB: { delegate },
      eventLogger: EventLogger(storage: storage),
      settings: storage.settings,
      networkMonitor: MOCK_NetworkMonitor(),
      notificationHandler: EventNotificationHandler(),
      urlCleanser: MOCK_BackendApi(),
      limitCacheSize: false,
      isFailWithPopupError: false
    )
    manager.initialize(
      urlSession: URLSession(configuration: .default, delegate: manager, delegateQueue: nil),
      validationCB: nil
    )
    manager.start()
    try await Task.sleep(nanoseconds: 100_000_000)
  }

  override func tearDown() async throws {
    delegate.letAllGo()
    manager.stop()
    try? FileManager.default.removeItem(at: delegate.fileWithNothing)
  }

  private func covers(_ ids: [String]) -> [Artwork] {
    let made = ids.map { id -> Artwork in
      let artwork = library.createArtwork(account: account)
      artwork.remoteInfo = ArtworkRemoteInfo(id: id, type: "album")
      artwork.status = .NotChecked
      return artwork
    }
    library.saveContext()
    return made
  }

  /// Waits (up to two seconds) until `count` fetches have started.
  private func waitForStarts(_ count: Int) async throws {
    for _ in 0 ..< 100 where delegate.started.count < count {
      try await Task.sleep(nanoseconds: 20_000_000)
    }
  }

  private func ask(_ artwork: Artwork) async throws {
    manager.download(object: artwork)
    try await Task.sleep(nanoseconds: 150_000_000)
  }

  private func downloadRows(for artwork: Artwork) throws -> Int {
    let request: NSFetchRequest<DownloadMO> = DownloadMO.fetchRequest()
    request.predicate = NSPredicate(
      format: "%K == %@",
      #keyPath(DownloadMO.id),
      artwork.uniqueID
    )
    return try cdHelper.persistentContainer.viewContext.count(for: request)
  }

  func testTheCoverAskedForNowGoesAheadOfTheShelvesAskedBefore() async throws {
    let all = covers(["shelf-1", "shelf-2", "shelf-3", "shelf-4", "on-screen"])
    for artwork in all { try await ask(artwork) }
    try await waitForStarts(2)
    XCTAssertEqual(Set(delegate.started), ["shelf-1", "shelf-2"], "two at a time")

    delegate.letOneGo()
    try await waitForStarts(3)
    XCTAssertEqual(delegate.started.last, "on-screen", "the newest ask takes the next slot")

    delegate.letOneGo()
    try await waitForStarts(4)
    XCTAssertEqual(delegate.started.last, "shelf-4", "then the rest, newest first")
    delegate.letOneGo()
    try await waitForStarts(5)
    XCTAssertEqual(delegate.started.last, "shelf-3")
  }

  func testAnAskForACoverAlreadyInLineMovesItToTheFront() async throws {
    let all = covers(["a", "b", "c", "d", "e"])
    for artwork in all { try await ask(artwork) }
    try await waitForStarts(2)
    try await ask(all[2]) // c, asked again from the screen

    delegate.letOneGo()
    try await waitForStarts(3)
    XCTAssertEqual(delegate.started.last, "c")
    delegate.letAllGo()
    try await waitForStarts(5)
    delegate.letAllGo()
    try await waitForStarts(5)
    XCTAssertEqual(delegate.started.sorted(), ["a", "b", "c", "d", "e"], "each id once")
  }

  func testManySurfacesAskingAtOnceFetchTheCoverOnce() async throws {
    let cover = covers(["together"])[0]
    for _ in 0 ..< 6 { manager.download(object: cover) }
    try await waitForStarts(1)
    try await Task.sleep(nanoseconds: 300_000_000)
    for _ in 0 ..< 3 { manager.download(object: cover) } // asked again while it's on its way
    try await Task.sleep(nanoseconds: 300_000_000)

    XCTAssertEqual(delegate.started, ["together"], "one fetch")
    XCTAssertEqual(try downloadRows(for: cover), 1, "one request written")
  }

  func testACoverTheServerSaysItDoesntHaveIsNotAskedForAgain() async throws {
    let cover = covers(["no-photo"])[0]
    delegate.nothingAt = ["no-photo"]
    try await ask(cover)
    try await waitForStarts(1)
    let failed: NSFetchRequest<DownloadMO> = DownloadMO.fetchRequest()
    failed.predicate = NSPredicate(format: "%K != nil", #keyPath(DownloadMO.errorDate))
    for _ in 0 ..< 50 {
      if try cdHelper.persistentContainer.viewContext.count(for: failed) > 0 { break }
      try await Task.sleep(nanoseconds: 40_000_000)
    }
    XCTAssertEqual(
      try cdHelper.persistentContainer.viewContext.count(for: failed),
      1,
      "the server's answer came back"
    )
    try await Task.sleep(nanoseconds: 300_000_000)

    try await ask(cover)
    try await ask(cover)
    try await Task.sleep(nanoseconds: 300_000_000)
    XCTAssertEqual(delegate.started, ["no-photo"], "asked once this run")
  }
}
