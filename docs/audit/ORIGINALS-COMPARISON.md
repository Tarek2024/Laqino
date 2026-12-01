# Originals versus unified Laqino

Audit date: 30 November 2026. Comparison target before correction: local main 7bda368.

## Conclusion

All three original source snapshots were available and compared. No original snapshot file is wholly absent from the unified tree after accounting for relocated tests and documentation. This is a file-preservation finding, not proof that every old branch variant is incorporated or that all runtime behavior is identical.

The audit found a real CI regression introduced by the tests/ move. It is corrected in the accompanying commit. No application behavior was changed in this correction. No push, deployment, release build, production access, signing, Firebase or Play operation was performed.

## Originals recovered

| Snapshot | Identity | Files excluding Git/cache |
|---|---|---:|
| Laqino-Latest | Clean original main/origin-main at 685a0bb, with Git history and 95 refs including aliases | 375 |
| Laqino-main | Plain snapshot exactly matching d6f36e3, 969 commits behind 685a0bb | 290 |
| Laqino-feature-update-app-icon-2026-11-23 | Separate feature snapshot, including the icon resource and Android changes | 376 |

Original archive identifiers: file-74fdf6be-0e1541b8.bin and file-4a826f20-3ab74836.bin. Counts are source files, not ZIP directory entries. The main-only delivery does not retain the old working branches; the separately delivered all-refs bundle does.

## Exact file inventory

The accompanying file-inventory.csv lists every original path, its unified destination, both SHA-256 hashes and its status. Counts below include the CI path correction described later.

| Original | Identical at original path | Changed at original path | Relocated identical | Relocated changed | Missing |
|---|---:|---:|---:|---:|---:|
| Latest | 78 | 64 | 31 | 202 | 0 |
| old main | 29 | 82 | 3 | 176 | 0 |
| feature icon | 83 | 60 | 31 | 202 | 0 |

A changed hash is not automatically a behavior change. Most relocated-changed files are tests with a new import/cwd prelude. Some tests also changed assertions to the later application contract or were repaired. Earlier preliminary counts called small test diffs prelude-only; that heuristic must not be treated as an exact semantic classification. This report uses hashes and paths instead.

## Content changes relative to Latest 685a0bb

### Structural moves and deduplication

- Python tests and their image/test helpers moved to tests/. Historical documents moved to docs/archive/. The CSV maps every path.
- HTML inline scripts were extracted into nine static/js files. All 13 HTML files preserve the original non-script markup. Script extraction is not a missing page.
- Flat fcm, overview, lsocial and gsearch entry points now use domain modules/shims. Helpers moved to core/helpers.py; regions and public feature routing use domain handlers.
- products/exchange share clamp_int; product_orders/shop_delivery share strict_int; rx/svc share contains_phone_number. The former local helper names remain aliases where needed.
- bulk_import and shop_bulk_import share the XLSX workbook writer and constants. Group-term matching lists were deduplicated.
- Test image helper consolidation has one deliberate test-fixture difference: imgutil.png_bytes() with no arguments now defaults to 16x16 rather than the old imgutil default of 1x1. png() remains 1x1, and explicit dimensions/extra chunks remain supported. This is not application image-processing behavior, but the fixture change should not be described as byte-identical.

### Security and operational changes, not mere reformatting

- WhatsApp verification defaults to enabled unless explicitly disabled for development/tests.
- Verification codes are stored as salted PBKDF2 hashes. Existing unsalted pending codes are expired on initialization. Code candidates are deduplicated and capped before verification. The schema gains phone_verifications.salt.
- FCM token-account transfer is audited.
- Ignore/release checks cover sensitive files and backups. Dependencies are centralized. Deployment code adds a test prerequisite and an in-repository deployment script.
- The deploy workflow still triggers on a push to main. Nothing was pushed in this work. This is a deployment risk to review before any later push, not a deployment performed by this audit.

These are identifiable prior implementation changes, not evidence of permission merely because a repository document labels them owner decisions. This audit did not use repository claims as authority for a new package-ID or security-policy change.

### UI changes

Back/history handling was intentionally edited in static/shell.js, static/native.js and the extracted admin/index/shop/shops scripts. It is not correct to call all extracted scripts byte-for-byte copies. Service-worker cache version changes from v160 to v161 and its shell list includes the extracted scripts.

Relevant prior commits include a053216, f9f8921, f0f829a, f5d87e7 and 65128ac. This comparison did not perform a new real-phone visual test.

### Android feature snapshot

The feature snapshot's capacitor.config.json, build_aab.sh, check_manifest.py and android-deps-preflight.yml match the unified versions. The supplied icon resource is present. The other feature workflow differences are:

- android-apk.yml uses npm ci --no-audit --no-fund instead of npm install.
- android-release-aab.yml accepts a VERSION suffix after phase-N.

The package identifier in the delivered source is com.tarekmarket.app. The publish_stable_apk input is preserved, defaults to false, and gates only the stable APK publication step. This audit neither changed the identifier nor verified Play/Firebase ownership. Earlier successful debug builds are not proof of release-signing or store compatibility.

## Route/schema preservation checks

Static source inventories show 157 route strings and 83 CREATE-table names in both Latest and unified. No Latest route string or CREATE-table name is missing. Old main has 20 fewer route strings and 10 fewer CREATE-table names than unified. These are source inventories, not a proof that every route's runtime semantics are unchanged.

A fresh database has 81 application tables, 142 foreign keys and 69 indexes. Two extra CREATE names are temporary rebuild names. Existing DATABASE.md language reporting 85 tables combines the 81 with four FTS shadow tables. That wording is misleading and remains a documentation issue; the CI-path-only correction did not change it.

## Old branches: preserved does not mean merged

93 original refs were inspected after excluding HEAD aliases. 66 have commits beyond their merge-base with 685a0bb. This is a different metric from the old report's 49 branches with non-equivalent cherry-picked commits. Neither number proves content loss.

The branch-path-review.json records changed paths and exact-blob mismatches. A mismatch is not a semantic loss verdict: unified files were refactored, and many branch tips are older alternatives.

Confirmed branch-only executable/test files absent from unified:

| Branch content | Classification |
|---|---|
| feature/cart-pharmacy-isolated: shop.py, test_shop_cart_contract.py, test_shop_cart_dispatch_isolation.py | Deliberately deferred new shared-pharmacy-cart feature. Not merged; retained in the all-refs bundle. |
| test/responsive-seo-ci: .github/workflows/safe-preview-checks.yml | Never present in original main history. Separate unmerged CI alternative, not lost by restructuring. |
| review/account-orders-history-20261111: test_phase92_account_orders.py | Never present in original main history. Branch test/implementation variant not incorporated wholesale. |
| fix-account-loading-root-cause-20261103 and related restore branch: test_phase88_account_loading.py | Absent before unification too. Original main contains explicit rollback and restore history, including f297b4e, 5cddbbd and 86ab26b. Not a newly deleted test. |

The current index script has active/past delivery-order filtering and pordCards. It does not have the older deliveryOrderBuckets helper. This shows a changed implementation, not established loss of account history. startHomePromo, app-install-prompt.js, test_home_campaigns.py and test_phase106_home_footer_sheet.py are present.

Other differing old branch implementations, including homepage campaigns, mascot integration, marketplace ad management, smart install promotion, courier/shop panels and navigation, remain preserved as alternatives. The previous report's blanket claim that all such work entered main later is too strong. Exact feature equivalence across every historical branch has not been proven. The evidence supports snapshot preservation and specific classifications above, not an unconditional all-branches-merged claim.

## Actual accidental regression found and corrected

The tests/ move in 3f5626b left 12 root-level test references across two py_compile commands:

- homepage-full-regression.yml: 11 missing tests/ prefixes.
- marketplace-review.yml: one missing tests/ prefix for test_phase83_shop_identity.py.

Those jobs would fail even though the files still existed. Additionally, both baseline jobs still searched only the repository root and would miss the moved suite once main used the new layout. Root-only compile discovery also omitted tests/.

Correction:

- Fixed all 12 py_compile paths.
- Baseline loops now inspect both root and tests/, skipping nonexistent glob expansions. The root fallback preserves the older baseline test fetched by git show.
- Both workflows' Python discovery includes root and tests/.
- Current README/HANDOFF and phase/step invocation examples use tests/ paths. Historical result statements and archived documents remain historical, not rewritten as newly run results.
- Rollback tag created first: stable-before-ci-path-audit, pointing to 7bda368.

## Validation of correction

- All seven workflow YAML files parsed.
- Every explicit workflow python -m py_compile command executed locally and succeeded.
- All root/tests Python files compiled.
- git diff --check and check_versions.py succeeded.
- Complete 197-script gate rerun: 191 passed first pass; six failed from parallel port collisions and passed individually. Final result: 197/197. This is 197 scripts, not 197 individual assertions. Existing quarantine remains three tests.
- No remote GitHub workflow run was performed. The full-suite local gate and command-level checks do not mean every historical workflow job has run successfully on GitHub. Some workflow-wide loops still run all tests rather than the quarantine-aware run_tests.sh gate; those are existing semantics, not silently changed here.

## Remaining limits

No new end-to-end phone visual test, release build, real push delivery, deployed-site test, Play/Firebase check or production migration was performed. The audit does not claim otherwise. No code outside CI discovery/path references was changed in this correction. The new complete package supersedes the 7bda368 ZIP for this CI fix only; the earlier all-refs bundle remains the archive of historical branches.
