import UIKit

/// Hands a picture to the story editor of Instagram.
///
/// Instagram takes the picture from the general pasteboard once its URL opens:
/// https://developers.facebook.com/docs/instagram-platform/sharing-to-stories
@MainActor
enum InstagramStory {

  /// Meta's number for Dusklit, without which Instagram refuses the picture. It is no secret.
  private static let appID = "1334231508876611"

  static let url = URL(string: "instagram-stories://share?source_application=\(appID)")!

  /// Whether Instagram is on this device. The scheme is listed in the Info.plist for this.
  static var isAvailable: Bool {
    UIApplication.shared.canOpenURL(url)
  }

  /// Leaves the picture for Instagram, which has to be opened with `url` afterwards.
  ///
  /// It takes the place of what was copied before, so it goes away by itself and never
  /// reaches the other devices of the person.
  static func place(background jpeg: Data) {
    UIPasteboard.general.setItems(
      [["com.instagram.sharedSticker.backgroundImage": jpeg]],
      options: [.localOnly: true, .expirationDate: Date.now.addingTimeInterval(5 * 60)]
    )
  }
}
