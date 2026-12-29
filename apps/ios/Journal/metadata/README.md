# Tinycurve App Store Metadata

This directory contains App Store copy for **Tinycurve**, whose internal target
and module name is `Journal`.

```text
metadata/
├── en/app-store.md
└── ja/app-store.md
```

Each locale file contains the App Store Connect name, subtitle, keywords,
promotional text, and description, followed by copy for five screenshots.
Screenshot copy is kept in the same file for product-voice consistency, but it
is not an App Store Connect text metadata field.

The product language is grounded in:

- `apps/ios/Journal/Note.md` for the current content-first concept.
- `apps/ios/Journal/docs/SPECIFICATION.md` for current product behavior.
- `apps/ios/Journal/docs/PRIVACY_POLICY.md` for privacy claims.

The repository-root `metadata/` directory currently contains Verse metadata;
Tinycurve metadata remains app-local so the two products cannot be confused.

## Screenshot artwork

- [Mac screenshots](screenshots/figma/mac/README.md): five Japanese and five
  English editable Figma compositions, 2560×1600 JPEG exports, native source
  captures, previews, and validation records.
