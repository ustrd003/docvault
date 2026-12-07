# Synthetic OCR fixtures

Generate from the repository root with `swift TestFixtures/OCR/Generate.swift`. Requires only installed macOS Foundation, CoreGraphics, CoreText and PDFKit. No installation or external dependency. The generator overwrites only its named synthetic outputs; it does not read personal documents or reset a real library.

Generated PDFs: searchable bill; image-only bill; mixed statement; rotated 90/180/270 scans; 55-DPI receipt; blank-page document; deliberately repeated-glyph native layer over a visible bill; fluent misleading invisible layer; French statement; 24-page mixed document; protected, empty and corrupt inputs. Manifest and marker identify this as a fictional corpus. Password: synthetic-only (test data, not a credential).

Bill anchors include Clearbrook, Water Bill, Account DEMO-000123, June 2026 and USD 42.75. French anchors include facture, electricite, juin and 58,20. Assertions normalize case/diacritics/whitespace, not numerical punctuation. Anchor matches are fixture checks, not a general OCR accuracy metric. The misleading fluent layer intentionally demonstrates the limits of automatic text-quality heuristics; Force OCR should recover the visible bill.

Existing native layers should avoid OCR in Automatic. The 24-page case has 20 native and four image-only pages and exceeds the conservative AI input bound. Blank pages remain in order. Rotated/low-resolution appearances are intentional. Generated PDFs and window-only test screenshots were visually inspected. No personal PDF or personal AI result belongs here.
