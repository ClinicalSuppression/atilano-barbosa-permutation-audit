# Reproducing the audit

The final evidence is the A6 release (suite 1.4.1), not the earlier A3 directory (suite 1.2.0). The original run used R 3.6.3, lmPerm 2.1.0 and PowerShell 7.4.6 on Linux. The software versions and input hashes are recorded in the [run manifest](a6-final-2026-12-27/suite/work/run-manifest.json). The original source and results are preserved. Public Git history was rewritten on 28 December 2026 to normalize writing and remove nonessential wording. Prior commit identifiers are superseded; the original run manifest, private checkpoint and private repository backup remain unchanged. The public source copy contains seven text-only redactions; their original and public hashes are listed in the public evidence manifest. The historical versioned design retains candidate status and approval language as it was at execution; publication of the evidence is not proof of prospective registration.

## Verify the evidence without rerunning the simulation

1. Download the [public evidence ZIP](a6-final-2026-12-27/a6-evidence-public.zip) and its [member hash manifest](a6-final-2026-12-27/public-evidence-manifest.json). The public archive contains 957 members, including 460 aggregate chunks and 460 receipts. Its SHA-256 and every member's SHA-256/size are recorded separately from the original checkpoint manifest.
2. Verify the public ZIP and members (Python 3, standard library, run from the repository root):

    ~~~python
    import hashlib, json, pathlib, zipfile
    root = pathlib.Path("a6-final-2026-12-27")
    archive = root / "a6-evidence-public.zip"
    m = json.loads((root / "public-evidence-manifest.json").read_text())
    assert hashlib.sha256(archive.read_bytes()).hexdigest() == m["public_evidence_sha256"]
    with zipfile.ZipFile(archive) as z:
        assert set(z.namelist()) == set(m["members"])
        for name, receipt in m["members"].items():
            raw = z.read(name)
            assert len(raw) == receipt["bytes"]
            assert hashlib.sha256(raw).hexdigest() == receipt["sha256"]
    print("All public evidence members verified")
    ~~~

3. Extract into a new directory. Use the pinned R version and install lmPerm 2.1.0 from the [CRAN archive](https://cran.r-project.org/src/contrib/Archive/lmPerm/lmPerm_2.1.0.tar.gz) (archive SHA-256 is in the root README). Run the separate computational checks against the extracted root, not against the Git checkout:

    ~~~sh
    Rscript --vanilla a6-final-2026-12-27/verify-aggregate.R /path/to/extracted
    Rscript --vanilla a6-final-2026-12-27/independent-replay.R /path/to/extracted
    ~~~

   The first validates every chunk and pools the 56 groups, writing its CSV beside the extracted directory. The second reruns a full 10,000-position registered S2 chunk and compares the identity/tally fields. The replay is compute-intensive. Neither reruns all arms. Reference outputs are linked in the [release index](a6-final-2026-12-27/README.md).

The ZIP is not a restart checkpoint: nine records were redacted for public release, while the historical checkpoint manifest inside the ZIP preserves the original member hashes. The public manifest distinguishes the two path redactions and the seven text-only wording redactions. Do not replace those hashes to make the public file appear restorable.

## S5 data and exact extraction

The complete derived S5 table is published at [data/s5-measures.csv](data/s5-measures.csv) under the [HCP Open Access Data Use Terms](data/HCP-DATA-USE-TERMS.md). It is outside the aggregate-only ZIP. Its fingerprint equals the recorded run input fingerprint. Use the [data dictionary and provenance](data/README.md) to check it.

For direct S5 chunk replay, start R 3.6.3 from the repository root with lmPerm 2.1.0 installed and accessible. This calls the frozen scientific function directly, not the production worker/controller:

~~~r
library(lmPerm)
stopifnot(as.character(getRversion()) == "3.6.3",
          as.character(packageVersion("lmPerm")) == "2.1.0")
RNGkind("Mersenne-Twister", "Inversion", "Rejection")
s <- "a6-final-2026-12-27/suite/R"
source(file.path(s, "common.R"))
source(file.path(s, "chunk-lib.R"))
m <- read_measures("data/s5-measures.csv")
stopifnot(nrow(m) == 1113L, all(vapply(m[S5_MEASURES],
                                     function(x) sum(!is.na(x)), integer(1)) == 1113L))
# Optional full registered chunk (slow):
# output <- run_chunk("s5_real", 1L, 10000L, m)
~~~

To regenerate from the original HCP source, register and accept the HCP Open Access terms, obtain the canonical S1200 FreeSurfer stats-only data, and stage exactly the three files per subject in subject/T1w/subject/stats/. Do not include other stats files in the canonical tree. The source archive fingerprint, required counts and numerical units are in the data README. Run from the repository root, using new output paths:

~~~sh
python a6-final-2026-12-27/input-prep/normalize-hcp-aparc.py /path/to/canonical /path/to/new-normalized
Rscript --vanilla a6-final-2026-12-27/suite/R/prep-s5.R /path/to/new-normalized /path/to/new-measures.csv /path/to/prep.log
python a6-final-2026-12-27/input-prep/check-cache.py /path/to/canonical /path/to/new-measures.csv
~~~

Windows R may write CRLF newlines; byte-normalize to LF before comparing the SHA-256. The same source archive, exact normalizer and parser independently reproduced the original hash on 28 December 2026.

For a new full production run, use a **fresh private copy** of the frozen A6 code without the historical work directory/manifests. Configure paths and the pinned runtime, use normalized source stats for S5, and read the versioned [registration](a6-final-2026-12-27/suite/REGISTRATION.md) and current launcher code before choosing the bounded batch and resource settings. The original README in that source snapshot predates several launcher safeguards; the current A6 controller requires fresh input preparation, explicit approval and a bounded batch size rather than accepting an unsealed pre-existing cache. The older A3 launcher is not the final implementation. A full 2.26-million-position production run is not required to verify the published aggregate results.

## Tests and limitations

The 21 regression/fixture files in the [A6 suite tests](a6-final-2026-12-27/suite/tests/) were recovered from the original 1.4.1 review candidate. All 32 manifest-listed source hashes matched the completed run before public-release redactions. Seven source/documentation files now have separate original and public hashes, and three test files have label-only changes (including a fixture variable rename). Tests were excluded from the aggregate checkpoint and are published separately with their current [checksums](a6-final-2026-12-27/suite/TEST-SHA256SUMS.txt). Some tests require the pinned R/lmPerm environment, PowerShell, Python or a Linux fixture environment. Run them only in a disposable synthetic test directory. The original checkpoint and source remain preserved separately; the public copies are labeled distinctly.

The older primary million-run's complete seed/tally ledger was not recovered. Its summary is labeled as reported rather than independently verified. The final A6 results have distinct evidence; the audit does not recreate the original article's restricted data or actual group associations. The complete prospective approval chronology also remains undocumented. See the [critique](a6-final-2026-12-27/CRITIQUE.md) and [report](a6-final-2026-12-27/REPORT.md) for these limitations.
