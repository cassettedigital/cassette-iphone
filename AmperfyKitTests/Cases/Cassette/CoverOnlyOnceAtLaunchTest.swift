//
//  CoverOnlyOnceAtLaunchTest.swift
//  AmperfyKitTests (Cassette fork)
//
//  Board #1378 (BUG-1278): Home's covers were fetched again on every launch although every one
//  was on the phone. The downloader is made the moment Home's first cell asks for its cover, and
//  the "only once" check was installed by a task that ran after that first ask, so the ask went
//  through unchecked. A real DownloadManager on an in-memory library, asked exactly the way
//  MetaManager and Home ask: initialize, start, and at once a cover that is already here.
//

@testable import AmperfyKit
import CoreData
import XCTest

@MainActor
final class CoverOnlyOnceAtLaunchTest: XCTestCase {
  func testACoverOnThePhoneIsNotFetchedWhenAskedTheMomentTheDownloaderIsMade() async throws {
    let cdHelper = CoreDataHelper()
    let library = cdHelper.createSeededStorage()
    let account = library.getAccount(info: TestAccountInfo.create1())
    let storage = PersistentStorage(coreDataManager: MOCK_CoreDataManager(
      persistentContainer: cdHelper.persistentContainer
    ))
    let asyncStorage = storage.async
    let delegate = HeldCoverDelegate()
    defer { delegate.letAllGo() }
    let requestManager = DownloadRequestManager(
      accountObjectId: account.managedObject.objectID,
      storage: asyncStorage,
      getDownloadDelegateCB: { delegate }
    )
    let manager = DownloadManager(
      name: "CoverOnlyOnceAtLaunchTest",
      storage: asyncStorage,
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
    defer { manager.stop() }

    func cover(_ id: String, _ status: ImageStatus) -> Artwork {
      let artwork = library.createArtwork(account: account)
      artwork.remoteInfo = ArtworkRemoteInfo(id: id, type: "album")
      artwork.status = status
      return artwork
    }
    let onThePhone = cover("on-the-phone", .CustomImage)
    let notYet = cover("not-yet", .NotChecked)
    library.saveContext()

    // MetaManager's rule under the default "only once": a cover already here is never asked again.
    let onlyOnce: PreDownloadIsValidCB = { infos in
      let kept = try? await asyncStorage.performAndGet { companion in
        infos.filter { info in
          let artwork = Artwork(
            managedObject: companion.context.object(with: info.objectId) as! ArtworkMO
          )
          return artwork.status == .NotChecked || artwork.status == .FetchError
        }
      }
      return kept ?? []
    }

    // The launch, in MetaManager's and Home's order, with nothing in between.
    manager.initialize(
      urlSession: URLSession(configuration: .default, delegate: manager, delegateQueue: nil),
      validationCB: onlyOnce
    )
    manager.start()
    manager.download(object: onThePhone)
    try await Task.sleep(nanoseconds: 600_000_000)

    XCTAssertEqual(delegate.started, [], "a cover on the phone is not fetched again")
    let rows: NSFetchRequest<DownloadMO> = DownloadMO.fetchRequest()
    XCTAssertEqual(
      try cdHelper.persistentContainer.viewContext.count(for: rows),
      0,
      "and no request is written for it"
    )

    // The check is in place, not in the way: a cover the phone doesn't have yet is still fetched.
    manager.download(object: notYet)
    for _ in 0 ..< 100 where delegate.started.isEmpty {
      try await Task.sleep(nanoseconds: 20_000_000)
    }
    XCTAssertEqual(delegate.started, ["not-yet"])
  }
}
