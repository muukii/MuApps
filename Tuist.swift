import ProjectDescription

let tuist = Tuist(
  fullHandle: "muukii-app/MuApps",
  project: .tuist(
    compatibleXcodeVersions: ["27.2.0", "27.3.0"],
    generationOptions: .options(
      optionalAuthentication: true,
      buildInsightsDisabled: true,
      testInsightsDisabled: true
    )
  )
)
