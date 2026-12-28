import ProjectDescription

let workspace = Workspace(
  name: "MuApps",
  projects: [
    // Release-targeted apps.
    "Apps/AmbientLight",
    "Apps/BrightroomApp",
    "Apps/Farg",
    "Apps/Fil",
    "Apps/Journal",
    "Apps/Verse",
    "Apps/VoiceRecorder",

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
