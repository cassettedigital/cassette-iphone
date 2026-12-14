//
//  CoreDataVersionLookupTest.swift
//  AmperfyKitTests (Cassette fork)
//
//  Board #1494: every launch asked which model version the phone's store was written with by
//  loading the 55 model versions oldest first, so a store on the current version loaded all of
//  them before Home could draw. Now the newest is asked first.
//

@testable import AmperfyKit
import CoreData
import XCTest

final class CoreDataVersionLookupTest: XCTestCase {
  private var folder: URL!

  override func setUpWithError() throws {
    folder = FileManager.default.temporaryDirectory
      .appendingPathComponent("version-lookup-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  }

  override func tearDownWithError() throws {
    try? FileManager.default.removeItem(at: folder)
  }

  /// The metadata of a real SQLite store written with `model`.
  private func storeMetadata(_ model: NSManagedObjectModel, _ name: String) throws -> [String: Any] {
    let url = folder.appendingPathComponent("\(name).sqlite")
    let coordinator = NSPersistentStoreCoordinator(managedObjectModel: model)
    let store = try coordinator.addPersistentStore(
      ofType: NSSQLiteStoreType, configurationName: nil, at: url, options: nil
    )
    try coordinator.remove(store)
    return try NSPersistentStoreCoordinator.metadataForPersistentStore(
      ofType: NSSQLiteStoreType, at: url, options: nil
    )
  }

  private func model(_ version: CoreDataMigrationVersion) -> NSManagedObjectModel {
    NSManagedObjectModel.managedObjectModel(forResource: version.rawValue)
  }

  func testAStoreOnTheCurrentVersionIsKnownWithOneModelLoaded() throws {
    let metadata = try storeMetadata(model(.current), "current")
    var loads = 0
    let found = CoreDataMigrationVersion.compatibleVersionForStoreMetadata(metadata) {
      loads += 1
      return self.model($0)
    }
    XCTAssertEqual(found, .current)
    XCTAssertEqual(loads, 1, "one model, not all \(CoreDataMigrationVersion.allCases.count)")
  }

  /// Every older store gets the answer the oldest-first walk gave: v43, v44 and v45 share a schema,
  /// and a store on any of them must still run the steps after v43.
  func testEveryOlderStoreGetsTheSameAnswerAsBefore() throws {
    for version in CoreDataMigrationVersion.allCases {
      let metadata = try storeMetadata(model(version), version.rawValue.replacingOccurrences(of: " ", with: "-"))
      let before = CoreDataMigrationVersion.allCases.first {
        model($0).isConfiguration(withName: nil, compatibleWithStoreMetadata: metadata)
      }
      XCTAssertEqual(
        CoreDataMigrationVersion.compatibleVersionForStoreMetadata(metadata),
        before,
        "a store written with \(version.rawValue)"
      )
    }
  }
}
