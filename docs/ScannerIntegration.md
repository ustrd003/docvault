# Scanner integration

No scanner configuration or driver changes authorized. Universal capture uses multiple user-configured monitored folders and capture profiles, independent of scanner vendor. Preserve source by default. Stabilize writes, tolerate duplicate events, use checksums, retry failures and hydrate iCloud placeholders before reading. A stable size alone may be insufficient; design a completion/retry policy with real vendor output tests.

Support PDF/JPEG/PNG/TIFF/HEIC. ScanSnap software remains untouched. Epson, Brother, Canon, HP and other macOS-compatible software are supported through folder output, subject to end-to-end validation.

Evaluate ImageCaptureCore later against actual USB/network hardware: discovery, feeder/flatbed/duplex, resolution/color, preview and multipage output. Do not promise universal driver-level compatibility. Rotation, searchable derivative PDFs, blank pages, merge/split/reorder are later features; preserve original bytes. Barcode/separation/buttons are future enhancements.
