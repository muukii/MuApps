import ProjectDescription

let tuist = Tuist(
  fullHandle: "muukii-app/MuApps",
  project: .tuist(
    compatibleXcodeVersions: .upToNextMajor("27.0.0"),
    generationOptions: .options(
      optionalAuthentication: true,
      buildInsightsDisabled: true,
      testInsightsDisabled: true
    )
  )
)
