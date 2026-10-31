# How Viewfinder works

This page is for the engineer who changes Viewfinder. It explains how the parts fit and why they
are shaped this way. For how to use the package in an app, read the [README](README.md).

## Three layers

Viewfinder splits a camera screen into three layers, and each one knows only the layer below it.

- The device layer is `Camera`, an observable value store on the main actor. Apps read its state
  (`status`, `lenses`, `shutter`) and write intents (`lens`, `exposure`, `focusPoint`) as plain
  values, so stock SwiftUI controls bind to it.
- The session layer is the `.camera(_:)` modifier. It runs the camera for the view's lifetime,
  puts the camera in the environment, routes the hardware shutter buttons, and delivers photos.
- The control layer is `CameraPreview`, `Shutter`, and `Dial`. They own behavior and draw nothing.
  Each one finds the camera in the environment and renders as an unavailable camera without one,
  so a misplaced part shows up as a runtime issue instead of a crash.

The camera is a class, not a struct, because it has identity: one capture session, one set of
devices, and photos in flight that outlive any single view update.

## Every write is an intent

`Camera` keeps one `DeviceIntent`, written only by its setters. A setter compares the new public
value with the current one and writes only the intent fields that changed. A getter composes the
intent with the facts and readings the engine publishes. A write therefore shows at once, before
the device has applied it.

`CommandLane` carries the intent to the session queue. It is one FIFO `AsyncStream` whose `send`
runs synchronously on the main actor, so the lane's order is the order of the calls. A lens
tapped just before the shutter is honored, and a focus tap lands before the next capture. The
latest intent sits beside the stream in a `Mutex`. A `.reconcile` command reads it when the engine
processes the command, which is how a 120 Hz slider drag becomes as many device writes as the
device can take, and no more.

The engine reconciles by diff. It keeps the intent it applied last, and
`DeviceIntent.aspects(toReconcileFrom:lensChanged:full:)` names the parameters that changed. The
same intent twice writes nothing. After a start, an interruption, or a media-services reset, the
engine re-applies everything, because another app may have used the camera meanwhile.

Camera Control writes to the device directly on the session queue. The engine reports those
values back as an `IntentAdoption`, and the camera adopts them as intent without another write.

## The press

`ShutterMachine` is a pure reducer over presses from the touch shutter, the hardware buttons, and
`activateShutter()`. The first source to press owns the press until it ends, and readiness is
checked when a press begins, so an accepted press always captures.

When a press ends inside the shutter, the camera builds the photo settings on the main actor and
registers them with the readiness coordinator before any hop. Readiness then flips synchronously,
and a second touch already queued on the main actor sees a busy shutter. The settings travel to
the session queue in a `PhotoRequest`. There the engine copies them, resolves the flash mode and
the dimensions against the device that is connected at that moment, and captures. A per-request
delegate writes the file and delivers the `Photo` through the scope's closure in an unstructured
main-actor task, so a save finishes even after the screen closed.

`ShutterState` is computed when it is read, from the press owner, the readiness, the photos in
flight, the capture count, and the status. No stored copy can disagree with its sources.

## Engine to camera

The engine tells the camera what happened on one ordered `AsyncStream<EngineEvent>` that the
camera drains on the main actor: status, device facts, preview content, failures, and adoptions.
Live readings (ISO, exposure duration, white-balance gains, lens position, zoom) bypass that
stream. `ReadingsCoalescer` merges them so the main actor gets at most one update per turn instead
of one per video frame.

## Concurrency boundaries

`CaptureActor` is a global actor whose executor is the capture session's serial queue. Every
AVFoundation object the library owns lives there: the session, the devices, the outputs, the
capture rotation coordinator, and the Camera Control controls, whose actions must run on the
session's queue. `Camera`, the views, the preview's rotation coordinator, and the readiness
coordinator calls run on the main actor.

Three types cross that boundary with `@unchecked Sendable`, and each states its invariant where
it is declared:

- `PhotoRequest` hands one press's settings to the session queue. The main actor never touches
  them after tracking starts, and the engine captures with its own copy.
- `PreviewContent` hands the session and device to the preview layer and its rotation
  coordinator on the main actor, which only read them. This is Apple's AVCam pattern.
- `HardwareReadinessTracker` wraps the readiness coordinator, which is created on the session
  queue and used only on the main actor afterward.

## Two backends

`BackendKind.select(_:)` picks a backend once, from `CameraSource`. The hardware backend is
`CameraEngine` with its reconcile and Camera Control extensions, `DeviceDiscovery`,
`DeviceReadingsMonitor`, and `PhotoCaptureDelegate`. The simulated backend is `SimulatedEngine`,
`SimulatedDevice`, and `TestPattern`. `.automatic` picks the simulated backend in the Simulator
and in Xcode previews. Both backends speak the same lane and event stream, so `Camera` has no
branch that asks which one is running.

## Where the decisions live

Decisions that don't need a device are pure functions with unit tests: `ShutterMachine`,
`ShutterDerivation`, `LensDiscovery`, `LensResolution`, `ZoomMapping`,
`PhotoResolutionSelection`, `ExposureSteering`, the reconcile plan (`DeviceAspect`), the
interruption mapping, and the parameter scales, stops, and notation. `SimulatedCameraTests` runs
the whole camera through its public API on the simulated backend.

Behavior that depends on real hardware has no automated test. That covers lens switching and the
rotation carried across it, Apple ProRAW output, readiness under responsive capture, priority
exposure, Camera Control, interruptions, and the preview's point conversion. Check those on an
iPhone with `Experiments/ViewfinderLab` after changing them.

## Why photos only

Video roughly doubled the design: a sample-buffer writer on the session queue, format and color
space selection, audio, and recording states in the shutter. Without it, every capture is one
`Photo` type, so `Camera` is not generic and the session actor stays internal. Adding video later
is mostly additive. The exception is `ShutterState.Phase`: new recording cases would break apps
that switch on it exhaustively.
