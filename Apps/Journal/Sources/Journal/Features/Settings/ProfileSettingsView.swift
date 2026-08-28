#if TINYCURVE_PROFILE && os(iOS)
  import ImageCropper
  import ImageIO
  import MuColor
  import PhotosUI
  import SwiftUI

  /// Settings destination for the current user's optional public profile identity.
  ///
  /// Nickname and photo writes are separate explicit actions because the crop
  /// screen confirms its image directly. `ImageCropper` owns only the reusable
  /// visual edit and square JPEG rendering.
  struct ProfileSettingsView: View {

    @Environment(JournalUserProfile.self) private var profile

    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var cropPresentation: ProfileImageCropPresentation?
    @State private var isPreparingSelectedPhoto = false
    @State private var isRemoveConfirmationPresented = false
    @State private var selectionFailureMessage: String?
    @State private var nicknameDraft = ""
    @State private var nicknameBaseline: String?
    @State private var hasInitializedNicknameDraft = false

    var body: some View {
      let photoActionTitle =
        profile.imageData == nil
        ? String(localized: "Choose Photo")
        : String(localized: "Change Photo")

      Form {
        ProfileOverviewSection(profile: profile)

        ProfileNicknameSection(
          nicknameDraft: $nicknameDraft,
          isSaveEnabled: canSaveNickname,
          onSave: saveNicknameIfPossible
        )

        Section {
          PhotosPicker(
            selection: $selectedPhotoItem,
            matching: .images,
            preferredItemEncoding: .current
          ) {
            Label(photoActionTitle, systemImage: "photo.badge.plus")
          }
          .disabled(profile.loadState != .loaded || profile.isBusy || isPreparingSelectedPhoto)

          if profile.imageData != nil {
            Button(role: .destructive) {
              isRemoveConfirmationPresented = true
            } label: {
              Label("Remove Photo", systemImage: "trash")
            }
            .disabled(profile.isBusy || isPreparingSelectedPhoto)
          }
        } header: {
          Text("Profile Photo")
        } footer: {
          Text(
            "Your profile photo is stored in Tinycurve's public CloudKit database and may be shown to other Tinycurve users."
          )
        }
        .settingsListRowBackground()
      }
      .scrollContentBackground(.hidden)
      .background(.background)
      .navigationTitle("Profile")
      .appInlineNavigationTitle()
      .toolbar {
        ToolbarItem(placement: .appTrailingAction) {
          Button {
            Task { await reloadProfile() }
          } label: {
            Image(systemName: "arrow.clockwise")
          }
          .disabled(profile.isBusy || isPreparingSelectedPhoto)
          .accessibilityLabel("Reload Profile")
        }
      }
      .overlay {
        if isPreparingSelectedPhoto {
          ProgressView("Preparing Photo")
            .padding()
            .background(.regularMaterial, in: .rect(cornerRadius: 12))
        }
      }
      .task {
        await profile.loadIfNeeded()
        synchronizeNicknameDraftIfUnmodified()
      }
      .onChange(of: selectedPhotoItem) { _, item in
        guard let item else { return }
        selectedPhotoItem = nil
        Task { await prepareCrop(from: item) }
      }
      .confirmationDialog(
        "Remove Profile Photo?",
        isPresented: $isRemoveConfirmationPresented,
        titleVisibility: .visible
      ) {
        Button("Remove Photo", role: .destructive) {
          Task { await profile.removeImage() }
        }
        Button("Cancel", role: .cancel) {}
      } message: {
        Text("This removes the photo from your public Tinycurve profile.")
      }
      .alert(
        "Profile Unavailable",
        isPresented: profileFailureIsPresented
      ) {
        Button("OK", role: .cancel) {
          profile.clearFailure()
        }
      } message: {
        Text(profile.failure?.message ?? "")
      }
      .alert(
        "Could Not Use Photo",
        isPresented: selectionFailureIsPresented
      ) {
        Button("OK", role: .cancel) {
          selectionFailureMessage = nil
        }
      } message: {
        Text(selectionFailureMessage ?? "")
      }
      .appFullScreenCover(item: $cropPresentation) { presentation in
        ProfileImageCropScreen(
          session: presentation.session,
          onCancel: { cropPresentation = nil },
          onSaved: { cropPresentation = nil }
        )
      }
    }

    private var normalizedNicknameDraft: String? {
      let trimmedNickname = nicknameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
      return trimmedNickname.isEmpty ? nil : trimmedNickname
    }

    private var canSaveNickname: Bool {
      hasInitializedNicknameDraft
        && profile.loadState == .loaded
        && !profile.isBusy
        && normalizedNicknameDraft != profile.nickname
    }

    private var profileFailureIsPresented: Binding<Bool> {
      Binding(
        get: { profile.failure != nil },
        set: { isPresented in
          if !isPresented {
            profile.clearFailure()
          }
        }
      )
    }

    private var selectionFailureIsPresented: Binding<Bool> {
      Binding(
        get: { selectionFailureMessage != nil },
        set: { isPresented in
          if !isPresented {
            selectionFailureMessage = nil
          }
        }
      )
    }

    private func saveNicknameIfPossible() {
      guard canSaveNickname else { return }
      Task {
        if await profile.save(nickname: nicknameDraft) {
          synchronizeNicknameDraftFromProfile()
        }
      }
    }

    @MainActor
    private func reloadProfile() async {
      await profile.reload()
      synchronizeNicknameDraftIfUnmodified()
    }

    private func synchronizeNicknameDraftIfUnmodified() {
      let baselineText = nicknameBaseline ?? ""
      guard !hasInitializedNicknameDraft || nicknameDraft == baselineText else { return }
      synchronizeNicknameDraftFromProfile()
    }

    private func synchronizeNicknameDraftFromProfile() {
      nicknameDraft = profile.nickname ?? ""
      nicknameBaseline = profile.nickname
      hasInitializedNicknameDraft = true
    }

    @MainActor
    private func prepareCrop(from item: PhotosPickerItem) async {
      guard !isPreparingSelectedPhoto else { return }
      isPreparingSelectedPhoto = true
      defer { isPreparingSelectedPhoto = false }

      do {
        guard let imageData = try await item.loadTransferable(type: Data.self) else {
          throw ProfileImageSelectionError.missingImageData
        }

        // Preserve the picker-provided bytes. This first cropper intentionally
        // does not rotate or normalize EXIF orientation metadata.
        let session = try ImageCropSession(imageData: imageData)
        cropPresentation = ProfileImageCropPresentation(session: session)
      } catch {
        selectionFailureMessage = String(
          localized: "The selected photo could not be prepared for cropping."
        )
      }
    }
  }

  /// Explicit nickname editor that keeps unsaved text separate from public state.
  private struct ProfileNicknameSection: View {

    @Environment(JournalUserProfile.self) private var profile

    @Binding var nicknameDraft: String
    let isSaveEnabled: Bool
    let onSave: @MainActor () -> Void

    var body: some View {
      Section {
        TextField("Nickname", text: $nicknameDraft)
          .textContentType(.nickname)
          .submitLabel(.done)
          .disabled(profile.loadState != .loaded || profile.isBusy)
          .onSubmit(onSave)

        Button(action: onSave) {
          if profile.mutation == .savingNickname {
            HStack {
              ProgressView()
              Text("Saving Nickname")
            }
          } else {
            Text("Save Nickname")
          }
        }
        .disabled(!isSaveEnabled)
      } header: {
        Text("Nickname")
      } footer: {
        Text(
          "Your nickname is stored in Tinycurve's public CloudKit database and may be shown to other Tinycurve users. Leave it blank and save to remove it."
        )
      }
      .settingsListRowBackground()
    }
  }

  /// Large preview and durable availability state shown above profile actions.
  private struct ProfileOverviewSection: View {

    let profile: JournalUserProfile

    var body: some View {
      Section {
        VStack(spacing: 16) {
          ZStack {
            ProfileImageAvatar(imageData: profile.imageData, diameter: 144)

            if profile.isReloading {
              Circle()
                .fill(.black.opacity(0.28))
                .frame(width: 144, height: 144)
              ProgressView()
                .tint(.white)
            }
          }

          if let nickname = profile.nickname {
            Text(nickname)
              .font(.headline)
              .multilineTextAlignment(.center)
          }

          switch profile.loadState {
          case .idle, .loading:
            ProgressView("Loading Profile")

          case .loaded:
            Group {
              if profile.imageData == nil && profile.nickname == nil {
                Text("Add a nickname or photo to create your Tinycurve profile.")
              } else {
                Text("This profile can identify you in collaborative Tinycurve features.")
              }
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)

          case .unavailable:
            Label(
              "Profiles require an available iCloud account.",
              systemImage: "icloud.slash"
            )
            .font(.footnote)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)

          case .failed:
            Label("The profile could not be loaded.", systemImage: "exclamationmark.triangle")
              .font(.footnote)
              .foregroundStyle(.secondary)
          }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
      }
      .settingsListRowBackground()
    }
  }

  /// iPhone and iPad crop presentation whose Save button performs the public upload.
  private struct ProfileImageCropScreen: View {

    @Environment(JournalUserProfile.self) private var profile

    let session: ImageCropSession
    let onCancel: @MainActor @Sendable () -> Void
    let onSaved: @MainActor @Sendable () -> Void

    @State private var isRenderingCrop = false
    @State private var renderingFailureMessage: String?

    var body: some View {
      NavigationStack {
        ZStack {
          Color.black
            .ignoresSafeArea()

          ImageCropEditor(session: session)
            .padding(24)

          if isRenderingCrop || profile.mutation == .savingImage {
            Color.black.opacity(0.24)
              .ignoresSafeArea()
            ProgressView("Saving")
              .tint(.white)
              .foregroundStyle(.white)
              .padding()
              .background(.regularMaterial, in: .rect(cornerRadius: 12))
          }
        }
        .navigationTitle("Crop Profile Photo")
        .appInlineNavigationTitle()
        .toolbar {
          ToolbarItem(placement: .cancellationAction) {
            Button("Cancel", action: onCancel)
              .disabled(profile.isBusy || isRenderingCrop)
          }

          ToolbarItem(placement: .confirmationAction) {
            Button("Save") {
              Task { await saveCrop() }
            }
            // Brightroom loads its document asynchronously. Keep the public
            // CloudKit action unavailable until a valid square crop has reached
            // the app-owned session.
            .disabled(profile.isBusy || isRenderingCrop || !session.isEditorReady)
          }
        }
      }
      .frame(minWidth: 420, minHeight: 520)
      .interactiveDismissDisabled(profile.isBusy || isRenderingCrop)
      .alert(
        "Could Not Save Profile Image",
        isPresented: cropFailureIsPresented
      ) {
        Button("OK", role: .cancel) {
          renderingFailureMessage = nil
          profile.clearFailure()
        }
      } message: {
        Text(renderingFailureMessage ?? profile.failure?.message ?? "")
      }
    }

    private var cropFailureIsPresented: Binding<Bool> {
      Binding(
        get: { renderingFailureMessage != nil || profile.failure != nil },
        set: { isPresented in
          if !isPresented {
            renderingFailureMessage = nil
            profile.clearFailure()
          }
        }
      )
    }

    @MainActor
    private func saveCrop() async {
      guard isRenderingCrop == false else { return }

      isRenderingCrop = true
      defer { isRenderingCrop = false }

      do {
        // Rendering and CloudKit upload happen only after this explicit Save.
        // Cancelling PhotosPicker or this editor never publishes public data.
        let jpegData = try await session.renderJPEG(pixelLength: 512, quality: 0.9)
        if await profile.save(imageData: jpegData) {
          onSaved()
        }
      } catch {
        renderingFailureMessage = String(
          localized: "The cropped profile image could not be rendered."
        )
      }
    }
  }

  /// Circular rendering of a saved square profile JPEG.
  struct ProfileImageAvatar: View {

    let imageData: Data?
    let diameter: CGFloat

    var body: some View {
      Group {
        if let image = decodedImage {
          Image(decorative: image, scale: 1, orientation: .up)
            .resizable()
            .aspectRatio(contentMode: .fill)
        } else {
          ZStack {
            Circle()
              .fill(.quaternary)
            Image(systemName: "person.fill")
              .font(.system(size: diameter * 0.46))
              .foregroundStyle(.secondary)
          }
        }
      }
      .frame(width: diameter, height: diameter)
      .clipShape(Circle())
      .overlay {
        Circle()
          .stroke(.primary.opacity(0.12), lineWidth: 1)
      }
      .accessibilityHidden(true)
    }

    private var decodedImage: CGImage? {
      guard let imageData,
        let source = CGImageSourceCreateWithData(imageData as CFData, nil)
      else {
        return nil
      }
      return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }
  }

  /// One full-screen crop edit selected from PhotosPicker.
  private struct ProfileImageCropPresentation: Identifiable {
    let id = UUID()
    let session: ImageCropSession
  }

  /// Local selection failure before a crop session can be created.
  private enum ProfileImageSelectionError: Error {
    case missingImageData
  }

  #if DEBUG
    #Preview("Profile — Nickname") {
      // Storybook launches this source preview outside `RootView`, so install
      // the same adaptive palette boundary that production supplies above it.
      PrimaryContainer(accentColor: .default) {
        NavigationStack {
          ProfileSettingsView()
        }
      }
      .environment(
        JournalUserProfile(
          client: .preview(nickname: "Hiroshi")
        )
      )
    }
  #endif
#endif
