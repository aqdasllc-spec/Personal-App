# Cross-platform validation matrix

_Tracker rows were removed with the feature (2026-11-06)._

A capability is promised to users only when every column it claims is ✅ with evidence. ⬜ = not tested. Updated 2026-11-06.

| Capability | Linux (dev/CI) | Windows | macOS | Android | iOS | Evidence |
|---|---|---|---|---|---|---|
| PDFium render / text / search (engine level) | ✅ | ⬜ | ⬜ | ⬜ | ⬜ | spikes/s1_s2_pdf |
| pdfrx viewer widget, 500 MB PDF, 3000 pages | ⬜ | ⬜ | ⬜ | ⬜ | ⬜ | — |
| Write real PDF annotations (highlight/underline/ink/note) | ✅ | ⬜ | ⬜ | ⬜ | ⬜ | spikes/s1_s2_pdf/evidence |
| Annotated PDF opens correctly in external viewer | ✅ poppler | ⬜ Acrobat/Edge | ⬜ Preview | ⬜ | ⬜ | evidence PNG |
| Encrypted SQLite (sqlite3mc / sqlcipher) + FTS5 | ✅ | ⬜ | ⬜ | ⬜ | ⬜ | spikes/s3_s7_sqlite |
| Local notifications (scheduled/recurring) | ⬜ | ⬜ | ⬜ | ⬜ | ⬜ | — |
| Biometric unlock | n/a | ⬜ | ⬜ | ⬜ | ⬜ | — |
| Secure storage | ⬜ | ⬜ | ⬜ | ⬜ | ⬜ | — |
| Encrypted Drift DB integration tests | ✅ | ⬜ | ⬜ | ⬜ | ⬜ | test/data |
| App shell/auth/lock widget tests | ✅ | ⬜ | ⬜ | ⬜ | ⬜ | test/app |
| App launches with GUI, adaptive layouts visually checked | ⬜ | ⬜ | ⬜ | ⬜ | ⬜ | — |
| OCR | ⬜ | ⬜ | ⬜ | ⬜ | ⬜ | — |
