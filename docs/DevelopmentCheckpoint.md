# Resume checkpoint — V1 rich migrated-note viewing

Original ENML now uses XML/tag/CSS sanitization and a nonpersistent offline WKWebView. Verified images are memory-only bounded PNG resources; content JavaScript, network/file schemes and navigation are independently blocked. Originals/migration data unchanged. Edited revisions remain default/current; Original Formatting is separately selectable. Plain fallback/attachment controls remain.

Synthetic fixture: Tests/Fixtures/ENEX/formatted-recipe.enex. Sanitizer test passed (.local/rich-enml-tests.log); native WebKit recipe/integrity test passed (.local/rich-enml-recipe-test.log). No production/AI/OCR/regression runs. SDK/blocker compatibility corrections completed before Release.

One Release build passed (.local/rich-enml-release.log) after an initial permission-review timeout that did not start a build. Installed via Scripts/release-install.sh --install-only; signature/executable verified (.local/rich-enml-install.log). No production launch/modification or AI/OCR. Commit locally; no push or V2. Native personal-note acceptance remains manual; limits: ProductionStorage.md.
