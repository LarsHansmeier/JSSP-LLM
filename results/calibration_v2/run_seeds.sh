#!/bin/bash
# sequential calibration reruns (seeds 43, 44) with scripts/calibrate_subproblems_seed.jl
cd "/Users/larshansmeier/Repos/OR Lab B"
for s in 43 44; do
  echo "$(date '+%F %T') seed $s start"
  CALIB_SEED=$s "/Users/larshansmeier/.julia/juliaup/julia-1.13.4+0.aarch64.apple.darwin14/Julia-1.13.app/Contents/Resources/julia/bin/julia" --project=. scripts/calibrate_subproblems_seed.jl > results/calibration_v2/seed$s.log 2>&1
  echo "$(date '+%F %T') seed $s exit $?"
done
echo "$(date '+%F %T') DONE"
