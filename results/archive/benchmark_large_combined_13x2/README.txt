All 13 large instances × 2 seeds, rebuilt by scripts/benchmark_large_seeds.jl --combined-13x2 (inputs read only):
  seed 42: results/benchmark_large_v1 (ta41, ta61, swv12, ta71; our 5 methods)
  seed 42: results/benchmark_large_cpsat_v1 (ta41, ta61, swv12, ta71; CP-SAT)
  seed 43: results/benchmark_large_v1_seed43 (ta41, ta61, swv12, ta71; all 7 methods)
  seed 42: results/benchmark_large_v2 (swv11, ta31, ta51, ta72; all 7 methods)
  seed 43: results/benchmark_large_v2_seed43 (swv11, ta31, ta51, ta72; all 7 methods)
  seed 42: results/benchmark_large_v3 (ta21, yn1, ta42, ta62, swv13; all 7 methods)
  seed 43: results/benchmark_large_v3_seed43 (ta21, yn1, ta42, ta62, swv13; all 7 methods)
The seed-43 CP-SAT runs of ta41/ta61/swv12/ta71 were added later to results/benchmark_large_v1_seed43
(same runner, OR-Tools 9.15, hint = the same initial schedule); every method now has 26 instance-seed pairs.
The previous version of this folder (22 CP-SAT pairs) is kept in pre_cpsat_backup/.
comparison_all.csv: one row per instance × seed × method; flag = MISSING (no result) or
  STALLED (unrepaired) (scripts/stall_check.py finds the run stalled). Flagged cells are listed but excluded
  from ranks, means, wins/losses. rank_all = among all valid methods of that instance and seed
  (n_methods_in_rank_all), rank_our5 = among random, gurobi, A v2, B v2, C v3 (1 = best, ties averaged).
summary.csv: per method; wins/losses/ties = instance-seed pairs with a strictly smaller / larger / equal final makespan
  than random resp. CPSAT_1w (pairs where both are valid).
per_instance.csv: mean over the seeds, min / max primal gap over the seeds; makespan cells show the flag if flagged.
reference values: from each input folder's reference_values.csv
written: 2026-11-27T13:05:51.502
