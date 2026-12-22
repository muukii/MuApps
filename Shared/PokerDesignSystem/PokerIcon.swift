import SwiftUI

public enum PokerIcon: String, CaseIterable, Sendable {
  case back = "arrow.left"
  case reveal = "eye"
  case settings = "gearshape"
  case shop = "bag"
  case home = "house"
  case profile = "person"
  case addFriend = "person.fill.badge.plus"
  case help = "questionmark.circle"
  case raise = "arrow.up"
  case experience = "chevron.up.2"
  case verified = "checkmark.seal.fill"

  public var image: Image { Image(systemName: rawValue) }
}
