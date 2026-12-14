//
//  CassetteCloud.swift
//  AmperfyKit
//
//  cassette (board #1493, 2026-12-14).
//

import Foundation

/// The cloud's one address. Every call the app makes to the website, and every link it hands a person, starts here.
///
/// The bare cassette.digital answers every request with a redirect to www first: one more round trip on every
/// call (86-131 ms each on the 12-10 audit, about 16 calls a launch, more on a phone's cellular), and a redirected
/// POST can lose its body. So the app asks www directly, and links a person opens or shares say www too (founder,
/// 2026-11-10: the address is always written www.cassette.digital).
///
/// Held two ways: CassetteCloudAddressTest fails on a bare-domain address anywhere in the app's source, and the
/// speed check (BuildTools/ios-speed) fails on any call that reaches the bare domain.
public enum CassetteCloud {
  /// "https://www.cassette.digital", with no trailing slash.
  public static let base = "https://www.cassette.digital"

  /// The address of a path on the website ("/api/sync/home").
  public static func url(_ path: String) -> URL? { URL(string: base + path) }
}
