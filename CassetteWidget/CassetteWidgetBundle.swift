//
//  CassetteWidgetBundle.swift
//  Cassette Player iOS fork: the Home Screen widget extension
//

import SwiftUI
import WidgetKit

// MARK: - CassetteWidgetBundle

@main
struct CassetteWidgetBundle: WidgetBundle {
  var body: some Widget {
    PlayingNowWidget()
  }
}
