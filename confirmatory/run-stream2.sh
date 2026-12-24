#!/bin/bash
source ~/workspace/tools/miniforge3/bin/activate ~/workspace/tools/r363
cd ~/workspace/your_files/atilano-barrios-commentary/permutation-test/confirmatory
stream=$1; outfile="chunk-results-${stream}.csv"; shift
for spec in "$@"; do
  IFS=: read -r b s chunks <<< "$spec"
  for c in $(seq 0 $((chunks-1))); do
    rs=$((c*10000+1))
    if [ -f "$outfile" ] && grep -q "^${b},${s},${rs}," "$outfile"; then echo "batch $b rstart $rs already done, skip"; continue; fi
    echo "=== batch $b rstart $rs seed $s start $(date -Is) ==="
    Rscript run-chunk.R "$b" "$s" "$rs" 10000 "$outfile"
    sleep 25
  done
done
echo "STREAM $stream COMPLETE $(date -Is)"
