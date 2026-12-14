//
//  CassetteCloudAddressTest.swift
//  AmperfyKitTests (Cassette fork)
//
//  Board #1493 (2026-12-14): the app asks the cloud at www only. The bare cassette.digital answers every call
//  with a redirect to www first, one more round trip each (86-131 ms on the 12-10 audit, about 16 calls a
//  launch). The speed check (BuildTools/ios-speed) catches a call that reaches the bare domain at run time;
//  this catches the address in the source, before anything runs.
//

@testable import AmperfyKit
import XCTest

// MARK: - AppSource

/// The app's own Swift source, read from this checkout (tests run on a simulator, which sees the Mac's disk).
/// For guards that hold a rule across every file rather than one function.
enum AppSource {
  /// The repository folder: this file is AmperfyKitTests/Cases/Cassette/<name>.swift.
  static let root = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent()
    .resolvingSymlinksInPath()

  /// Every Swift file in the app and AmperfyKit, as (path from the repository folder, lines).
  static func swiftFiles() throws -> [(path: String, lines: [String])] {
    var out: [(String, [String])] = []
    for dir in ["Amperfy", "AmperfyKit"] {
      let base = root.appendingPathComponent(dir)
      guard let walk = FileManager.default.enumerator(at: base, includingPropertiesForKeys: nil) else { continue }
      for case let file as URL in walk where file.pathExtension == "swift" {
        let text = try String(contentsOf: file, encoding: .utf8)
        let path = String(file.resolvingSymlinksInPath().path.dropFirst(root.path.count + 1))
        out.append((path, text.components(separatedBy: "\n")))
      }
    }
    return out
  }

  /// Lines matching `pattern` (a regular expression) outside `//` comments, as "path:line", skipping `except`.
  static func offenders(matching pattern: String, except: Set<String> = []) throws -> [String] {
    var hits: [String] = []
    for file in try swiftFiles() where !except.contains(file.path) {
      for (n, line) in file.lines.enumerated() {
        if line.trimmingCharacters(in: .whitespaces).hasPrefix("//") { continue }
        if line.range(of: pattern, options: .regularExpression) != nil { hits.append("\(file.path):\(n + 1)") }
      }
    }
    return hits
  }
}

// MARK: - CassetteCloudAddressTest

final class CassetteCloudAddressTest: XCTestCase {
  func testTheCloudIsAskedAtWww() {
    XCTAssertEqual(CassetteCloud.base, "https://www.cassette.digital")
    XCTAssertEqual(CassetteCloud.url("/api/sync/home")?.host, "www.cassette.digital")
    XCTAssertEqual(CassetteCloud.url("/api/sync/home")?.path, "/api/sync/home")
  }

  func testTheSourceFindsTheApp() throws {
    let files = try AppSource.swiftFiles()
    XCTAssertGreaterThan(files.count, 200, "the scan reads the app's source from \(AppSource.root.path)")
    XCTAssertTrue(files.contains { $0.path == "AmperfyKit/Cassette/CassetteCloud.swift" })
  }

  func testNoAddressOnTheBareDomain() throws {
    let hits = try AppSource.offenders(matching: #"https?://cassette\.digital"#)
    XCTAssertEqual(hits, [], "ask the cloud through CassetteCloud (www): the bare domain redirects every call first")
  }
}
