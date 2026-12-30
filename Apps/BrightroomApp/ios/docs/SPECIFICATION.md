# Brightroom Specification

## Overview

Brightroom is a native macOS photo editor built on the open-source Brightroom
engine, which MuApps consumes through `submodules/Brightroom`. The editor's
product code lives in this app (`Apps/BrightroomApp/ios`, target `BrightroomApp`).
Components general enough for other apps stay in the Brightroom library.

- Platform: macOS 26.0 or later, as a native SwiftUI app (not Mac Catalyst).
- Bundle identifier `app.muukii.brightroom`; the visible app name is
  **Brightroom**.
- The app is not part of App Store distribution
  (`.mise/appstore-apps.json`).

## Window

- The app opens one window, 1200 × 800 points by default, and more windows
  through the system's File > New Window.
- With no image, the window shows **No Image**, "Open an image to view it.",
  and an **Open Image…** button.
- **Open Image…** in the toolbar (⌘O) and in the empty window opens the system
  file picker for images. The chosen image replaces the window's content and
  shows in Brightroom's canvas, fitted to the window, with the canvas's zoom
  and pan.
- If the file cannot be read as an image, an alert titled "The image could not
  be opened" shows the reason.
- Nothing is edited or saved yet; closing the window discards the image.
