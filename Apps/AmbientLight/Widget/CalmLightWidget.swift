import SwiftUI
import WidgetKit

@main
struct CalmLightWidgetBundle: WidgetBundle {
  var body: some Widget {
    SkyLightWidget()
  }
}

/// The light of the sky on the Home Screen, with nothing else on it.
struct SkyLightWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: SharedSky.widgetKind, provider: SkyLightProvider()) { entry in
      SkyLightWidgetView(entry: entry)
    }
    .contentMarginsDisabled()
    .configurationDisplayName("Sky Light")
    .description("The light of the sky above you, right now.")
    .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
  }
}

private struct SkyLightWidgetView: View {

  let entry: SkyLightEntry

  var body: some View {
    Group {
      if let light = entry.light {
        Image(light, scale: entry.scale, label: Text(entry.summary))
          .resizable()
          .interpolation(.high)
          // A tinted or clear Home Screen keeps the light and shadow, in its own color.
          .widgetAccentedRenderingMode(.accentedDesaturated)
      } else {
        Color.black
      }
    }
    .containerBackground(.black, for: .widget)
  }
}
