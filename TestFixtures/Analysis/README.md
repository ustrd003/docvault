# Fictional analysis fixtures

Generate with `swift TestFixtures/Analysis/Generate.swift` (native Core Graphics/Core Text; no dependencies). The generator rejects an unmarked nonempty destination. To regenerate just one fixture, pass the output directory followed by its basename, for example `swift TestFixtures/Analysis/Generate.swift TestFixtures/Analysis/Generated missing-extraction`. Contents are repeatable; generated PDF timestamps/checksums may change. Do not regenerate the separate OCR fixtures when benchmarking existing hashes.

Nine PDFs cover short utility bill; six-page statement; 24-page insurance policy; 80-page owner's manual; identification on page 12; conflicting dates/amounts; blank/missing extraction; instruction-like untrusted text; and a dense single page. The manual exceeds the installed model's context capacity. The dense page is split with a deliberately small deterministic test budget. Failed extraction statuses are injected in service tests; the blank-page PDF alone does not simulate a Vision failure.

Render representative first/last/dense pages with bundled `pdftoppm`, then inspect the resulting PNGs. Fixtures contain fictional names and values only. CLI benchmarks require the marker and fictional manifest; output stays under ignored `.local/` unless explicitly reviewed for documentation.
