# ChatGPTPlanUI

Use this SwiftUI sheet for one prompt on iOS and macOS. Apps with their own
account and request UI can depend directly on `ChatGPTPlan`.

## Add a host

1. Add `.project(target: "ChatGPTPlanUI", path: "../../../Shared")` to the app
   target. For experiments use `../../Shared`. For release apps include both
   `Shared/ChatGPTPlanUI` and `Shared/ChatGPTPlan` in the app's deployment paths.
2. Own a single `ChatGPTPlanSession` in the app's services and share it across
   windows. The stable Keychain service identifies the app's saved registrations.
   Use a different service for each host. Sandboxed Mac apps need incoming
   connections for the loopback sign-in callback and outgoing network access.
3. Present the sheet with a preview of what will be sent. Supply the input as a
   closure so it can be built when the user taps **Send**.

```swift
import ChatGPTPlanUI
import SwiftUI

@main
struct NotesDemo: App {
  private let session = ChatGPTPlanSession(
    appName: "Notes Demo", keychainService: "example.notes-demo.chatgpt"
  )
  @State private var isReviewing = false

  var body: some Scene {
    WindowGroup {
      Button("Review") { isReviewing = true }
        .sheet(isPresented: $isReviewing) {
          let prompt = "How does a camera lens focus?"
          ChatGPTRequestSheet(
            session: session,
            title: "Ask ChatGPT",
            input: { prompt },
            disclosure: "Notes Demo sends your question to OpenAI."
          ) {
            Text(verbatim: prompt)
          }
        }
    }
  }
}
```

Use `instructions` for the system instruction. Customize the action with
`sendTitle` and `resendTitle`. Supply `openInChatGPT` only if the host supports an
external prompt URL. With `showsDiagnostics: true`, **Request details** includes
the model, detected format and any returned token counts.

See [ChatGPTPlanDemo](../Experiments/ChatGPTPlanDemo/Sources/ContentView.swift)
for editable prompts and [Verse](../Apps/Verse/ios/Sources/Features/Player/ChatGPTExplanationSheet.swift)
for a contextual preview.
