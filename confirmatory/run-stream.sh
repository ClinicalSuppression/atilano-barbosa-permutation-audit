#!/bin/bash
source ~/workspace/tools/miniforge3/bin/activate ~/workspace/tools/r363
cd ~/workspace/your_files/atilano-barrios-commentary/permutation-test/confirmatory
stream=$1; shift
for spec in "$@"; do
  b=${spec%%:*}; s=${spec##*:}
  echo "=== batch $b seed $s start $(date -Is) ==="
  Rscript run-batch.R "$b" "$s" 100000 "batch-results-${stream}.csv"
done
echo "STREAM $stream COMPLETE $(date -Is)"
