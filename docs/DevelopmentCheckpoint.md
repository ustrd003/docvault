# Resume checkpoint — focused Original Formatting refinement

Sanitizer causes confirmed: list-style shorthand and safe !important declarations were dropped; shadow/side-border variants were absent; inline fixed image heights could override responsive auto-height. Generic fix retains only specific safe CSS, adds list defaults respecting source styles, and normalizes images from verified oriented dimensions while retaining practical width/height-only hints. No network/JS/CSS security broadening or source/revision writes.

Existing synthetic recipe fixture extended for marker-free/default/inside lists, mismatched image heights, height-only images, divider/borders/padding/radius/shadows. Both focused tests passed (.local/rich-layout-tests.log), including actual offline WebKit normal/narrow layout and existing attack rejection. No production/AI/OCR/full regression runs.

One Release build passed (.local/rich-layout-release.log); installed and signature/executable verified (.local/rich-layout-install.log) using Scripts/release-install.sh --install-only. One verified rollback ZIP remains outside Applications. No production launch or data modifications. Commit locally; no push. Native personal-note comparison remains manual acceptance; unsupported external styles/fonts, CSS variables/active content and raster bounds remain unchanged.
