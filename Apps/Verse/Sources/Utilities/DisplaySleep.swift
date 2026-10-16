//
//  DisplaySleep.swift
//  Verse
//

import Foundation

#if os(iOS)
import UIKit
#endif

/// Keeps the display awake while the user watches the app without touching
/// it, such as during live transcription.
@MainActor
enum DisplaySleep {

  #if os(macOS)
  /// The process activity that holds off idle display sleep while it exists.
  private static var activity: (any NSObjectProtocol)?
  #endif

  static func setPrevented(_ isPrevented: Bool) {
    #if os(macOS)
    if isPrevented, activity == nil {
      activity = ProcessInfo.processInfo.beginActivity(
        options: [.idleDisplaySleepDisabled, .userInitiated],
        reason: "Live transcription is recording"
      )
    } else if !isPrevented, let activity {
      ProcessInfo.processInfo.endActivity(activity)
      self.activity = nil
    }
    #else
    UIApplication.shared.isIdleTimerDisabled = isPrevented
    #endif
  }
}
