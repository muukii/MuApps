import ProjectDescription

let tuist = Tuist(
  fullHandle: "muukii-app/MuApps",
  project: .tuist(
    generationOptions: .options(
      optionalAuthentication: true,
      buildInsightsDisabled: true,
      testInsightsDisabled: true
    )
  )
)
