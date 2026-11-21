import ProjectDescription

let tuist = Tuist(
  fullHandle: "muukii-app/MuApps",
  project: .tuist(
    compatibleXcodeVersions: .exact("27.2.0"),
    generationOptions: .options(
      optionalAuthentication: true,
      buildInsightsDisabled: true,
      testInsightsDisabled: true
    )
  )
)
