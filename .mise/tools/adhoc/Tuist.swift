import ProjectDescription

// Only the preview publisher connects to Tuist's hosted project.
let tuist = Tuist(
  fullHandle: Environment.previewProject.getString(default: ""),
  project: .tuist()
)
