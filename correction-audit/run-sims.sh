#!/bin/bash
# Correction-audit simulation driver: one stream, sequential chunks, skip-if-done.
cd ~/workspace/your_files/atilano-barrios-commentary/correction-audit || exit 1
R=~/workspace/tools/r363/bin/Rscript
echo "START $(date -Is)"
for r in 1 2 3; do for c in 01 02 03 04 05 06 07 08 09 10; do $R t2.R $r $((10#$c)); done; done
$R t2perm.R 1
$R t2perm.R 2
for s in 1 2 3 4; do for c in 01 02 03 04 05 06 07 08 09 10; do $R t3.R $s $((10#$c)); done; done
for c in 01 02 03 04 05 06 07 08 09 10; do $R t3b.R $((10#$c)); done
for r in 2 3; do for c in 01 02 03 04 05 06 07 08 09 10; do $R t4.R $r $((10#$c)); done; done
$R t4boot.R
for c in 1 2 3 4; do $R t6.R $c; done
echo "ALL DONE $(date -Is)"
