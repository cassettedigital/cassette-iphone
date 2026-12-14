//
//  SettingsDecodeOnceTest.swift
//  AmperfyKitTests (Cassette fork)
//
//  Board #1495: every read of the settings decoded their JSON again, and every read of an
//  account's settings hashed its password again, in every list row and cover refresh. Now each
//  value is decoded once for the bytes it is stored as, and a write is still seen at once.
//

@testable import AmperfyKit
import XCTest

final class SettingsDecodeOnceTest: XCTestCase {
  private let userKey = PersistentStorage.UserDefaultsKey.SettingsUser.rawValue
  private let accountKey = PersistentStorage.UserDefaultsKey.SettingsAccount.rawValue

  func testAThousandReadsOfTheUserSettingsDecodeThemOnce() {
    let saved = UserDefaults.standard.data(forKey: userKey)
    defer { UserDefaults.standard.set(saved, forKey: userKey) }
    var settings = AmperfySettings()
    var user = settings.user
    user.isShowDetailedInfo = !user.isShowDetailedInfo
    settings.user = user

    let before = AmperfySettings.userCache.decodes
    for _ in 0 ..< 1000 { _ = settings.user.isShowDetailedInfo }
    XCTAssertLessThanOrEqual(AmperfySettings.userCache.decodes - before, 1, "one decode, not 1000")

    // A write, from this copy or any other, is what the next read sees.
    let flipped = !settings.user.isShowDetailedInfo
    var other = AmperfySettings()
    var changed = other.user
    changed.isShowDetailedInfo = flipped
    other.user = changed
    XCTAssertEqual(settings.user.isShowDetailedInfo, flipped)
  }

  func testAThousandReadsOfTheAccountSettingsDecodeThemOnce() {
    let saved = SecureSettingsStore.data(forKey: accountKey)
    defer { SecureSettingsStore.setData(saved, forKey: accountKey) }
    var settings = AmperfySettings()
    var accounts = AccountSettings()
    accounts.login(LoginCredentials(
      serverUrl: "http://127.0.0.1:4533",
      username: "decode-once",
      password: "a password hashed on every read before",
      backendApi: .subsonic
    ))
    settings.accounts = accounts

    let before = AmperfySettings.accountsCache.decodes
    for _ in 0 ..< 1000 {
      _ = settings.accounts.activeSetting.read.loginCredentials?.username
    }
    XCTAssertLessThanOrEqual(AmperfySettings.accountsCache.decodes - before, 1, "one decode, not 1000")
    XCTAssertEqual(settings.accounts.activeSetting.read.loginCredentials?.username, "decode-once")

    var next = settings.accounts
    next.login(LoginCredentials(
      serverUrl: "http://127.0.0.1:4533",
      username: "written-after",
      password: "x",
      backendApi: .subsonic
    ))
    settings.accounts = next
    XCTAssertEqual(settings.accounts.activeSetting.read.loginCredentials?.username, "written-after")
  }
}
