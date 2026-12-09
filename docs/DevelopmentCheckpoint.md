# Resume checkpoint — publication warning / notebook usability

Baseline 0d31a98. Narrow correction implemented, Release build and installation passed; ready for local commit/manual acceptance. Authorized transaction inspection was read-only; production files were not modified. No AI/OCR or broad regressions.

Warning fix verifies completion marker + transaction/current published identity/source/publication reference and payload integrity. Completed retained transactions remain untouched and no longer count as unfinished; corrupt/missing/unverified state still warns. Notebook UI reuses revision-pinned reassignment for saved-document right-click and multi-selection drag/drop, highlights valid notebook targets, and moves New Notebook above Tags.

Two focused synthetic tests passed: warning classification (completed/corrupt/incomplete) and move selection validation/reassignment with original path/checksum preservation. Log .local/warning-notebook-tests.log. Release passed (.local/warning-notebook-release.log); installed via Scripts/release-install.sh --install-only and verified signature/executable (.local/warning-notebook-install.log). No production app launch or repair performed. Commit locally, no push or Version 2.

Manual acceptance: reopen and check the warning disappears for verified completed saves; incomplete/unverifiable saves must still warn. Check sidebar order, right-click Move to Notebook, multi-select drag and valid-target highlighting; reopen and verify assignments. Original PDFs must keep names/paths. No routine UI automation/screenshots requested.
