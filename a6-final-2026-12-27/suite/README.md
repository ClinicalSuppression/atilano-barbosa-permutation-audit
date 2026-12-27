# Atilano-Barbosa Permutation Audit — PC package

Version: 1.4.1 (proposed A6 review candidate; NOT APPROVED FOR EXECUTION)

Runs the registered SECONDARY suite for the Atilano-Barbosa & Barrios (2023)
lmPerm critique: stress scenarios (variance asymmetry both ways,
the paper's full covariate set, correlated families), response rescaling
(x1, x0.01, x0.001, x1000), positive controls (d = 0.3 / 0.5 / 0.8), correlated
families of tests with Holm (correction-audit T5(b)), the mechanism
experiment (five methods on identical datasets, amendment A3), and —
only when explicitly enabled on the machine holding the data — the
real-data random-split check on the open FreeSurfer measures.
Design, seeds, and decision rules are frozen in `REGISTRATION.md` — read it
before running; the suite implements exactly what it says.

Total at default scale: 2,260,000 replicates in 460 chunks, run by parallel
workers (you choose how many at startup; the default is physical cores - 2
— hyperthreading threads never inflate the count). With S5 disabled (the
shipped default) the total is 1,260,000 replicates in 360 chunks.
**Timing:** S4 chunk timing on your hardware is UNMEASURED — the old
4–8 h full-suite estimate is withdrawn, and the ~47 min/S4-chunk figure
in circulation is a scenario estimate, not a measurement. Run the
blinded timing pilot in `REGISTRATION.md` A3.8 first (one S4 chunk, one
S1c chunk, and — if S5 is enabled — one paired-S5 block; record only the
elapsed times, never the tallies), then project the full run from those
numbers; the progress display shows a live ETA once chunks complete.
Every chunk saves its own CSV the moment it finishes, and re-running
resumes — an interruption costs at most one chunk per worker.

**Extract this version FRESH.** Do not overlay it onto a folder holding
an earlier version's files; mixed-version folders are exactly how stale
code gets run by accident.

## A6 acceptance and execution gates

A6 retains the verified A5 scientific design and integrity checks. It closes the incomplete-report and orphan-receipt defects raised in the A5 review. No scientific statistics appear unless every enabled arm is complete and valid; failed production aggregation writes only AGGREGATION-STATUS.md. It does not replace the completed primary million-replicate experiment or change the registered secondary scientific design. The historical sections below are retained for context, not current operating instructions.

- Independently audit this exact package before any timing pilot. Only the owner may authorize the blinded timing pilot and subsequent production.
- The initial pilot uses six workers for capacity planning. Timing outputs contain no scientific results. An S5 pilot requires separate approval and private input; no participant measurements belong in a checkpoint or public repository.
- After independent approval and a frozen timing/budget decision, start with `Run-Suite.ps1 -Workers 6 -ApprovedA6 -MaxChunksPerBatch 6`. A partial batch exits 2, not success. Before continuing, create an aggregate-only checkpoint with `Checkpoint.ps1`, retain its externally verified SHA-256 in private durable storage, and verify recovery. Complete results require every registered chunk and its matching seal.
- Restore into a new directory, never across a changed source, configuration, runtime or input identity. Reinstall the identical pinned R/lmPerm runtime if necessary; an enabled S5 requires the identical privately reconstructed cache. A restore failure blocks execution.

The current amendment and actual acceptance report govern this release. Earlier test or timing claims below refer to historical versions.

## Historical changes in 1.2.0 (2026-12-24) — amendment A3

Full text in `REGISTRATION.md` (Amendment A3). All partial results from
earlier designs were deleted at the owner's direction; every arm runs
from zero under A1 + A2 + A3.

- **Chunk integrity contract:** one strict validator (`R/validate.R`,
  mirrored in `SuiteCommon.psm1`) is enforced by the worker's
  resume-skip, by progress, and by the aggregator. Chunk files carry a
  `suite_version` column; files from any other version are rejected as
  era mismatches and never pooled. Invalid files are named, preserved,
  and block completion — a single fabricated CSV can no longer produce
  a completed arm or a verdict (the v1.1.0 defect this fixes was
  reproduced in a separate validation test).
- **Atomic publish:** unique temp names, re-read + re-validate from
  disk before rename, refuse to overwrite.
- **Run lock:** a second `Run-Suite.ps1` launch while a run is active
  exits immediately, changes nothing, and never touches the first
  run's workers. The old path-based orphan reaping is retired; the
  try/finally stop of a run's OWN workers stays.
- **Run manifest:** `work\run-manifest.json` (version, amendment,
  SHA-256 of every source file, config, R/lmPerm/RNGkind) is written at
  launch; resuming with changed sources is a named refusal.
- **Failure propagation:** worker, validation, completeness, or
  aggregation failures exit nonzero with named causes. Exit 0 means
  complete, valid, aggregated.
- **S1d oracle:** s1d chunks gain a known-covariance Gaussian contrast
  reference (prefix `o`) — the valid reference under the simulated
  family dependence. Pooled-F and Welch are relabelled independence
  diagnostics (the A2 claim that Welch is a valid reference under
  family dependence was wrong and is corrected).
- **S1c:** the raw Welch tally is descriptive only — the aggregator
  never scores it or computes an excess against it (its null is false
  by construction in that DGP).
- **S5 modes + paired reference + data locality:** `S5Mode` in
  config.json — `disabled` (default; step 0 skipped, zero HCP data
  access), `optional` (recorded skip if data unavailable), `required`
  (preflight failure if unavailable). When S5 runs, the first 1,000
  replicates of each chunk are paired with an independent-permutation
  reference on the SAME split (100,000 paired splits per measure at the
  registered scale — PROVISIONAL pending the blinded timing pilot).
  `work\measures.csv` is participant-level data: it stays on the
  machine holding the HCP data and is never a deliverable.
- **Mechanism experiment (new arm `m1_mech`):** five methods on
  identical ideal-null datasets — aovp defaults, aovp Ca = 0.001,
  independent permutations with raw b/B counting, the same draws with
  plus-one counting, and parametric pooled F — plus paired discordance
  between the first and fourth. It isolates the counting rule exactly;
  dependence + stopping are reflected jointly; swap-chain dependence
  alone is NOT isolated (no chain tracer in this build — stated
  limitation in A3).
- **Seeds:** the S1d family map moves to its own dedicated stream
  (881000001) — the old map seed was exactly s1d replicate 99,998's
  outcome seed. Full seed ledger in A3. The smoke-seed prose is
  corrected (executed range 991002..992001; code and frozen counts
  unchanged).
- **Parser:** the subcortical row-sum fallback returns NA unless the
  complete structure set is present (no more partial "totals").
- **Reporting:** the S3 primary-run rate is one named, sourced constant
  (no hardcoded 0.076707 in the aggregator); "cleared" verdict language
  is replaced by above-nominal / below-nominal / inconclusive.

## Changes in 1.1.0 (2026-12-24)

Design amendments A1 + A2 in `REGISTRATION.md`; all partial results from
earlier designs were deleted at the owner's direction, so every arm runs
from zero under the amended design. No arm ids, seeds, or chunk sizes
changed.

- **S4 = correction-audit T5(b) as originally registered (A1):** rho grid
  {0.3, 0.45, 0.6} within each chunk, sparse effects at d = 0.65 (was
  0.5), and two procedures per replicate — the paper's aovp defaults vs
  an honest permutation test (plus-one counting, fixed 5,000 draws).
  Chunk rows are per (rho, procedure) cell; the aggregator pools and
  verdicts per cell.
- **S4 honest arm uses independent permutations (A2):** each outcome
  draws its own set of 5,000 label permutations (A1's joint scheme is
  superseded).
- **Welch reference for S1–S3 (A2):** each replicate also records a
  Welch two-sample t-test p-value (chunk columns `w05/w001/w51/w68/
  wzero`); the aggregator reports Welch rates alongside the pooled-F
  reference, which is not a valid reference under the S1 stress
  scenarios' unequal variances. For s1c the Welch tally is the raw
  two-group contrast (sandwich/HC2 is not in the pinned environment;
  see REGISTRATION.md A2).
- **Run-Suite.ps1 worker cleanup (A2):** workers are stopped on every
  exit path (try/finally), and orphaned workers from previous runs of
  this suite are reaped at startup, with the count logged.
- **Progress display:** elapsed time is wall-clock, not summed
  worker-time (SuiteCommon.psm1 `WallElapsedSeconds`).
- **Aggregator verdict wording:** an S4 FWER interval that includes .05
  now reads "no evidence that Holm fails to control FWER at this
  precision" instead of claiming control (an interval straddling .05 is
  inconclusive, not proof of exact calibration).

## Historical A3 run instructions (superseded by proposed A4 gate; do not execute as written)

1. Unzip so the folder sits at `E:\HCP-SecondarySuite\` (any folder works;
   that is the expected location).
2. Open **PowerShell 7** (pwsh) in that folder. An ordinary prompt is fine;
   Windows may ask for admin approval when the R and Rtools installers run —
   approve it. Everything installs **inside this folder**; a system R, if you
   had one, is never touched.
3. Dependency phase — must pass before anything else runs:
   ```
   .\Setup.ps1
   ```
   It prints the exact detected PowerShell version, checks/downloads/installs
   R 3.6.3 and Rtools 3.5 (SHA256-verified against pinned hashes), downloads
   and compiles lmPerm 2.1.0 from source, and runs a fidelity smoke test:
   (On Linux it installs nothing and only checks for an existing R 3.6.3 +
   lmPerm — see "Runs anywhere".)
   1,000 seeded benchmark replicates must reproduce the reference counts
   **exactly**. If anything fails it stops and says exactly what failed.
   Re-running Setup skips steps already done.
   - If Windows blocks the scripts ("not digitally signed" / execution
     policy), run instead: `pwsh -ExecutionPolicy Bypass -File .\Setup.ps1`
     (same for the other scripts), or unblock the files once with
     `Get-ChildItem -Recurse | Unblock-File`.
4. Run the suite:
   ```
   .\Run-Suite.ps1
   ```
   The run first takes an exclusive lock (`work\run.lock`): if a run of
   this suite is already active, the new launch exits immediately,
   changes nothing, and never touches the active run's workers. It then
   writes (or verifies, on resume) `work\run-manifest.json` — version,
   amendment, and SHA-256 hashes of every source file; resuming after
   the code has changed is refused by name.

   **Step 0 depends on `S5Mode` in config.json** (default `disabled`):
   with `disabled`, step 0 is skipped entirely and the run performs NO
   HCP data access at all — S1–S4 and M1 run anywhere. With `optional`
   or `required`, step 0 first builds the measures file
   `work\measures.csv` from the HCP data and prints its path and subject
   count; an existing complete file is kept (`-ForcePrep` rebuilds it).
   Under `optional`, unavailable data is a recorded skip and the other
   arms still run; under `required`, step-0 failure stops the run
   before anything else. **`work\measures.csv` is participant-level
   data: it stays on this machine. Never copy it out, publish it, or
   send it anywhere** — only the aggregate outputs (step 6 below) may
   be shared.

   Then it launches the workers, prints per-arm and total progress with
   ETA every 15 s, and — when every chunk is complete AND valid —
   aggregates results into `RESULTS-PC.md`. Any worker failure, invalid
   chunk file, or incompleteness makes the run exit nonzero with the
   causes named (invalid chunk files are preserved for investigation;
   remove one deliberately to re-run its chunk). Closing the window
   stops this run's workers via the finally block; re-running
   `Run-Suite.ps1` later resumes the missing chunks.

   **Worker choice.** Before the workers launch, an interactive run asks
   how to spread them across the CPU. It prints the detected counts —
   physical cores and logical processors are counted separately, and
   hyperthreading threads never inflate the physical number — and explains
   the choice: physical cores only gives each worker a real core to itself
   (fastest per worker, coolest and quietest); including logical cores
   (hyperthreading / SMT) typically adds about 10-30% total speed, never
   double, at the cost of higher sustained CPU temperatures, more fan
   noise, and slower individual workers. You pick the mode, then the
   number of workers (capped at the physical count, or at the logical
   count in logical mode); pressing Enter takes the defaults. Unattended
   runs never prompt: `-Workers N` wins, then `config.json` `Workers`,
   then the physical-cores-minus-2 default. `-CoreMode Physical|Logical`
   pre-picks the mode. The final choice and where it came from are printed
   in the run header and recorded in `work\progress.json`.
5. Check progress any time (even from a second window):
   ```
   .\Show-Progress.ps1          # one-shot
   .\Show-Progress.ps1 -Watch   # live refresh
   ```
6. Re-aggregate at any time (interim results are marked INCOMPLETE per arm):
   ```
   .\Aggregate.ps1
   ```

## Configuration (`config.json`)

- `InstallRoot` — where R/Rtools/library/downloads go. Empty = this folder.
- `HcpPath` — FreeSurfer data root for S5 (default `E:\HCP_1200`; on Linux
  just a path, e.g. `/data/HCP_1200`).
- `Workers` — parallel Rscript workers, used verbatim when set. 0 = the
  startup choice flow above (interactive prompt, default physical
  cores - 2; unattended runs go straight to that default). `-Workers` on
  the command line overrides both.
- `S5Mode` — `disabled` (default) / `optional` / `required`: whether
  the S5 real-data arm may access `HcpPath` at all. See step 4 above.
  An absent key means `disabled`; an unrecognised value is a hard error.
- `S5Replicates` — S5 scale knob (default 1,000,000; seeds/design unchanged).
- `RefreshSeconds` — progress refresh interval.
- `RscriptPath` — optional. Full path to the R 3.6.3 `Rscript` executable
  (or its folder). Used on Linux to find R; on Windows it is only a
  fallback note — the package's own installed R is used. Empty = auto.

## Runs anywhere

The suite is not tied to one console or one OS. Requirements are just
**PowerShell 7** plus **R 3.6.3 with lmPerm 2.1.0**:

- **Windows:** `Setup.ps1` downloads, verifies and installs R + Rtools into
  the package folder automatically (see above).
- **Linux:** `Setup.ps1` installs nothing. It checks for an existing
  R 3.6.3 (`RscriptPath` in config.json, else `Rscript` on PATH) and for
  lmPerm 2.1.0 — compiling it from the hash-verified tarball with the
  system toolchain if needed — and stops with a named message saying
  exactly what to install if the prerequisites are absent. The same
  fidelity smoke test is the hard gate on both platforms.
- **Launch from anywhere:** PowerShell (`.\Setup.ps1`, `.\Run-Suite.ps1`),
  cmd.exe (`setup.bat`, `run-suite.bat`), or bash (`./setup.sh`,
  `./run-suite.sh`). The launchers are entry points only; all logic is in
  the .ps1 scripts. Progress output is plain scrolling text — no console
  APIs — so it works in any terminal, redirected or not.

## Sending the results back

Send back `RESULTS-PC.md` plus the chunk CSVs from `work\chunks\` (they
contain tally counts and pool sizes only — no participant-level values).
`RESULTS-PC.md` alone carries every headline number and verdict.

**Never send `work\measures.csv`.** It contains subject-level brain
measures assembled from the HCP data. It is an input cache for S5 and
stays on the machine that holds the data — do not copy it out, publish
it, or include it in any archive of results. The same applies to the
raw HCP files themselves.

## PowerShell 7.7.1 compatibility

My PC runs PowerShell **7.7.1**; this package was checked against that
exact version, not just "PowerShell 7":

- All PowerShell-side tests (below) were run under the real pwsh 7.7.1 Linux
  build (its tarball SHA256 matches the official release hash
  A65A8C81E51DBC4D4F492C737B0A0C635444107748BFB470B04819932DDE79EB) and,
  for comparison, under pwsh 7.4.6. Results were identical.
- The 7.5, 7.6, 7.7 and 7.7.1 release notes / breaking-changes lists were
  reviewed for anything touching what these scripts use (Start-Process,
  process monitoring, Get-FileHash, ConvertFrom/To-Json, CSV reading,
  progress rendering, error handling). Findings: 7.7.1 is a servicing
  release (build/packaging only). 7.7 changes New-Guid's default (not used
  here) and makes Export-Csv -Append/-NoHeader mutually exclusive (the
  scripts never use Export-Csv). 7.6 renames the ThreadJob module (not used;
  workers are separate Rscript processes via Start-Process) and improves
  Start-Process -Wait polling. 7.5 changes ConvertTo-Json's BigInteger
  handling (config values are small ints/strings) and fixes
  Start-Process -PassThru ExitCode. Nothing required script changes; by
  design the scripts avoid Write-Progress, New-Guid, Export-Csv and
  ThreadJob entirely.
- Setup.ps1 prints the exact detected PowerShell version and requires 7.x;
  a version other than 7.7.1 produces a warning, not a failure.

## What was verified before delivery (on the reference VM, 2026-12-23)

- R chunk code (R 3.6.3 + lmPerm 2.1.0, the registered environment):
  every arm ran at small scale; count invariants, determinism (same seeds →
  same counts), the group-term p-value row probe, S4 Holm bookkeeping, and
  worker resume-skip (re-run changes no file, skips both chunks) all pass.
  Wilson intervals cross-checked against `stats::prop.test`.
- Smoke test: `R/bench-smoke.R` reproduces the original benchmark script's
  counts on the same seeds exactly ([114, 11, 11, 11, 9] for 1,000 reps).
- FreeSurfer parser: tested against synthetic `.stats` files written in the
  real FreeSurfer format (header-measure path, row-sum fallback for
  subcortical gray matter, per-measure NA behaviour, missing-path exit
  code). All 8 measures recovered exactly for the complete synthetic
  subject. **Parser fix (2026-12-23 rebuild):** two measures were then
  Parser changes were verified on prior reference fixtures. Participant-linked examples are omitted; future evidence must be synthetic or aggregate only.
- Linux end-to-end (pwsh 7.7.1, 2026-12-23 rebuild): the platform branch
  was exercised for real — `setup.sh` → Setup found R 3.6.3 via
  `RscriptPath`, compiled lmPerm 2.1.0 from the verified tarball, smoke
  test exact; the named failure for a missing R was also verified. A
  miniature full run via `run-suite.sh` (miniature plan, 2 workers, one
  chunk of every arm S1–S5, staged HCP data) completed: step 0 created
  `work/measures.csv` BEFORE the workers launched, plain-text progress
  printed throughout, and aggregation wrote `RESULTS-PC.md`. Step-0
  resume (existing file kept) and step-0 failure on a bad HCP path
  (named error, exit 1, nothing else ran) were both verified.
- Aggregator: tested on fabricated chunk CSVs with known counts — pooled
  rates, Wilson intervals, S4 FWER verdict, S5 per-measure rates and
  small-pool skip marking all correct.
- PowerShell (under BOTH pwsh 7.4.6 and pwsh 7.7.1): AST parse of every
  .ps1/.psm1 — zero errors. Progress math unit-tested on synthetic chunk
  files (per-arm %, overall %, S5 multi-row chunk counting, ETA arithmetic
  — all exact). Setup.ps1's check phase run on Linux: prints the detected
  version, warns when it is not 7.7.1, then stops cleanly at the Windows
  gate with exit code 1 and no side effects. `Run-Suite.ps1 -PlanOnly`
  prints the registered plan (2,160,000 reps, 450 chunks). A full miniature
  end-to-end run (2 workers, all three arm types, live progress, automatic
  aggregation) completed under pwsh 7.7.1 using the VM's R.
- Core-choice flow (2026-12-24 rebuild, pwsh 7.7.1): physical/logical core
  detection (Windows CIM `NumberOfCores`/`NumberOfLogicalProcessors`;
  Linux sysfs topology pairs with an `lscpu` fallback) and the interactive
  physical-vs-logical prompt were added. Verified: a synthetic
  8-core/16-thread sysfs fixture detects as 8 physical / 16 logical; the
  VM itself detects as 4/4; prompt flows (Physical + count, Logical +
  count, Enter-through defaults, `-Workers` bypass, unattended fallback)
  all pass in the shipped tests; miniature end-to-end runs in Logical mode
  (prompt) and with `-Workers` (unattended) completed with the choice
  recorded in `work/progress.json`. The registered R code,
  `REGISTRATION.md` and `scenarios.json` are byte-identical to the previous
  build (md5-verified in the final audit).

## What was verified for 1.2.0 / amendment A3 (on the reference VM, 2026-12-24)

Full battery on the shipped tree (R 3.6.3 + lmPerm 2.1.0; PowerShell
7.4.6 and 7.7.1):

- Smoke test: counts exactly 114, 11, 11, 11, 9 (unchanged).
- `tests/test-r-chunks.R`: 21 PASS — all chunk runners, determinism,
  resume/skip, S5 on synthetic measures.
- `tests/test-aggregate.R`: 8 PASS — pooled rates exact, s1c Welch
  descriptive-only, no "cleared" verdict language anywhere.
- `tests/test-fs-parser.R`: 5 PASS — incl. the A3 incomplete-aseg
  fixture returning NA for the subcortical total.
- `tests/test-a3.R`: 14 PASS — seed ledger (22 streams pairwise
  disjoint), S1d oracle vs brute-force full covariance (< 1e-10),
  validator accepting genuine chunks and rejecting the deliberately malformed
  one-row S4 file, pre-A3 era chunks, wrong rstart, broken nesting and
  a missing S4 cell; atomic publish refusing overwrite and invalid
  data; mechanism-arm discordance invariants; S5 paired-tally
  invariants; aggregator exiting 1 with no verdicts on invalid and on
  incomplete chunk sets.
- `tests/test-powershell.ps1`: 28 PASS under both PowerShell 7.4.6 and
  7.7.1 — incl. AST parse of all 6 scripts with 0 errors and the
  PowerShell mirror of the chunk validator against the same fixtures.
- `tests/test-e2e.ps1`: 18 PASS — miniature end-to-end run through the
  real launcher (Setup → Run-Suite → aggregation) on Linux; S5
  disabled with a bogus HcpPath completing with zero HCP access; the
  run lock (second launch exits 1, changes nothing, first run's worker
  untouched).
- S5 optional mode exercised manually through the launcher both ways:
  data present (measures parsed, paired reference tallied) and data
  missing (skip recorded in `work/s5-skipped.txt`, other arms complete,
  exit 0).

## What is NOT verified (first run on this PC will show it)

- The Windows silent installers for R 3.6.3 and Rtools 3.5 (download URLs
  and SHA256 hashes were verified from the VM; the Inno silent-install
  switches and install layout could not be run here). Setup checks the
  result of every step and stops with the exact failure if a layout differs.
- Compiling lmPerm 2.1.0 under Rtools 3.5 on Windows (verified on Linux
  only). If compilation fails, Setup prints the compiler log path
  (`work\lmperm-install.log`) — send that log back.
- Worker process behaviour under Windows Start-Process. Parsing of the
  real HCP FreeSurfer files is verified for 3 staged subjects (see above);
  the full ~1,100-subject parse happens in step 0 of the first run, which
  logs every measure's subject count before any test runs.
- Full-scale runtime on this PC (estimates above come from VM timings).
