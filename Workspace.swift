import ProjectDescription

let workspace = Workspace(
  name: "MuApps",
  projects: [
    // Release-targeted apps.
    "Apps/AmbientLight/ios",
    "Apps/BrightroomApp/ios",
    "Apps/Farg/ios",
    "Apps/Fil/ios",
    "Apps/Journal/ios",
    "Apps/Mood/ios",
    "Apps/Verse/ios",
    "Apps/VoiceRecorder/ios",

    // Active experiments. Archived experiments stay under Experiments but are
    // intentionally omitted from the generated workspace.
    "Experiments/AudioTimelinePlayground",
    "Experiments/ChatGPTPlanDemo",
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
