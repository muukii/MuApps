import CloudKitDataStack
import SwiftUI
import VerseLibrary

struct LibrarySyncSection: View {
  @Environment(VerseLibraryRuntime.self) private var library
  @State private var confirmsAccountChange = false
  @State private var resumeError: String?

  var body: some View {
    Section("iCloud Library") {
      LabeledContent("Status", value: status)
      if library.observation.pendingMutationCount > 0 {
        LabeledContent("Pending Changes", value: "\(library.observation.pendingMutationCount)")
      }
      if library.observation.pendingAssetTransferCount > 0 {
        LabeledContent(
          "Pending Media Transfers",
          value: "\(library.observation.pendingAssetTransferCount)"
        )
      }
      Button("Sync Now") { Task { await library.refresh() } }
        .disabled(library.observation.isSynchronizing)
      if case .accountChangeRequiresResolution(let change) = library.observation
        .transportAvailability
      {
        switch change {
        case .signOut:
          Text("Sign in to iCloud to resume syncing. Your local library remains available.")
        case .signIn, .switchAccounts:
          Button("Keep Library and Use This Account…") { confirmsAccountChange = true }
        }
      }
      if let error = resumeError ?? library.lastRefreshError
        ?? library.observation.latestError?.message
      {
        Text(error).font(.caption).foregroundStyle(.secondary)
      }
    }
    .confirmationDialog(
      "Use This iCloud Account?",
      isPresented: $confirmsAccountChange,
      titleVisibility: .visible
    ) {
      Button("Keep Library and Resume Sync") {
        Task {
          do {
            try await library.keepLibraryAndResumeAfterAccountChange()
            resumeError = nil
          } catch {
            resumeError = error.localizedDescription
          }
        }
      }
    } message: {
      Text(
        "The local library is kept. Pending changes will be sent to the currently signed-in Apple Account, and its library will be downloaded. Continue only if both accounts' content belongs in this library."
      )
    }
  }

  private var status: String {
    if library.observation.isSynchronizing {
      return "Syncing"
    }
    switch library.observation.transportAvailability {
    case .offline: return "Local Only"
    case .starting: return "Starting"
    case .available: return "Available"
    case .accountUnavailable: return "iCloud Unavailable"
    case .accountChangeRequiresResolution: return "Account Confirmation Required"
    case .degraded: return "Waiting to Retry"
    }
  }
}
