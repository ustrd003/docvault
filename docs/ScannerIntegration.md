# Scanner integration

No scanner configuration or driver changes authorized. Universal capture uses multiple user-configured monitored folders and capture profiles, independent of scanner vendor. Preserve source by default. Stabilize writes, tolerate duplicate events, use checksums, retry failures and hydrate iCloud placeholders before reading. A stable size alone may be insufficient; design a completion/retry policy with real vendor output tests.

Support PDF/JPEG/PNG/TIFF/HEIC. ScanSnap software remains untouched. Epson, Brother, Canon, HP and other macOS-compatible software are supported through folder output, subject to end-to-end validation.

Evaluate ImageCaptureCore later against actual USB/network hardware: discovery, feeder/flatbed/duplex, resolution/color, preview and multipage output. Do not promise universal driver-level compatibility. Rotation, searchable derivative PDFs, blank pages, merge/split/reorder are later features; preserve original bytes. Barcode/separation/buttons are future enhancements.

## Reusing the OCR pipeline for capture (implemented extraction only)

Future ScanSnap/Epson WorkForce/manufacturer software, monitored folders and iPhone Files scans will all enter the same path: completed source file → verified isolated staging → PDFTextExtractor → optional local AI → human review/approval. Image-only and mixed PDFs now use the same page-aware OCR service; no manufacturer SDK is needed for that extraction step. Capture profiles can later carry ExtractionConfiguration (languages/mode/resolution). The import source label remains distinct from document content/date.

This milestone does not install drivers, configure scanners, watch folders, use ImageCaptureCore or establish iPhone/cloud capture. Hardware/driver compatibility and completed-write/placeholder policies remain unvalidated. Searchable PDF generation is a future derived-output feature; it must never replace original scan bytes or silently remove/rotate pages. OCR text/checkpoints are separate JSON artifacts.
