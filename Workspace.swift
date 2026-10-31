import ProjectDescription

let workspace = Workspace(
  name: "MuApps",
  projects: [
    // Release-targeted apps.
    "Apps/AmbientLight",
    "Apps/Farg",
    "Apps/Fil",
    "Apps/Journal",
    "Apps/Tone",
    "Apps/Verse",
    "Apps/VoiceRecorder",

    // Active experiments. Archived experiments stay under Experiments but are
    // intentionally omitted from the generated workspace.
    "Experiments/CodexPet",
    "Experiments/ColorPlayground",
    "Experiments/HearAugment",
    "Experiments/HelloWorld",
    "Experiments/SafariReactor",
    "Experiments/TabLab",
    "Experiments/ViewfinderLab",

    // Cross-app modules.
    "Shared",
  ]
)
