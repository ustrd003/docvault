# Resume checkpoint — V1 document drag mitigation

Baseline 1b97f63. Removed document drag source/drop handlers/highlighting and their drag-session state. Notebook/group organization dragging and right-click Move to Notebook remain unchanged. Reported drag/activation hang is deferred to V2 in Roadmap.md; no investigation, regression, AI/OCR tests or production-library access.

One Release build passed (.local/disable-document-drag-release.log); installed via Scripts/release-install.sh --install-only and verified signature/executable (.local/disable-document-drag-install.log). Local commit ready. Do not launch production automatically; no push or Version 2. Preserve previous validation evidence and manual acceptance limits.
