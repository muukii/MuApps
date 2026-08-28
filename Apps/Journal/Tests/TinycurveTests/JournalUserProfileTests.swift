#if TINYCURVE_PROFILE && os(iOS)
  import Foundation
  import Testing

  @testable import Tinycurve

  @Suite("Current user profile state")
  @MainActor
  struct JournalUserProfileTests {

    @Test("The first load keeps one server snapshot and does not refetch automatically")
    func loadIfNeededRunsOnce() async {
      let serverImage = Data([1, 2, 3])
      let backend = UserProfileTestBackend(
        snapshot: JournalUserProfileSnapshot(imageData: serverImage, nickname: "Hiroshi")
      )
      let profile = JournalUserProfile(client: backend.client)

      await profile.loadIfNeeded()
      await profile.loadIfNeeded()

      #expect(profile.loadState == .loaded)
      #expect(profile.imageData == serverImage)
      #expect(profile.nickname == "Hiroshi")
      #expect(await backend.fetchCount == 1)
    }

    @Test("Concurrent initial loads wait for the same server snapshot")
    func concurrentInitialLoadsJoin() async {
      let serverProfile = JournalUserProfileSnapshot(
        imageData: Data([4, 5]),
        nickname: "Hiroshi"
      )
      let backend = UserProfileTestBackend(snapshot: serverProfile)
      let profile = JournalUserProfile(client: backend.client)
      await backend.suspendNextFetch()

      let settingsLoad = Task {
        await profile.loadIfNeeded()
        return profile.loadState
      }
      await backend.waitUntilFetchSuspends()

      let destinationLoad = Task {
        await profile.loadIfNeeded()
        return (profile.loadState, profile.nickname)
      }
      // Let the destination reach `loadIfNeeded` while the Settings request is
      // suspended. Without task coalescing it returns an empty/loading snapshot.
      await Task.yield()

      await backend.resumeFetch()

      #expect(await settingsLoad.value == .loaded)
      let destinationResult = await destinationLoad.value
      #expect(destinationResult.0 == .loaded)
      #expect(destinationResult.1 == "Hiroshi")
      #expect(await backend.fetchCount == 1)
    }

    @Test("Image saves and removal leave the nickname unchanged")
    func saveAndRemoveImagePreserveNickname() async {
      let backend = UserProfileTestBackend(
        snapshot: JournalUserProfileSnapshot(imageData: nil, nickname: "Hiroshi")
      )
      let profile = JournalUserProfile(client: backend.client)
      await profile.loadIfNeeded()

      let croppedImage = Data([4, 5, 6])
      #expect(await profile.save(imageData: croppedImage))
      #expect(profile.imageData == croppedImage)
      #expect(profile.nickname == "Hiroshi")
      #expect(
        await backend.snapshot
          == JournalUserProfileSnapshot(imageData: croppedImage, nickname: "Hiroshi")
      )

      #expect(await profile.removeImage())
      #expect(profile.imageData == nil)
      #expect(profile.nickname == "Hiroshi")
      #expect(
        await backend.snapshot
          == JournalUserProfileSnapshot(imageData: nil, nickname: "Hiroshi")
      )
    }

    @Test("Nickname saves trim surrounding whitespace and leave the image unchanged")
    func saveNicknamePreservesImage() async {
      let serverImage = Data([7, 8, 9])
      let backend = UserProfileTestBackend(
        snapshot: JournalUserProfileSnapshot(imageData: serverImage, nickname: nil)
      )
      let profile = JournalUserProfile(client: backend.client)
      await profile.loadIfNeeded()

      #expect(await profile.save(nickname: "  Hiroshi Kimura\n"))
      #expect(profile.nickname == "Hiroshi Kimura")
      #expect(profile.imageData == serverImage)
      #expect(
        await backend.snapshot
          == JournalUserProfileSnapshot(imageData: serverImage, nickname: "Hiroshi Kimura")
      )
      #expect(await backend.updates == [.nickname("Hiroshi Kimura")])
    }

    @Test("A whitespace-only nickname clears only the nickname field")
    func clearNickname() async {
      let serverImage = Data([10, 11])
      let backend = UserProfileTestBackend(
        snapshot: JournalUserProfileSnapshot(imageData: serverImage, nickname: "Hiroshi")
      )
      let profile = JournalUserProfile(client: backend.client)
      await profile.loadIfNeeded()

      #expect(await profile.save(nickname: " \n "))
      #expect(profile.nickname == nil)
      #expect(profile.imageData == serverImage)
      #expect(
        await backend.snapshot
          == JournalUserProfileSnapshot(imageData: serverImage, nickname: nil)
      )
      #expect(await backend.updates == [.nickname(nil)])
    }

    @Test("A failed nickname save preserves the last server profile")
    func failedNicknameSavePreservesProfile() async {
      let serverImage = Data([12, 13])
      let serverProfile = JournalUserProfileSnapshot(
        imageData: serverImage,
        nickname: "Previous"
      )
      let backend = UserProfileTestBackend(snapshot: serverProfile)
      let profile = JournalUserProfile(client: backend.client)
      await profile.loadIfNeeded()
      await backend.failNextUpdate(with: .operationFailed("Upload failed"))

      #expect(await profile.save(nickname: "Next") == false)
      #expect(profile.imageData == serverImage)
      #expect(profile.nickname == "Previous")
      #expect(profile.loadState == .loaded)
      #expect(profile.failure?.error == .operationFailed("Upload failed"))
      #expect(await backend.snapshot == serverProfile)
    }

    @Test("A transient reload failure preserves an already displayed profile")
    func failedReloadPreservesProfile() async {
      let serverProfile = JournalUserProfileSnapshot(
        imageData: Data([14, 15]),
        nickname: "Hiroshi"
      )
      let backend = UserProfileTestBackend(snapshot: serverProfile)
      let profile = JournalUserProfile(client: backend.client)
      await profile.loadIfNeeded()
      await backend.failNextFetch(with: .operationFailed("Refresh failed"))

      await profile.reload()

      #expect(profile.imageData == serverProfile.imageData)
      #expect(profile.nickname == serverProfile.nickname)
      #expect(profile.loadState == .loaded)
      #expect(profile.failure?.error == .operationFailed("Refresh failed"))
    }

    @Test("An unavailable iCloud account becomes a persistent availability state")
    func unavailableICloudAccount() async {
      let backend = UserProfileTestBackend(
        snapshot: JournalUserProfileSnapshot(imageData: nil, nickname: nil)
      )
      await backend.failNextFetch(with: .iCloudAccountUnavailable)
      let profile = JournalUserProfile(client: backend.client)

      await profile.loadIfNeeded()

      #expect(profile.loadState == .unavailable)
      #expect(profile.imageData == nil)
      #expect(profile.nickname == nil)
      #expect(profile.failure?.error == .iCloudAccountUnavailable)
    }

    @Test("A nickname mutation serializes every public profile update")
    func nicknameMutationSerializesProfileUpdates() async {
      let backend = UserProfileTestBackend(
        snapshot: JournalUserProfileSnapshot(imageData: nil, nickname: nil)
      )
      let profile = JournalUserProfile(client: backend.client)
      await profile.loadIfNeeded()
      await backend.suspendNextUpdate()

      let nicknameSave = Task { await profile.save(nickname: "Hiroshi") }
      await backend.waitUntilUpdateSuspends()

      #expect(profile.mutation == .savingNickname)
      #expect(await profile.save(imageData: Data([16])) == false)

      await backend.resumeUpdate()
      #expect(await nicknameSave.value)
      #expect(await backend.updates == [.nickname("Hiroshi")])
    }
  }

  /// Actor-backed CloudKit substitute used by profile state tests.
  private actor UserProfileTestBackend {

    private(set) var snapshot: JournalUserProfileSnapshot
    private(set) var fetchCount = 0
    private(set) var updates: [JournalUserProfileFieldUpdate] = []
    private var nextFetchError: JournalUserProfileError?
    private var nextUpdateError: JournalUserProfileError?
    private var shouldSuspendNextUpdate = false
    private var suspendedUpdateContinuation: CheckedContinuation<Void, Never>?
    private var suspensionWaiter: CheckedContinuation<Void, Never>?
    private var shouldSuspendNextFetch = false
    private var suspendedFetchContinuation: CheckedContinuation<Void, Never>?
    private var fetchSuspensionWaiter: CheckedContinuation<Void, Never>?

    init(snapshot: JournalUserProfileSnapshot) {
      self.snapshot = snapshot
    }

    nonisolated var client: JournalUserProfileClient {
      JournalUserProfileClient(
        fetch: { try await self.fetch() },
        update: { try await self.update($0) }
      )
    }

    func failNextFetch(with error: JournalUserProfileError) {
      nextFetchError = error
    }

    func failNextUpdate(with error: JournalUserProfileError) {
      nextUpdateError = error
    }

    func suspendNextFetch() {
      shouldSuspendNextFetch = true
    }

    func waitUntilFetchSuspends() async {
      guard suspendedFetchContinuation == nil else { return }
      await withCheckedContinuation { continuation in
        fetchSuspensionWaiter = continuation
      }
    }

    func resumeFetch() {
      suspendedFetchContinuation?.resume()
      suspendedFetchContinuation = nil
    }

    func suspendNextUpdate() {
      shouldSuspendNextUpdate = true
    }

    func waitUntilUpdateSuspends() async {
      guard suspendedUpdateContinuation == nil else { return }
      await withCheckedContinuation { continuation in
        suspensionWaiter = continuation
      }
    }

    func resumeUpdate() {
      suspendedUpdateContinuation?.resume()
      suspendedUpdateContinuation = nil
    }

    private func fetch() async throws -> JournalUserProfileSnapshot {
      fetchCount += 1
      if let nextFetchError {
        self.nextFetchError = nil
        throw nextFetchError
      }

      if shouldSuspendNextFetch {
        shouldSuspendNextFetch = false
        await withCheckedContinuation { continuation in
          suspendedFetchContinuation = continuation
          fetchSuspensionWaiter?.resume()
          fetchSuspensionWaiter = nil
        }
      }

      return snapshot
    }

    private func update(_ update: JournalUserProfileFieldUpdate) async throws {
      if let nextUpdateError {
        self.nextUpdateError = nil
        throw nextUpdateError
      }

      if shouldSuspendNextUpdate {
        shouldSuspendNextUpdate = false
        await withCheckedContinuation { continuation in
          suspendedUpdateContinuation = continuation
          suspensionWaiter?.resume()
          suspensionWaiter = nil
        }
      }

      updates.append(update)
      switch update {
      case .imageData(let imageData):
        snapshot = JournalUserProfileSnapshot(
          imageData: imageData,
          nickname: snapshot.nickname
        )
      case .nickname(let nickname):
        snapshot = JournalUserProfileSnapshot(
          imageData: snapshot.imageData,
          nickname: nickname
        )
      }
    }
  }
#endif
