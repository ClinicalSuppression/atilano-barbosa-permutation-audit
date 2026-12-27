# Completed A6 evidence release

Read the [full critique](CRITIQUE.md) or [final audit report](REPORT.md). These are freely readable working documents; no journal submission or peer-review acceptance is claimed.

The [public evidence ZIP](a6-evidence-public.zip) contains the 460 original aggregate CSV chunks, 460 receipts, design, source code and original manifest. Nine records have documented public-release redactions (two machine-local paths and seven documentation, comment or diagnostic-message wording changes), so use the [public evidence manifest](public-evidence-manifest.json) to verify this ZIP instead of treating it as a restart checkpoint. See the report for provenance and limitations.

For independent verification, use the [aggregate JSON](independent-aggregate.json), [R aggregate CSV](R-independent-aggregate.csv), [same-seed replay](independent-s2x1-c0001-replay.csv), [verification script](verify-aggregate.R) and [verification notes](verification-notes.md). Extract the ZIP to a new directory, then use the pinned R and package described in the suite documentation. The verification and replay scripts accept that extracted root as their first argument. Reproduction of S5 also requires separately obtained inputs subject to HCP terms. The local paths in the extracted configurations are placeholders.
