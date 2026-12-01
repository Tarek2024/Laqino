> **أرشيف فرع — مرجع فقط، لا يُطبّق حرفيًا.**
> المصدر: `origin/review/regression-audit-2026-10-28` عند `4b97286`. نُقل إلى main في مرحلة التوحيد S1 (2026-11-30).
> القرار في `docs/audit/BRANCH-MAPPING.md`. محتواه وصف تاريخي لحالة الكود وقت كتابته.

# Laqino regression audit — review-only branch

- Base snapshot: `main` at `9318be7a70db35c4b7ebfc5cfc29a96ccb822790` (phase-73 / cache laqino-v116).
- Historical failing run: `40523569441` on `fix/market-card-clean-meta-v112`.
- Purpose: run the existing pull-request regression workflow against the current main code and compare failures without modifying application code.
- Safety: no application files, database, deployment configuration, or production settings are changed in this branch.
- This branch is for diagnosis only. Do not merge it; no fixes are included.
