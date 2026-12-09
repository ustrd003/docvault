# Resume checkpoint — automatic capture review synchronization

Baseline b7b35fb. Root cause reproduced deterministically: automatic capture refresh updates list suggestions while editor remains on an older revision; comparing against the refreshed list invents a user edit, whose stale save blocks selection/reload. Storage routing already uses local staging; no production data was inspected/changed.

Fix: stable ReviewDraftBaseline, generation-guarded clean-editor refresh, preservation/deferred persistence of real edits during processing, safe rebase only when original identity/manual-draft basis match, guard against leaving unsaved edits. Strict competing-edit protection remains; prompts/OCR/publication unchanged.

Two focused tests passed (.local/capture-review-tests.log); no AI/OCR inference or regressions. One Release build passed (.local/capture-review-release.log); installed with Scripts/release-install.sh --install-only and signature/executable verified (.local/capture-review-install.log). No production launch or repair. Commit locally, no push or Version 2.

Manual retest: capture fresh PDF, select it before automatic processing completes, wait and verify Inspector filename/notebook/summary match suggestions without a draft-save error. Try a real edit and verify it survives. Verify ordinary manual import/review still works. No need to reanalyze existing documents just to refresh the Inspector.
