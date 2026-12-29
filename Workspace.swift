import ProjectDescription

let workspace = Workspace(
  name: "MuApps",
  projects: [
    // Release-targeted apps.
    "apps/ios/AmbientLight",
    "apps/ios/BrightroomApp",
    "apps/ios/Farg",
    "apps/ios/Fil",
    "apps/ios/Journal",
    "apps/ios/Verse",
    "apps/ios/VoiceRecorder",

    // Active experiments. Archived experiments stay under Experiments but are
    // intentionally omitted from the generated workspace.
    "Experiments/AudioTimelinePlayground",
    "Experiments/CodexPet",
    "Experiments/ColorPlayground",
    "Experiments/HearAugment",
    "Experiments/HelloWorld",
    "Experiments/PhotoCarouselDemo",
    "Experiments/SafariReactor",
    "Experiments/TabLab",

    // Cross-app modules.
    "Shared",
  ]
)
