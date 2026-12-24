# HCP Secondary Suite — PC package

Version: 1.1.0 — 2026-12-24

Runs the registered SECONDARY suite for the Atilano-Barbosa & Barrios (2023)
lmPerm critique on this PC: stress scenarios (variance asymmetry both ways,
the paper's full covariate set, correlated families), response rescaling
(x1, x0.01, x0.001, x1000), positive controls (d = 0.3 / 0.5 / 0.8), correlated
families of tests with Holm (correction-audit T5(b)), and the real-data
random-split check on the open FreeSurfer measures at `E:\HCP_1200`.
Design, seeds, and decision rules are frozen in `REGISTRATION.md` — read it
before running; the suite implements exactly what it says.

Total at default scale: 2,160,000 replicates in 450 chunks, run by parallel
workers (you choose how many at startup; the default is physical cores - 2
= 6 on this machine — hyperthreading threads never inflate the count). Rough wall-clock
estimate from the reference VM timings: several hours (likely 4–8 h); the
progress display shows a live ETA. Every chunk saves its own CSV the moment
it finishes, and re-running resumes — an interruption costs at most one
chunk per worker.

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

## Run instructions (PowerShell 7)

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
   **First thing — before any worker launches and before any test runs —
   it builds the measures file** `work\measures.csv` from the HCP data
   (step 0) and prints its full path and subject count. You can copy that
   one file out immediately (e.g. to hand over for the public repository);
   you do not need to wait for the suite. If a complete `measures.csv`
   already exists it is kept (`-ForcePrep` rebuilds it); if the HCP path
   is missing, the run stops at step 0 with a named error and nothing else
   runs. Then it launches the workers, prints per-arm and total progress
   with ETA every 15 s, and aggregates results into `RESULTS-PC.md` when
   finished. Closing the window does not kill workers already launched;
   re-running `Run-Suite.ps1` later resumes the missing chunks.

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

The measures file `work\measures.csv` exists from the first minute of the
run (step 0) — copy it out and hand it over any time. At the end, send back
`RESULTS-PC.md` plus the `work\` folder (chunk CSVs and logs) — zip them
and hand them over, or say the run is done and they can be read off the PC.
`RESULTS-PC.md` alone carries every headline number and verdict.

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
  caught returning NA on REAL HCP files — the parser now also accepts the
  `CorticalWhiteMatter*` header spellings real aseg.stats uses (not just
  `CerebralWhiteMatterVol`), and the choroid-plexus row match is
  case-insensitive (real files spell it `Left-choroid-plexus`). Verified
  against 3 real staged HCP subjects (100206, 100307, 100408): all 8
  measures populated for all 3, and the two fixed measures match
  independent recomputation from the raw stats files to full printed
  precision (100206: cort_wm_icv 0.291299684310879, choroid_l_icv
  0.000855395164001405); the other 6 are byte-identical to the previously
  verified values.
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
