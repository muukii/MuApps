import AVFoundation
import AppUIComponents
import CaptureAudio
import CaptureBauhaus
import CaptureDoodle
import CapturePhoto
import CaptureSuggestions
import CloudKit
import CoreLocation
import CoreTransferable
import JournalIntents
import JournalVault
import MuColor
import OSLog
import Photos
import PhotosUI
import ScrollEdgeEffect
import SwiftUI
import TypedIdentifier
import UniformTypeIdentifiers
import WidgetKit

#if canImport(UIKit)
  import UIKit
#elseif canImport(AppKit)
  import AppKit
#endif

private let photoLibraryImportLog = Logger(
  subsystem: "app.muukii.journal", category: "PhotoLibraryImport")

private let homeDropImportLog = Logger(
  subsystem: "app.muukii.journal", category: "HomeDropImport")

struct CreationView: View {

  /// Stable Vault identity that owns the local unpublished-draft archive.
  private let vaultID: VaultID?
  @Binding private var systemCaptureRequest: JournalCaptureRequest?
  @Binding private var selectedHomeContentKind: JournalVault.Card.Kind?
  private let onChangeVault: (@MainActor @Sendable () -> Void)?
  private let onSelectVaultForSystemCapture: @MainActor @Sendable (VaultID) async -> Bool
  private let onSystemCaptureFailure: @MainActor @Sendable (String) -> Void

  @Environment(JournalNotificationCenter.self) private var notifications
  @Environment(JournalVaultRuntime.self) private var vaultRuntime
  @Environment(\.scenePhase) private var scenePhase

  init(
    vaultID: VaultID? = nil,
    systemCaptureRequest: Binding<JournalCaptureRequest?> = .constant(nil),
    selectedHomeContentKind: Binding<JournalVault.Card.Kind?> = .constant(nil),
    onChangeVault: (@MainActor @Sendable () -> Void)? = nil,
    onSelectVaultForSystemCapture: @escaping @MainActor @Sendable (VaultID) async -> Bool = { _ in
      false
    },
    onSystemCaptureFailure: @escaping @MainActor @Sendable (String) -> Void = { _ in }
  ) {
    self.vaultID = vaultID
    _systemCaptureRequest = systemCaptureRequest
    _selectedHomeContentKind = selectedHomeContentKind
    _isRestoringComposerDrafts = State(initialValue: vaultID != nil)
    self.onChangeVault = onChangeVault
    self.onSelectVaultForSystemCapture = onSelectVaultForSystemCapture
    self.onSystemCaptureFailure = onSystemCaptureFailure
  }

  @AppStorage(JournalDefaults.shouldAttachLocationToNewCards)
  private var shouldAttachLocationToNewCards: Bool = true

  @State private var composerState = CreationComposerSession()
  @State private var composerDraftAutosaver = CreationComposerDraftAutosaver()
  @State private var isRestoringComposerDrafts = false
  @State private var savedEntryEditSession: SavedEntryEditSession?
  @State private var composerDraftEditorPresentation: ComposerDraftEditorPresentation?
  @State private var linkEditorPresentation: LinkEditorPresentation?
  @State private var photoCapturePresentation: PhotoCapturePresentation?
  @State private var voiceRecorderPresentation: VoiceRecorderPresentation?
  @State private var quickDoodleCanvasPresentation: DoodleCanvasPresentation?
  @State private var quickBauhausGridPresentation: BauhausGridPresentation?
  @State private var quickDoodleSheetDetent: PresentationDetent = .large
  @State private var quickBauhausSheetDetent: PresentationDetent = .large
  @State private var navigationPath: [SavedListNavigationRoute] = []
  @State private var savedListScrollRequest: SavedListScrollRequest?
  @State private var replyTargetRevealRequest: SavedListReplyTargetRevealRequest?
  #if os(iOS)
    @State private var isSettingsPresented: Bool = false
  #endif
  @State private var isChangeVaultConfirmationPresented = false
  @State private var isDiscardComposerDraftConfirmationPresented = false
  @State private var contentRemovalConfirmation: ComposerContentRemovalConfirmation?
  @State private var contentReplacementConfirmation: ComposerContentReplacementConfirmation?
  @State private var isSystemCaptureDiscardConfirmationPresented = false
  @State private var isSuggestionCapturePresented = false
  @State private var suggestionCaptureTarget: CardEditDraft?
  @State private var isImportingMediaFromLibrary: Bool = false
  @State private var selectedLibraryMediaItem: PhotosPickerItem?
  @State private var libraryMediaImportTarget: CardEditDraft?
  @State private var isLibraryMediaPickerPresented = false
  @State private var collaborationError: CollaborationErrorMessage?
  @State private var editErrorMessage: String?
  @Namespace private var namespace

  /// Shared one-shot location bridge. Each draft card stores the resolved
  /// coordinate it wants to persist; this object only handles permission and
  /// the current coordinate lookup.
  @State private var locationManager = LocationManager()

  /// Identity of the one coordinate lookup currently serving the composer.
  /// Text changes can arrive faster than Core Location, so they share this
  /// request instead of continuously superseding one another.
  @State private var locationRequestID: UUID?

  /// Drafts waiting for the shared in-flight coordinate, keyed by identity.
  ///
  /// An async media import can finish after another Reply is selected. Both
  /// drafts subscribe to the same one-shot fix without either becoming the
  /// other's location destination.
  @State private var locationRequestTargets: [ObjectIdentifier: CardEditDraft] = [:]

  /// Guards the compose surface while a save is in flight, so a card can't be
  /// created twice by a fast double-tap.
  @State private var isSaving: Bool = false

  /// Guards one saved-card replacement independently from new-entry posting.
  @State private var isSavingEdit: Bool = false

  /// Guards the Home drop importer while its independent root transactions are
  /// being committed. The authored composer draft remains separately owned.
  @State private var isPostingHomeDrop: Bool = false

  var body: some View {
    CreationContainer(
      draft: activeInputDraft,
      isPresented: navigationPath.isEmpty,
      purpose: activeComposerPurpose,
      replyTarget: composerState.replyTarget,
      isReplyTargetAvailable: composerState.isReplyTargetAvailable,
      editTargetSummary: savedEntryEditSession?.displaySummary,
      isEditTargetAvailable: savedEntryEditSession?.isTargetAvailable ?? true,
      isSubmissionAvailable: isActiveSubmissionAvailable,
      focusRequestID: activeFocusRequestID,
      onConsumeFocusRequest: consumeActiveFocusRequest,
      isProcessing:
        isRestoringComposerDrafts || isSaving || isSavingEdit || isImportingMediaFromLibrary
        || isPostingHomeDrop,
      onToggleTodoMode: toggleActiveComposerMode,
      onOpenDraft: presentActiveDraftEditor,
      onRemoveContent: requestActiveContentRemoval,
      onSubmit: submitActiveDraft,
      onRevealReplyTarget: requestReplyTargetReveal,
      onCancelReply: {
        replyTargetRevealRequest = nil
        composerState.cancelReply()
      },
      onCancelEdit: cancelSavedEntryEdit,
      onDropItems: postDroppedHomeItems
    ) {
      NavigationStack(path: $navigationPath) {
        SavedListView(
          selectedContentKind: $selectedHomeContentKind,
          replyTarget: composerState.replyTarget,
          editTargetCardID: savedEntryEditSession?.cardID,
          isExternalMutationDisabled: savedEntryEditSession != nil || isSavingEdit,
          scrollRequest: $savedListScrollRequest,
          replyTargetRevealRequest: $replyTargetRevealRequest,
          onSelectReplyTarget: { target in
            replyTargetRevealRequest = nil
            composerState.selectReplyTarget(target)
          },
          onReplyTargetAvailabilityChange: { isAvailable in
            composerState.setReplyTargetAvailability(isAvailable)
            if isAvailable == false {
              replyTargetRevealRequest = nil
            }
          },
          onBeginEditing: beginSavedEntryEdit,
          onEditTargetAvailabilityChange: { isAvailable in
            savedEntryEditSession?.setTargetAvailability(isAvailable)
          }
        )
        .toolbar(content: {
          if onChangeVault != nil {
            ToolbarItem(placement: .appLeadingAction) {
              Button {
                requestVaultChange()
              } label: {
                CreationVaultToolbarLabel(
                  title: vaultRuntime.selectedVault?.title ?? String(localized: "Vault"),
                  icon: vaultRuntime.selectedVault?.icon ?? .default
                )
              }
              .accessibilityLabel("Change Vault")
              .keyboardShortcut("v", modifiers: [.command, .shift])
            }
          }

          if let collaborationVault = selectedCollaborationVault,
            let collaborationShare = vaultRuntime.collaborationShares[collaborationVault.vaultID]
          {
            ToolbarItem(placement: .appTrailingAction) {
              VaultCollaborationControl(
                vaultID: collaborationVault.vaultID,
                title: collaborationVault.title,
                share: collaborationShare,
                onShareUpdated: noteCollaborationShareUpdated,
                onSharingStopped: noteCollaborationSharingStopped,
                onError: presentCollaborationError
              )
              .id(
                VaultCollaborationControl.viewIdentity(
                  vaultID: collaborationVault.vaultID,
                  share: collaborationShare
                )
              )
              .frame(width: 36, height: 36)
            }
          }

          ToolbarItem(placement: .appTrailingAction) {
            #if os(macOS)
              SettingsLink {
                Image(systemName: "gearshape")
              }
              .accessibilityLabel("Settings")
            #else
              Button(action: {
                isSettingsPresented.toggle()
              }) {
                Image(systemName: "gearshape")
              }
              .appMatchedTransitionSource(id: "settings", in: namespace)
              .keyboardShortcut(",", modifiers: .command)
            #endif
          }
        })
      }
    } menuContent: {
      CreationAddMenuContent(
        canDiscardTextDraft: canDiscardActiveTextDraft,
        isSuggestionCaptureEnabled:
          JournalFeatureFlags.isJournalingSuggestionsCaptureEnabled,
        onComposeLink: { requestContentAction(.link) },
        onCapturePhoto: { requestContentAction(.camera) },
        onChooseMediaFromLibrary: { requestContentAction(.photoLibrary) },
        onDrawDoodle: { requestContentAction(.doodle) },
        onComposeBauhaus: { requestContentAction(.bauhaus) },
        onRecordVoice: { requestContentAction(.voice) },
        onChooseSuggestion: { requestContentAction(.suggestion) },
        onDiscardDraft: requestComposerDraftDiscard
      )
    }
    .sheet(item: $composerDraftEditorPresentation) { presentation in
      NavigationStack {
        PostDraftEntryDetailEditor(
          draft: presentation.target,
          isSaving: isSaving || isSavingEdit
        )
      }
      .presentationDetents([.medium, .large])
      .presentationDragIndicator(.visible)
      .presentationBackground(.background)
      .onDisappear {
        restoreEmptyComposerPlaceholderIfNeeded(presentation.target)
      }
    }
    .sheet(item: $linkEditorPresentation) { presentation in
      PostDraftLinkEditorSheet(
        card: presentation.target
      )
      .presentationDetents([.medium, .large])
      .presentationDragIndicator(.visible)
      .presentationBackground(.background)
      .onDisappear {
        restoreEmptyComposerPlaceholderIfNeeded(presentation.target)
      }
    }
    .sheet(item: $quickDoodleCanvasPresentation) { presentation in
      PostDraftDoodleCanvasSheet(
        card: presentation.target,
        onChange: { drawing in
          updateDoodle(drawing, presentation: presentation)
        }
      )
      .presentationDetents(
        [.medium, .large],
        selection: $quickDoodleSheetDetent
      )
      .presentationDragIndicator(.visible)
      .presentationBackground(.background)
    }
    .sheet(item: $quickBauhausGridPresentation) { presentation in
      PostDraftBauhausGridSheet(
        card: presentation.target,
        onChange: { document in
          updateBauhaus(document, presentation: presentation)
        }
      )
      .presentationDetents(
        [.medium, .large],
        selection: $quickBauhausSheetDetent
      )
      .presentationDragIndicator(.visible)
      .presentationBackground(.background)
    }
    .sheet(item: $photoCapturePresentation) { presentation in
      PostDraftPhotoCaptureSheet(
        // `+ > Camera` expresses a new capture. Keep the current target
        // untouched and start the camera immediately; only `onCapture` crosses
        // the replacement boundary.
        card: nil,
        onCapture: { photo in
          finishPhotoCapture(photo, target: presentation.target)
        }
      )
      .presentationDetents([.medium, .large])
      .presentationDragIndicator(.visible)
      .presentationBackground(.background)
    }
    .sheet(item: $voiceRecorderPresentation) { presentation in
      PostDraftVoiceRecorderSheet(
        // As with Camera, cancellation must leave the existing payload intact.
        card: nil,
        onFinish: { recording in
          finishVoiceRecording(recording, target: presentation.target)
        }
      )
      .presentationDetents([.medium, .large])
      .presentationDragIndicator(.visible)
      .presentationBackground(.background)
    }
    #if os(iOS)
      .sheet(isPresented: $isSettingsPresented) {
        SettingsScreen()
        .appZoomNavigationTransition(sourceID: "settings", in: namespace)
        .presentationSizing(.form)
        .presentationBackground(.background)
      }
    #endif
    .confirmationDialog(
      "Discard Entry and Change Vault?",
      isPresented: $isChangeVaultConfirmationPresented,
      titleVisibility: .visible
    ) {
      Button("Discard and Change Vault", role: .destructive) {
        discardAllComposerDrafts()
        onChangeVault?()
      }
      Button("Cancel", role: .cancel) {}
    } message: {
      Text("The current input has not been posted.")
    }
    .confirmationDialog(
      "Discard Entry?",
      isPresented: $isDiscardComposerDraftConfirmationPresented,
      titleVisibility: .visible
    ) {
      Button("Discard Entry", role: .destructive) {
        resetComposerDraft()
      }
      Button("Cancel", role: .cancel) {}
    } message: {
      Text("This entry has not been posted.")
    }
    .confirmationDialog(
      "Replace Content?",
      isPresented: contentReplacementConfirmationPresentation,
      titleVisibility: .visible,
      presenting: contentReplacementConfirmation
    ) { confirmation in
      Button(confirmation.confirmationButtonTitle, role: .destructive) {
        contentReplacementConfirmation = nil
        performContentAction(confirmation.action, target: confirmation.target)
      }
      Button("Cancel", role: .cancel) {
        contentReplacementConfirmation = nil
      }
    } message: { confirmation in
      Text(confirmation.message)
    }
    .confirmationDialog(
      "Remove Content?",
      isPresented: contentRemovalConfirmationPresentation,
      titleVisibility: .visible,
      presenting: contentRemovalConfirmation
    ) { confirmation in
      Button("Remove Content", role: .destructive) {
        contentRemovalConfirmation = nil
        removeSpecializedContent(from: confirmation.target)
      }
      Button("Cancel", role: .cancel) {
        contentRemovalConfirmation = nil
      }
    } message: { confirmation in
      Text(confirmation.message)
    }
    .confirmationDialog(
      "Discard Entry and Start Quick Capture?",
      isPresented: $isSystemCaptureDiscardConfirmationPresented,
      titleVisibility: .visible
    ) {
      Button("Discard and Continue", role: .destructive) {
        discardAllComposerDrafts()
        Task { await continueSystemCaptureAfterDiscard() }
      }
      Button("Cancel", role: .cancel) {
        systemCaptureRequest = nil
      }
    } message: {
      Text("The current input has not been posted.")
    }
    .alert(item: $collaborationError) { error in
      Alert(
        title: Text("Could Not Manage Collaboration"),
        message: Text(error.message),
        dismissButton: .default(Text("OK"))
      )
    }
    .alert("Could Not Edit Entry", isPresented: editErrorPresentation) {
      Button("OK", role: .cancel) {}
    } message: {
      if let editErrorMessage {
        Text(editErrorMessage)
      }
    }
    .photosPicker(
      isPresented: $isLibraryMediaPickerPresented,
      selection: $selectedLibraryMediaItem,
      matching: .any(of: [.images, .livePhotos, .videos]),
      preferredItemEncoding: .current,
      photoLibrary: .shared()
    )
    .appNavigationBarStyle()
    .journalSuggestionCapturePresenter(
      isPresented: $isSuggestionCapturePresented,
      onCommit: finishSuggestionCapture
    )
    .task(id: systemCaptureRequest?.id) {
      await routeSystemCaptureRequestIfNeeded()
    }
    .task(id: vaultID) {
      guard let vaultID else { return }
      isRestoringComposerDrafts = true
      await composerDraftAutosaver.restoreAndBegin(
        session: composerState,
        vaultID: vaultID,
        legacyReplyTargetResolver: { edgeID in
          try Task.checkCancellation()
          guard let vault = vaultRuntime.selectedVault, vault.vaultID == vaultID else {
            throw CancellationError()
          }
          return try vault.contentStore.cardID(forActivePlacement: edgeID)
        }
      )
      guard Task.isCancelled == false else { return }
      isRestoringComposerDrafts = false
    }
    .task(id: selectedCollaborationVault?.vaultID) {
      // The toolbar collaboration control needs the live zone-wide share; this
      // also runs when a sync/catalog correction newly marks the vault shared.
      guard selectedCollaborationVault != nil else { return }
      await vaultRuntime.refreshCollaborationShares()
    }
    .onChange(of: selectedLibraryMediaItem) { _, item in
      guard let item else { return }
      selectedLibraryMediaItem = nil
      guard let target = libraryMediaImportTarget else { return }
      libraryMediaImportTarget = nil
      importMediaFromLibrary(item, target: target)
    }
    .onChange(of: shouldAttachLocationToNewCards) { _, isEnabled in
      if isEnabled {
        attachLocationToComposerDraftIfNeeded()
      } else {
        clearLocationFromComposerDraft()
      }
    }
    .onChange(of: composerDraft.text) { _, _ in
      updateComposerLocationForTextChange()
    }
    .onChange(of: scenePhase) { _, newPhase in
      guard newPhase != .active else { return }
      Task {
        await composerDraftAutosaver.flush(composerState)
      }
    }
    .onChange(of: locationManager.authorizationStatus) { _, status in
      // System access can be revoked after a coordinate was attached. Clear
      // draft coordinates so the UI never claims location metadata it can no
      // longer justify.
      switch status {
      case .denied, .restricted:
        clearLocationFromComposerDraft()
      case .authorizedWhenInUse, .authorizedAlways:
        attachLocationToComposerDraftIfNeeded()
      case .notDetermined:
        break
      @unknown default:
        break
      }
    }
    .onDisappear {
      Task {
        await composerDraftAutosaver.flush(composerState)
        composerDraftAutosaver.stop()
      }
    }

  }

  /// Draft currently rendered by the shared input bar.
  ///
  /// A saved edit temporarily takes presentation priority, while the underlying
  /// Root or Reply draft remains owned and untouched by its creation session.
  private var activeInputDraft: CardEditDraft {
    savedEntryEditSession?.draft ?? composerState.activeDraft
  }

  private var activeComposerPurpose: EntryComposerPurpose {
    savedEntryEditSession == nil ? .post(composerState.placement) : .saveChanges
  }

  private var activeFocusRequestID: UUID? {
    savedEntryEditSession?.focusRequestID ?? composerState.focusRequestID
  }

  private var isActiveSubmissionAvailable: Bool {
    guard isRestoringComposerDrafts == false else { return false }
    guard let editSession = savedEntryEditSession else {
      return activePostVault != nil
    }
    guard vaultRuntime.selectedVaultState == .active else { return false }
    return editSession.isDestinationAvailable(
      in: vaultRuntime.selectedVault?.vaultID
    )
  }

  /// Text and Todo use normal editing to remove characters, so a whole-draft
  /// discard lives in the plus menu only for unpublished Creation/Reply input.
  private var canDiscardActiveTextDraft: Bool {
    guard savedEntryEditSession == nil else { return false }
    guard activeInputDraft.isEmptyComposerDraft == false else { return false }
    return activeInputDraft.composerMode != nil
  }

  private var hasUncommittedInput: Bool {
    savedEntryEditSession != nil || composerState.hasAuthoredDrafts
  }

  private var contentReplacementConfirmationPresentation: Binding<Bool> {
    Binding {
      contentReplacementConfirmation != nil
    } set: { isPresented in
      if isPresented == false {
        contentReplacementConfirmation = nil
      }
    }
  }

  private var contentRemovalConfirmationPresentation: Binding<Bool> {
    Binding {
      contentRemovalConfirmation != nil
    } set: { isPresented in
      if isPresented == false {
        contentRemovalConfirmation = nil
      }
    }
  }

  private var editErrorPresentation: Binding<Bool> {
    Binding {
      editErrorMessage != nil
    } set: { isPresented in
      if isPresented == false {
        editErrorMessage = nil
      }
    }
  }

  /// Draft selected by the explicit root or Reply placement.
  ///
  /// Home owns the root draft; each selected parent owns a separate Reply draft.
  /// Map navigation has no effect on this ownership boundary.
  private var composerDraft: CardEditDraft {
    composerState.activeDraft
  }

  /// Selected vault that can safely accept the current root or Reply draft.
  ///
  /// The runtime may retain a `VaultInstance` while reopening or after a
  /// failure. The visible post affordance uses this boundary so a retained but
  /// inactive instance never appears writable.
  private var activePostVault: VaultInstance? {
    guard vaultRuntime.selectedVaultState == .active,
      let vault = vaultRuntime.selectedVault,
      composerState.isActiveDestinationAvailable(in: vault.vaultID)
    else {
      return nil
    }
    return vault
  }

  /// Resolves the Vault for a frozen submission without consulting the current
  /// Reply selection. The active selection may change while another post is in
  /// flight, but persistence must stay bound to the submission's destination.
  private func postVault(for destination: CreationPostDestination) -> VaultInstance? {
    guard vaultRuntime.selectedVaultState == .active,
      let vault = vaultRuntime.selectedVault,
      composerState.isDestinationAvailable(destination, in: vault.vaultID)
    else {
      return nil
    }
    return vault
  }

  private var selectedVaultDescriptor: VaultDescriptor? {
    guard let selectedVault = vaultRuntime.selectedVault else {
      return nil
    }

    return vaultRuntime.vaults.first { $0.vaultID == selectedVault.vaultID }
      ?? selectedVault.descriptor
  }

  private var selectedCollaborationVault: VaultDescriptor? {
    guard JournalFeatureFlags.isVaultCollaborationEnabled,
      let descriptor = selectedVaultDescriptor,
      descriptor.isShared
    else {
      return nil
    }

    return descriptor
  }

  private func requestVaultChange() {
    guard let onChangeVault else { return }

    if hasUncommittedInput == false {
      onChangeVault()
    } else {
      isChangeVaultConfirmationPresented = true
    }
  }

  /// Routes one system request without silently replacing unpublished input.
  /// A cross-vault request remains bound while the parent swaps the active
  /// `CreationView`; the newly keyed view then presents the requested surface.
  private func routeSystemCaptureRequestIfNeeded() async {
    guard let request = systemCaptureRequest,
      let targetVaultID = request.vaultID
    else {
      return
    }

    if vaultRuntime.selectedVault?.vaultID != targetVaultID {
      guard hasUncommittedInput == false else {
        isSystemCaptureDiscardConfirmationPresented = true
        return
      }
      prepareHomeForSystemCapture()
      await selectVaultForSystemCapture(targetVaultID)
      return
    }

    guard hasUncommittedInput == false else {
      isSystemCaptureDiscardConfirmationPresented = true
      return
    }

    prepareHomeForSystemCapture()
    consumeAndPresentSystemCapture(request)
  }

  private func continueSystemCaptureAfterDiscard() async {
    guard let request = systemCaptureRequest,
      let targetVaultID = request.vaultID
    else {
      return
    }

    if vaultRuntime.selectedVault?.vaultID != targetVaultID {
      prepareHomeForSystemCapture()
      await selectVaultForSystemCapture(targetVaultID)
    } else {
      prepareHomeForSystemCapture()
      consumeAndPresentSystemCapture(request)
    }
  }

  /// System quick capture always authors a new root card.
  private func prepareHomeForSystemCapture() {
    navigationPath.removeAll(keepingCapacity: false)
    composerState.cancelReply(requestFocus: false)
    savedListScrollRequest = nil
    replyTargetRevealRequest = nil
  }

  private func selectVaultForSystemCapture(_ vaultID: VaultID) async {
    guard await onSelectVaultForSystemCapture(vaultID) else {
      systemCaptureRequest = nil
      onSystemCaptureFailure(
        String(
          localized: "The selected Vault could not be opened. Choose it again for this action."
        )
      )
      return
    }
    // Keep the request alive. `JournalHomeContent` keys CreationView by vault,
    // and the replacement view consumes it after the selection transition.
  }

  private func consumeAndPresentSystemCapture(_ request: JournalCaptureRequest) {
    systemCaptureRequest = nil

    switch request.mode {
    case .text:
      // An explicit system Text capture overrides an otherwise empty Todo
      // placeholder instead of silently posting the requested text as a Todo.
      composerDraft.setComposerMode(.text)
      presentActiveDraftEditor()
    case .photo:
      performContentAction(.camera, target: composerDraft)
    case .voice:
      performContentAction(.voice, target: composerDraft)
    case .doodle:
      performContentAction(.doodle, target: composerDraft)
    case .suggestion:
      guard JournalFeatureFlags.isJournalingSuggestionsCaptureEnabled else {
        onSystemCaptureFailure(
          String(localized: "Journaling Suggestions are not available in this build of Journal.")
        )
        return
      }
      presentSuggestionCapture(for: composerDraft)
    }
  }

  private func consumeActiveFocusRequest(_ requestID: UUID) -> Bool {
    if let savedEntryEditSession {
      return savedEntryEditSession.consumeFocusRequest(requestID)
    }
    return composerState.consumeFocusRequest(requestID)
  }

  private func toggleActiveComposerMode() {
    if let savedEntryEditSession {
      savedEntryEditSession.toggleComposerMode()
    } else {
      composerState.toggleActiveComposerMode()
    }
  }

  private func presentActiveDraftEditor() {
    composerDraftEditorPresentation = ComposerDraftEditorPresentation(
      target: activeInputDraft
    )
  }

  private func requestComposerDraftDiscard() {
    guard savedEntryEditSession == nil,
      composerDraft.isEmptyComposerDraft == false
    else {
      return
    }
    isDiscardComposerDraftConfirmationPresented = true
  }

  private func resetComposerDraft() {
    composerState.discardActiveDraft()
    composerDraftEditorPresentation = nil
    Task {
      await composerDraftAutosaver.flush(composerState)
    }
  }

  /// Starts one detached edit without disturbing the Root or Reply draft hidden
  /// behind the Editing context strip.
  private func beginSavedEntryEdit(_ target: SavedEntryEditTarget) {
    guard savedEntryEditSession == nil, isSavingEdit == false else {
      target.draft.savingSnapshot().removeTemporaryMediaFiles()
      return
    }

    editErrorMessage = nil
    contentRemovalConfirmation = nil
    contentReplacementConfirmation = nil
    savedEntryEditSession = SavedEntryEditSession(target: target)
  }

  /// Cancels only the detached edit and releases media copies created while the
  /// saved entry was rehydrated. The persisted card and unpublished composer
  /// drafts remain unchanged.
  private func cancelSavedEntryEdit() {
    guard isSavingEdit == false, let session = savedEntryEditSession else {
      return
    }

    let sourceDraftID = session.draft.displayID
    session.discard()
    savedEntryEditSession = nil
    dismissPresentations(ownedBy: sourceDraftID)
    if libraryMediaImportTarget?.displayID == sourceDraftID {
      libraryMediaImportTarget = nil
      isLibraryMediaPickerPresented = false
    }
    contentRemovalConfirmation = nil
    contentReplacementConfirmation = nil
  }

  private func submitActiveDraft() {
    guard isImportingMediaFromLibrary == false, isPostingHomeDrop == false else {
      return
    }

    if let editSession = savedEntryEditSession {
      guard let submission = editSession.makeSubmission() else { return }
      saveEdit(submission)
    } else {
      guard let submission = composerState.makeSubmission() else { return }
      post(submission)
    }
  }

  /// Resolves an add-menu choice against the draft that was visible when the
  /// choice was made. The plus button itself remains stable and side-effect free;
  /// confirmation appears only after a concrete replacement has been selected.
  private func requestContentAction(_ action: ComposerContentAction) {
    let target = activeInputDraft
    if action.requiresReplacementConfirmation(for: target) {
      contentReplacementConfirmation = ComposerContentReplacementConfirmation(
        target: target,
        action: action,
        sourceKind: target.kind,
        isSavedEdit: savedEntryEditSession?.draft === target
      )
    } else {
      performContentAction(action, target: target)
    }
  }

  private func performContentAction(
    _ action: ComposerContentAction,
    target: CardEditDraft
  ) {
    switch action {
    case .link:
      if target.kind != .link {
        target.setLinkURLString(target.text)
      }
      linkEditorPresentation = LinkEditorPresentation(target: target)
    case .camera:
      photoCapturePresentation = PhotoCapturePresentation(target: target)
    case .photoLibrary:
      presentLibraryMediaPicker(for: target)
    case .doodle:
      presentDoodleCanvas(for: target)
    case .bauhaus:
      presentBauhausGrid(for: target)
    case .voice:
      voiceRecorderPresentation = VoiceRecorderPresentation(target: target)
    case .suggestion:
      presentSuggestionCapture(for: target)
    }
  }

  /// Text and Todo remove characters through their editor. Specialized previews
  /// own their removal control; lightweight Link removal is immediate, while
  /// capture-backed content receives a destructive confirmation.
  private func requestActiveContentRemoval() {
    let target = activeInputDraft
    switch target.kind {
    case .link:
      removeSpecializedContent(from: target)
    case .photo, .video, .livePhoto, .audio, .suggestion, .doodle, .bauhaus:
      contentRemovalConfirmation = ComposerContentRemovalConfirmation(
        target: target,
        sourceKind: target.kind,
        isSavedEdit: savedEntryEditSession?.draft === target
      )
    case .text, .todo, .file, .unknown:
      break
    @unknown default:
      break
    }
  }

  private func removeSpecializedContent(from target: CardEditDraft) {
    guard
      target.removeCurrentSpecializedContentReturningToText(
        preservesLocation: savedEntryEditSession?.draft === target
      )
    else {
      return
    }
    dismissPresentations(ownedBy: target.displayID)
  }

  private func discardAllComposerDrafts() {
    cancelSavedEntryEdit()
    suggestionCaptureTarget = nil
    isSuggestionCapturePresented = false
    composerState.discardAllDrafts()
    Task {
      await composerDraftAutosaver.discardPersistedState()
    }
    navigationPath.removeAll(keepingCapacity: false)
    savedListScrollRequest = nil
    replyTargetRevealRequest = nil
    composerDraftEditorPresentation = nil
  }

  /// Emits one Home-owned reveal command without putting list geometry into
  /// the durable Reply session. Home resolves the detached Card identity again
  /// against its current query before it performs any scroll side effect.
  private func requestReplyTargetReveal() {
    guard let replyTarget = composerState.replyTarget,
      composerState.isReplyTargetAvailable
    else {
      return
    }
    replyTargetRevealRequest = SavedListReplyTargetRevealRequest(target: replyTarget)
  }

  /// Returns a cleared non-text editor to the direct text input without
  /// discarding invalid-but-authored values such as an incomplete URL.
  private func restoreEmptyComposerPlaceholderIfNeeded(_ target: CardEditDraft) {
    guard target.kind != .text,
      target.isCurrentKindContentEmpty
    else {
      return
    }

    target.resetToEmptyTextPlaceholder()
  }

  private func presentLibraryMediaPicker(for target: CardEditDraft) {
    libraryMediaImportTarget = target
    Task { @MainActor in
      do {
        try await PhotoLibraryImport.ensurePhotoLibraryReadAccess()
        isLibraryMediaPickerPresented = true
      } catch {
        if libraryMediaImportTarget === target {
          libraryMediaImportTarget = nil
        }
        photoLibraryImportLog.error(
          "Photo library permission request failed: \(String(describing: error), privacy: .public)"
        )
        notifications.post(.mediaImportFailed)
      }
    }
  }

  private func presentDoodleCanvas(for target: CardEditDraft) {
    quickDoodleSheetDetent = .large
    quickDoodleCanvasPresentation = DoodleCanvasPresentation(
      target: target
    )
  }

  private func presentBauhausGrid(for target: CardEditDraft) {
    quickBauhausSheetDetent = .large
    quickBauhausGridPresentation = BauhausGridPresentation(
      target: target
    )
  }

  private func finishPhotoCapture(
    _ photo: CapturedPhoto,
    target: CardEditDraft
  ) {
    target.setPhoto(photo)
    attachLocationIfNeeded(to: target)
  }

  private func importMediaFromLibrary(
    _ item: PhotosPickerItem,
    target: CardEditDraft
  ) {
    guard isImportingMediaFromLibrary == false else {
      return
    }

    isImportingMediaFromLibrary = true

    Task { @MainActor in
      defer { isImportingMediaFromLibrary = false }

      do {
        let media = try await PhotoLibraryImport.importedMedia(from: item)
        finishLibraryMediaImport(media, target: target)
      } catch {
        let supportedContentTypes = item.supportedContentTypes
          .map(\.identifier)
          .joined(separator: ",")
        photoLibraryImportLog.error(
          """
          Media import failed: \(String(describing: error), privacy: .public); \
          itemIdentifier: \(item.itemIdentifier ?? "nil", privacy: .private); \
          supportedContentTypes: \(supportedContentTypes, privacy: .public)
          """
        )
        notifications.post(.mediaImportFailed)
      }
    }
  }

  private func finishLibraryMediaImport(
    _ media: PhotoLibraryImportedMedia,
    target: CardEditDraft
  ) {
    switch media {
    case .photo(let photo):
      target.setPhoto(photo)
    case .video(let video):
      target.setVideo(video)
    case .livePhoto(let livePhoto):
      target.setLivePhoto(livePhoto)
    }

    attachLocationIfNeeded(to: target)
  }

  private func updateDoodle(
    _ drawing: DoodleDrawing?,
    presentation: DoodleCanvasPresentation
  ) {
    guard let drawing else {
      clearDoodle(for: presentation)
      return
    }

    presentation.target.setDoodle(drawing)
    attachLocationIfNeeded(to: presentation.target)
  }

  private func clearDoodle(for presentation: DoodleCanvasPresentation) {
    guard presentation.target.kind == .doodle else { return }
    presentation.target.resetToEmptyTextPlaceholder()
  }

  private func updateBauhaus(
    _ document: BauhausGridDocument?,
    presentation: BauhausGridPresentation
  ) {
    guard let document, document.artwork.isEmpty == false else {
      clearBauhaus(for: presentation)
      return
    }

    presentation.target.setBauhaus(document)
    attachLocationIfNeeded(to: presentation.target)
  }

  private func clearBauhaus(for presentation: BauhausGridPresentation) {
    guard presentation.target.kind == .bauhaus else { return }
    presentation.target.resetToEmptyTextPlaceholder()
  }

  private func finishVoiceRecording(
    _ recording: AudioRecording,
    target: CardEditDraft
  ) {
    target.setAudio(recording)
    attachLocationIfNeeded(to: target)
  }

  private func presentSuggestionCapture(for target: CardEditDraft) {
    // Keep the destination stable while the system-owned picker is presented.
    // As with PhotosPicker, cancellation may retain this reference until the
    // next presentation; no draft mutation occurs without a committed value.
    suggestionCaptureTarget = target
    isSuggestionCapturePresented = true
  }

  private func finishSuggestionCapture(_ capturedSuggestion: CapturedSuggestion) {
    guard let target = suggestionCaptureTarget else { return }
    suggestionCaptureTarget = nil
    isSuggestionCapturePresented = false
    target.setSuggestion(
      SuggestionCardPayload(capturedSuggestion: capturedSuggestion)
    )
    attachLocationIfNeeded(to: target)
  }

  private func updateComposerLocationForTextChange() {
    switch composerDraft.kind {
    case .text, .todo, .link:
      if composerDraft.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        composerDraft.location = nil
      } else {
        attachLocationToComposerDraftIfNeeded()
      }
    case .file, .photo, .video, .livePhoto, .audio, .suggestion, .doodle, .bauhaus, .unknown:
      break
    @unknown default:
      break
    }
  }

  private func attachLocationToComposerDraftIfNeeded() {
    attachLocationIfNeeded(to: composerDraft)
  }

  /// Attaches one resolved coordinate to the draft that initiated the request.
  ///
  /// Reply selection can change while Core Location is suspended. Every draft
  /// that needs a coordinate subscribes by identity to the shared one-shot fix,
  /// so the result is never redirected through the currently active composer.
  private func attachLocationIfNeeded(to target: CardEditDraft) {
    guard composerState.ownsDraft(target),
      shouldAttachLocationToNewCards,
      target.canSave,
      target.location == nil
    else {
      return
    }

    locationRequestTargets[ObjectIdentifier(target)] = target
    guard locationRequestID == nil else { return }

    let requestID = UUID()
    locationRequestID = requestID

    Task { @MainActor in
      let location = await locationManager.requestCoordinate()

      guard locationRequestID == requestID else {
        return
      }
      let targets = Array(locationRequestTargets.values)
      locationRequestTargets.removeAll(keepingCapacity: true)
      locationRequestID = nil

      guard let location, shouldAttachLocationToNewCards else { return }
      for target in targets where target.canSave && target.location == nil {
        target.location = location
      }
    }
  }

  private func clearLocationFromComposerDraft() {
    composerDraft.location = nil
  }

  private func noteCollaborationShareUpdated(_ vaultID: VaultID) async {
    await vaultRuntime.refreshCollaborationShares()
  }

  private func noteCollaborationSharingStopped(_ vaultID: VaultID) async {
    await vaultRuntime.noteSharingStopped(for: vaultID)
  }

  private func presentCollaborationError(_ error: any Error) {
    collaborationError = CollaborationErrorMessage(message: error.localizedDescription)
  }

  private func post(_ submission: CreationComposerSubmission) {
    guard isSaving == false else { return }
    guard let vault = postVault(for: submission.destination) else {
      notifications.post(.cardPostFailed)
      return
    }

    // The composer owner has already frozen the draft and destination before
    // handing this submission across the persistence boundary. Capture only
    // the selected Vault here; later Reply or Vault changes cannot retarget it.
    let destination = submission.destination
    isSaving = true

    Task { @MainActor in
      defer { isSaving = false }

      do {
        let vaultDraft = try submission.snapshot.vaultDraft()
        let createdEdge: CardEdge
        let promotedRootReplyTarget: SavedListReplyTarget?
        switch destination {
        case .root:
          guard let rootEdge = try vault.createPost(cards: [vaultDraft]).first else {
            throw CreationPostError.missingCreatedEdge
          }
          createdEdge = rootEdge
          savedListScrollRequest = SavedListScrollRequest(
            ownerRootEdgeID: createdEdge.typedID,
            targetEdgeID: createdEdge.typedID
          )
          // A newly-created root begins one continuous direct-child run. Keep
          // only detached values here; the composer must not retain this live
          // SwiftData edge or card after the persistence boundary.
          promotedRootReplyTarget = SavedListReplyTarget(
            vaultID: vault.vaultID,
            cardID: createdEdge.cardID,
            displaySummary: createdEdge.card?.replyDisplaySummary
              ?? String(localized: vaultDraft.kind.vaultListDisplayTitle)
          )
        case .reply(let replyTarget):
          let appendResult = try vault.appendCard(
            vaultDraft,
            replyingTo: replyTarget.cardID
          )
          createdEdge = appendResult.edge
          savedListScrollRequest = SavedListScrollRequest(
            ownerRootEdgeID: appendResult.rootEdgeID,
            targetEdgeID: createdEdge.typedID
          )
          // The Reply parent remains active after success. The next submission
          // therefore appends a sibling direct child instead of replying to
          // this newly-created child.
          promotedRootReplyTarget = nil
        }
        submission.snapshot.removeTemporaryMediaFiles()
        composerState.completePost(
          submission,
          promotingRootTo: promotedRootReplyTarget
        )
        await composerDraftAutosaver.flush(composerState)
        dismissPresentations(ownedBy: submission.sourceDraftID)
        notifications.post(.cardPosted)
        await vaultRuntime.refresh()
        if case .root = destination {
          WidgetCenter.shared.reloadTimelines(ofKind: JournalWidgetKind.latestNote)
        }
      } catch {
        notifications.post(.cardPostFailed)
      }
    }
  }

  /// Persists one frozen edit back to its original card identity.
  ///
  /// The selected Vault is validated before suspension, and completion dismisses
  /// only the session that produced this submission. A stale completion can
  /// never erase a newer edit or unpublished Creation/Reply draft.
  private func saveEdit(_ submission: SavedEntryEditSubmission) {
    guard isSavingEdit == false else { return }
    guard let vault = editVault(for: submission) else {
      editErrorMessage = String(localized: "The selected Vault is no longer available.")
      return
    }

    isSavingEdit = true

    Task { @MainActor in
      defer { isSavingEdit = false }

      do {
        let draft = try submission.snapshot.vaultDraft()
        try vault.contentStore.updateCard(
          cardID: submission.cardID,
          with: draft
        )
        submission.snapshot.removeTemporaryMediaFiles()
        dismissPresentations(ownedBy: submission.sourceDraftID)
        if savedEntryEditSession?.matches(submission) == true {
          savedEntryEditSession = nil
        }
        await vaultRuntime.refresh()
        WidgetCenter.shared.reloadTimelines(ofKind: JournalWidgetKind.latestNote)
      } catch {
        editErrorMessage = error.localizedDescription
      }
    }
  }

  private func editVault(for submission: SavedEntryEditSubmission) -> VaultInstance? {
    guard vaultRuntime.selectedVaultState == .active,
      let vault = vaultRuntime.selectedVault,
      vault.vaultID == submission.vaultID,
      savedEntryEditSession?.matches(submission) == true
    else {
      return nil
    }
    return vault
  }

  /// Dismisses only editors that still belong to the draft that was posted.
  /// A user may select another Reply while persistence is running; a successful
  /// older post must not close an editor that now belongs to the newer target.
  private func dismissPresentations(ownedBy sourceDraftID: JournalVault.Card.TypedID) {
    if composerDraftEditorPresentation?.target.displayID == sourceDraftID {
      composerDraftEditorPresentation = nil
    }
    if linkEditorPresentation?.target.displayID == sourceDraftID {
      linkEditorPresentation = nil
    }
    if photoCapturePresentation?.target.displayID == sourceDraftID {
      photoCapturePresentation = nil
    }
    if voiceRecorderPresentation?.target.displayID == sourceDraftID {
      voiceRecorderPresentation = nil
    }
    if quickDoodleCanvasPresentation?.target.displayID == sourceDraftID {
      quickDoodleCanvasPresentation = nil
    }
    if quickBauhausGridPresentation?.target.displayID == sourceDraftID {
      quickBauhausGridPresentation = nil
    }
    if suggestionCaptureTarget?.displayID == sourceDraftID {
      suggestionCaptureTarget = nil
      isSuggestionCapturePresented = false
    }
  }

  /// Posts every successfully transferred item as its own Home root.
  ///
  /// The selected `VaultInstance` is captured before the asynchronous task
  /// begins, so Reply or vault selection cannot retarget an in-flight drop.
  /// No composer draft participates in this path.
  private func postDroppedHomeItems(_ items: [HomeDropItem]) {
    guard items.isEmpty == false else { return }
    guard composerState.placement.acceptsHomeDrop, isPostingHomeDrop == false else {
      for item in items {
        item.cleanUpTemporaryFiles()
      }
      return
    }
    guard let vault = vaultRuntime.selectedVault,
      vault.descriptor.permission != .readOnly
    else {
      for item in items {
        item.cleanUpTemporaryFiles()
      }
      notifications.post(.droppedContentPostFailed)
      return
    }

    HomeDropItem.cleanUpStaleTemporaryFiles()
    isPostingHomeDrop = true

    Task { @MainActor in
      defer { isPostingHomeDrop = false }

      let result = HomeDropPostingCoordinator.post(
        items: items,
        postCard: { draft in
          guard let rootEdge = try vault.createPost(cards: [draft]).first else {
            throw CreationPostError.missingCreatedEdge
          }
          return rootEdge.typedID
        },
        onFailure: { index, diagnostic in
          homeDropImportLog.error(
            "Dropped item \(index, privacy: .public) failed: \(diagnostic, privacy: .private)"
          )
        }
      )

      if let newestPostedEdgeID = result.postedEdgeIDs.last {
        savedListScrollRequest = SavedListScrollRequest(
          ownerRootEdgeID: newestPostedEdgeID,
          targetEdgeID: newestPostedEdgeID
        )
        await vaultRuntime.refresh()
        WidgetCenter.shared.reloadTimelines(ofKind: JournalWidgetKind.latestNote)
      }

      switch (result.postedCount, result.failedCount) {
      case (0, _):
        notifications.post(.droppedContentPostFailed)
      case (_, 0):
        notifications.post(.cardPosted)
      default:
        notifications.post(.droppedContentPartiallyPosted)
      }
    }
  }

}

/// Presentation payload for a collaboration management error.
private struct CollaborationErrorMessage: Identifiable {

  /// Stable identity for one alert presentation.
  let id = UUID()

  /// User-facing failure reason from the system sharing boundary.
  let message: String
}

/// Concrete content destination selected from the shared composer's plus menu.
private enum ComposerContentAction {
  case link
  case camera
  case photoLibrary
  case doodle
  case bauhaus
  case voice
  case suggestion

  /// User-facing destination included in replacement confirmation chrome.
  var destinationName: String {
    switch self {
    case .link:
      String(localized: "Link")
    case .camera:
      String(localized: "Photo")
    case .photoLibrary:
      String(localized: "Photos")
    case .doodle:
      String(localized: "Doodle")
    case .bauhaus:
      String(localized: "Bauhaus")
    case .voice:
      String(localized: "Voice")
    case .suggestion:
      String(localized: "Suggestion")
    }
  }

  /// Whether choosing this destination expresses replacement rather than
  /// opening the current modality's existing editor.
  @MainActor
  func requiresReplacementConfirmation(for draft: CardEditDraft) -> Bool {
    guard draft.isEmptyComposerDraft == false else { return false }

    switch self {
    case .link:
      switch draft.kind {
      case .text, .todo, .link:
        return false
      case .file, .photo, .video, .livePhoto, .audio, .suggestion, .doodle, .bauhaus,
        .unknown:
        return true
      @unknown default:
        return true
      }
    case .doodle:
      return draft.kind != .doodle
    case .bauhaus:
      return draft.kind != .bauhaus
    case .camera, .photoLibrary, .voice, .suggestion:
      return true
    }
  }
}

/// Confirmation payload created only after a concrete replacement is chosen.
private struct ComposerContentReplacementConfirmation: Identifiable {
  let id = UUID()
  let target: CardEditDraft
  let action: ComposerContentAction
  let sourceKind: JournalVault.Card.Kind
  let isSavedEdit: Bool

  var confirmationButtonTitle: String {
    String(localized: "Replace with \(action.destinationName)")
  }

  var message: String {
    let sourceName = String(localized: sourceKind.displayTitle)
    if isSavedEdit {
      return String(
        localized:
          "The current \(sourceName) content will be replaced in this edit. The saved entry remains unchanged until you save changes."
      )
    }
    return String(
      localized: "The current \(sourceName) content will be replaced in this unpublished entry."
    )
  }
}

/// Confirmation payload owned by a capture-backed preview's removal control.
private struct ComposerContentRemovalConfirmation: Identifiable {
  let id = UUID()
  let target: CardEditDraft
  let sourceKind: JournalVault.Card.Kind
  let isSavedEdit: Bool

  var message: String {
    let sourceName = String(localized: sourceKind.displayTitle)
    if isSavedEdit {
      return String(
        localized:
          "The \(sourceName) content will be removed from this edit. The saved entry remains unchanged until you save changes."
      )
    }
    return String(
      localized: "The \(sourceName) content will be removed from this unpublished entry."
    )
  }
}

/// Presentation payload for editing the card currently held by the composer.
private struct ComposerDraftEditorPresentation: Identifiable {

  /// A stable identity for one presentation. Reopening the same card rebuilds
  /// focus, capture sessions, and editor-local state cleanly.
  let id = UUID()

  /// The one unpublished card owned by the input bar.
  let target: CardEditDraft
}

/// Presentation payload for one link editor session.
private struct LinkEditorPresentation: Identifiable {

  /// A stable identity for one editor presentation. Reopening the same card gets
  /// a fresh value so SwiftUI rebuilds focus and keyboard state cleanly.
  let id = UUID()

  /// Draft being edited by the link sheet.
  let target: CardEditDraft
}

/// Presentation payload for one photo capture session.
private struct PhotoCapturePresentation: Identifiable {

  /// A stable identity for one camera presentation. Reopening the same card gets
  /// a fresh value so SwiftUI rebuilds the camera session cleanly.
  let id = UUID()

  /// The composer card that receives a successful capture.
  let target: CardEditDraft
}

/// Presentation payload for drawing into the current composer card.
private struct DoodleCanvasPresentation: Identifiable {

  /// A stable identity for one canvas presentation.
  let id = UUID()

  /// The composer card receiving streamed drawing changes.
  let target: CardEditDraft
}

/// Presentation payload for composing Bauhaus art in the current card.
private struct BauhausGridPresentation: Identifiable {

  /// A stable identity for one grid presentation.
  let id = UUID()

  /// The composer card receiving streamed grid changes.
  let target: CardEditDraft
}

/// Presentation payload for one voice recorder session.
private struct VoiceRecorderPresentation: Identifiable {

  /// A stable identity for one recorder presentation. Reopening the same card gets
  /// a fresh value so SwiftUI rebuilds the recorder session cleanly.
  let id = UUID()

  /// The composer card that receives a completed recording.
  let target: CardEditDraft
}

/// Media value produced by one Photos library picker selection.
private enum PhotoLibraryImportedMedia {
  case photo(CapturedPhoto)
  case video(CapturedVideo)
  case livePhoto(CapturedLivePhoto)
}

/// Converts a user-selected Photos item into a draft payload while preserving
/// compound resources such as Live Photo paired movies.
private enum PhotoLibraryImport {

  @MainActor
  static func importedMedia(from item: PhotosPickerItem) async throws -> PhotoLibraryImportedMedia {
    let isLivePhoto = isLivePhotoItem(item)
    if isLivePhoto {
      try await ensurePhotoLibraryReadAccess()
    }

    guard let itemIdentifier = item.itemIdentifier else {
      if isLivePhoto {
        throw PhotoLibraryImportError.livePhotoAssetUnavailable
      }
      if isVideoOnlyItem(item) {
        return .video(try await capturedVideo(from: item))
      }
      return .photo(try await capturedPhoto(from: item))
    }

    let result = PHAsset.fetchAssets(withLocalIdentifiers: [itemIdentifier], options: nil)
    guard let asset = result.firstObject else {
      if isLivePhoto {
        throw PhotoLibraryImportError.livePhotoAssetUnavailable
      }
      if isVideoOnlyItem(item) {
        return .video(try await capturedVideo(from: item))
      }
      return .photo(try await capturedPhoto(from: item))
    }

    switch asset.mediaType {
    case .image where asset.mediaSubtypes.contains(.photoLive):
      return .livePhoto(try await capturedLivePhoto(from: asset))
    case .image:
      return .photo(try await capturedPhoto(from: item))
    case .video:
      do {
        return .video(try await capturedVideo(from: asset))
      } catch {
        return .video(try await capturedVideo(from: item))
      }
    default:
      throw PhotoLibraryImportError.unsupportedAsset
    }
  }

  static func capturedPhoto(from item: PhotosPickerItem) async throws -> CapturedPhoto {
    guard let data = try await item.loadTransferable(type: Data.self) else {
      throw PhotoLibraryImportError.missingImageData
    }

    guard let image = UIImage(data: data) else {
      throw PhotoLibraryImportError.undecodableImage
    }

    guard let jpegData = image.jpegData(compressionQuality: 0.9) else {
      throw PhotoLibraryImportError.missingJPEGData
    }

    return CapturedPhoto(imageData: jpegData, pixelSize: image.size)
  }

  private static func capturedVideo(from asset: PHAsset) async throws -> CapturedVideo {
    let resource = try resource(
      in: PHAssetResource.assetResources(for: asset),
      preferredTypes: [.video, .fullSizeVideo]
    )
    let fileURL = try await export(resource)

    return CapturedVideo(
      fileURL: fileURL,
      pixelSize: asset.pixelSize,
      duration: asset.duration,
      contentTypeIdentifier: resource.contentType.identifier,
      byteSize: byteSize(for: resource)
    )
  }

  private static func capturedVideo(from item: PhotosPickerItem) async throws -> CapturedVideo {
    guard let movie = try await item.loadTransferable(type: TransferredMovie.self) else {
      throw PhotoLibraryImportError.missingVideoFile
    }

    let metadata = try? await videoMetadata(from: movie.fileURL)

    return CapturedVideo(
      fileURL: movie.fileURL,
      pixelSize: metadata?.pixelSize ?? .zero,
      duration: metadata?.duration ?? 0,
      contentTypeIdentifier: videoContentTypeIdentifier(for: item, fileURL: movie.fileURL),
      byteSize: fileByteSize(movie.fileURL)
    )
  }

  private static func capturedLivePhoto(from asset: PHAsset) async throws -> CapturedLivePhoto {
    let resources = PHAssetResource.assetResources(for: asset)
    let stillResource = try resource(
      in: resources,
      preferredTypes: [.photo, .fullSizePhoto]
    )
    let pairedVideoResource = try resource(
      in: resources,
      preferredTypes: [.pairedVideo, .fullSizePairedVideo]
    )

    let stillFileURL = try await export(stillResource)
    let stillData = try Data(contentsOf: stillFileURL)
    try? FileManager.default.removeItem(at: stillFileURL)

    let pairedVideoFileURL = try await export(pairedVideoResource)

    return CapturedLivePhoto(
      stillImageData: stillData,
      pairedVideoFileURL: pairedVideoFileURL,
      pixelSize: asset.pixelSize,
      duration: asset.duration,
      stillImageContentTypeIdentifier: stillResource.contentType.identifier,
      pairedVideoContentTypeIdentifier: pairedVideoResource.contentType.identifier,
      stillImageByteSize: byteSize(for: stillResource) ?? stillData.count,
      pairedVideoByteSize: byteSize(for: pairedVideoResource)
    )
  }

  private static func resource(
    in resources: [PHAssetResource],
    preferredTypes: [PHAssetResourceType]
  ) throws -> PHAssetResource {
    for type in preferredTypes {
      if let resource = resources.first(where: { $0.type == type }) {
        return resource
      }
    }

    throw PhotoLibraryImportError.missingResource
  }

  private static func export(_ resource: PHAssetResource) async throws -> URL {
    let fileURL = temporaryFileURL(for: resource)
    let options = PHAssetResourceRequestOptions()
    options.isNetworkAccessAllowed = true

    try await withCheckedThrowingContinuation {
      (continuation: CheckedContinuation<Void, any Error>) in
      PHAssetResourceManager.default().writeData(
        for: resource,
        toFile: fileURL,
        options: options
      ) { error in
        if let error {
          continuation.resume(throwing: error)
        } else {
          continuation.resume()
        }
      }
    }

    return fileURL
  }

  private static func temporaryFileURL(for resource: PHAssetResource) -> URL {
    let originalExtension = URL(fileURLWithPath: resource.originalFilename).pathExtension
    let fallbackExtension = resource.contentType.preferredFilenameExtension ?? "dat"
    let pathExtension = originalExtension.isEmpty ? fallbackExtension : originalExtension
    return FileManager.default.temporaryDirectory
      .appendingPathComponent("journal-library-\(UUID().uuidString)")
      .appendingPathExtension(pathExtension)
  }

  private static func byteSize(for _: PHAssetResource) -> Int? {
    nil
  }

  fileprivate static func ensurePhotoLibraryReadAccess() async throws {
    switch PHPhotoLibrary.authorizationStatus(for: .readWrite) {
    case .authorized, .limited:
      return
    case .notDetermined:
      let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
      guard status == .authorized || status == .limited else {
        throw PhotoLibraryImportError.photoLibraryReadAccessDenied
      }
    case .denied, .restricted:
      throw PhotoLibraryImportError.photoLibraryReadAccessDenied
    @unknown default:
      throw PhotoLibraryImportError.photoLibraryReadAccessDenied
    }
  }

  private static func isVideoOnlyItem(_ item: PhotosPickerItem) -> Bool {
    item.supportedContentTypes.contains(where: isVideoContentType)
      && item.supportedContentTypes.contains(where: { $0.conforms(to: .image) }) == false
  }

  private static func isLivePhotoItem(_ item: PhotosPickerItem) -> Bool {
    item.supportedContentTypes.contains(where: isLivePhotoContentType)
  }

  private static func isLivePhotoContentType(_ contentType: UTType) -> Bool {
    guard let livePhotoContentType = UTType("com.apple.live-photo") else {
      return false
    }

    return contentType == livePhotoContentType
      || contentType.conforms(to: livePhotoContentType)
  }

  private static func isVideoContentType(_ contentType: UTType) -> Bool {
    contentType.conforms(to: .movie)
      || contentType.conforms(to: .video)
      || contentType.conforms(to: .audiovisualContent)
  }

  private static func videoContentTypeIdentifier(
    for item: PhotosPickerItem,
    fileURL: URL
  ) -> String {
    item.supportedContentTypes.first(where: isVideoContentType)?.identifier
      ?? UTType(filenameExtension: fileURL.pathExtension)?.identifier
      ?? UTType.movie.identifier
  }

  private static func videoMetadata(from fileURL: URL) async throws -> VideoFileMetadata {
    let asset = AVURLAsset(url: fileURL)
    let duration = try await asset.load(.duration)
    let tracks = try await asset.loadTracks(withMediaType: .video)

    guard let track = tracks.first else {
      return VideoFileMetadata(pixelSize: .zero, duration: duration.safeSeconds)
    }

    let naturalSize = try await track.load(.naturalSize)
    let preferredTransform = try await track.load(.preferredTransform)
    let transformedSize = naturalSize.applying(preferredTransform)
    return VideoFileMetadata(
      pixelSize: CGSize(
        width: abs(transformedSize.width),
        height: abs(transformedSize.height)
      ),
      duration: duration.safeSeconds
    )
  }

  private static func fileByteSize(_ fileURL: URL) -> Int {
    (try? fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
  }
}

/// Movie file copied out of a PhotosPicker transfer.
///
/// `PHPicker` can vend media without exposing a `PHAsset` identifier. In that
/// case, videos still need to enter Journal as files instead of going through
/// the still-image `Data` fallback.
private struct TransferredMovie: Transferable {
  var fileURL: URL

  static var transferRepresentation: some TransferRepresentation {
    FileRepresentation(contentType: .movie) { movie in
      SentTransferredFile(movie.fileURL)
    } importing: { received in
      let pathExtension = received.file.pathExtension.isEmpty ? "mov" : received.file.pathExtension
      let copyURL = FileManager.default.temporaryDirectory
        .appendingPathComponent("journal-picker-video-\(UUID().uuidString)")
        .appendingPathExtension(pathExtension)
      try FileManager.default.copyItem(at: received.file, to: copyURL)
      return TransferredMovie(fileURL: copyURL)
    }
  }
}

/// Lightweight metadata needed to render and persist a transferred video.
private struct VideoFileMetadata {
  var pixelSize: CGSize
  var duration: TimeInterval
}

/// Failure cases from importing one selected Photos media item.
private enum PhotoLibraryImportError: Error {
  case missingImageData
  case undecodableImage
  case missingJPEGData
  case missingResource
  case missingVideoFile
  /// PhotoKit read access is required when Journal needs to export the paired
  /// movie resource for a Live Photo.
  case photoLibraryReadAccessDenied
  /// The picker identified a Live Photo, but Journal could not resolve the
  /// backing `PHAsset` required to export its still image and paired movie.
  case livePhotoAssetUnavailable
  case unsupportedAsset
}

extension PHAsset {
  fileprivate var pixelSize: CGSize {
    CGSize(width: pixelWidth, height: pixelHeight)
  }
}

extension CMTime {
  fileprivate var safeSeconds: TimeInterval {
    seconds.isFinite ? seconds : 0
  }
}

/// Concrete Journal actions shown inside the standard SwiftUI add menu.
private struct CreationAddMenuContent: View {

  let canDiscardTextDraft: Bool
  let isSuggestionCaptureEnabled: Bool
  let onComposeLink: @MainActor @Sendable () -> Void
  let onCapturePhoto: @MainActor @Sendable () -> Void
  let onChooseMediaFromLibrary: @MainActor @Sendable () -> Void
  let onDrawDoodle: @MainActor @Sendable () -> Void
  let onComposeBauhaus: @MainActor @Sendable () -> Void
  let onRecordVoice: @MainActor @Sendable () -> Void
  let onChooseSuggestion: @MainActor @Sendable () -> Void
  let onDiscardDraft: @MainActor @Sendable () -> Void

  var body: some View {
    Button(action: onComposeLink) {
      Label("Link", systemImage: "link")
    }

    Button(action: onCapturePhoto) {
      Label("Camera", systemImage: "camera")
    }

    Button(action: onChooseMediaFromLibrary) {
      Label("Photos", systemImage: "photo.on.rectangle.angled")
    }

    Button(action: onComposeBauhaus) {
      Label("Bauhaus", systemImage: "square.grid.3x3.square")
    }

    Button(action: onDrawDoodle) {
      Label("Doodle", systemImage: "scribble.variable")
    }

    Button(action: onRecordVoice) {
      Label("Voice", systemImage: "waveform")
    }

    if isSuggestionCaptureEnabled {
      Button(action: onChooseSuggestion) {
        Label("Suggestion", systemImage: "sparkles")
      }
    }

    if canDiscardTextDraft {
      Divider()

      Button(role: .destructive, action: onDiscardDraft) {
        Label("Discard Entry", systemImage: "trash")
      }
    }
  }
}

private struct CreationVaultToolbarLabel: View {

  let title: String
  let icon: VaultIcon

  var body: some View {
    HStack(spacing: 6) {
      switch icon.kind {
      case .systemImage:
        Image(systemName: icon.value)
      case .emoji:
        Text(icon.value)
      }

      Text(title)
    }
    .padding(.horizontal, 4)
  }
}

extension Card.Kind {

  /// User-facing name for the editor modality.
  var displayTitle: LocalizedStringResource {
    switch self {
    case .text:
      return "Text"
    case .todo:
      return "Todo"
    case .link:
      return "Link"
    case .file:
      return "File"
    case .photo:
      return "Photo"
    case .video:
      return "Video"
    case .livePhoto:
      return "Live Photo"
    case .audio:
      return "Audio"
    case .suggestion:
      return "Suggestion"
    case .doodle:
      return "Doodle"
    case .bauhaus:
      return "Bauhaus"
    case .unknown:
      return "Unknown"
    @unknown default:
      return "Unknown"
    }
  }

}
