All 13 large instances × 3 seeds (42, 43, 44), built by scripts/benchmark_large_seeds.jl --combined-13x3.
Inputs (read only):
  seed 42: results/benchmark_large_v1 (ta41, ta61, swv12, ta71; our 5 methods)
  seed 42: results/benchmark_large_cpsat_v1 (ta41, ta61, swv12, ta71; CP-SAT)
  seed 43: results/benchmark_large_v1_seed43 (ta41, ta61, swv12, ta71; all 7 methods)
  seed 44: results/benchmark_large_v1_seed44 (ta41, ta61, swv12, ta71; all 7 methods)
  seed 42: results/benchmark_large_v2 (swv11, ta31, ta51, ta72; all 7 methods)
  seed 43: results/benchmark_large_v2_seed43 (swv11, ta31, ta51, ta72; all 7 methods)
  seed 44: results/benchmark_large_v2_seed44 (swv11, ta31, ta51, ta72; all 7 methods)
  seed 42: results/benchmark_large_v3 (ta21, yn1, ta42, ta62, swv13; all 7 methods)
  seed 43: results/benchmark_large_v3_seed43 (ta21, yn1, ta42, ta62, swv13; all 7 methods)
  seed 44: results/benchmark_large_v3_seed44 (ta21, yn1, ta42, ta62, swv13; all 7 methods)
Flags (comparison_all.csv, per_instance.csv): MISSING = no result; STALLED (unrepaired) = scripts/stall_check.py
  finds the run stalled. Flagged cells are listed but excluded from every statistic, rank and win count.
Definitions:
  gap = (final makespan − reference) / reference (reference values: each folder's reference_values.csv);
  primal integral = mean primal gap [%] over 0…1200 s (step function).
  rank_all / rank_our5: rank by final makespan per instance-seed among all valid methods / among random, gurobi,
  A v2, B v2, C v3 (1 = best, ties averaged). best_of_our_five: best (incl. ties) of our five methods.
  per_instance.csv: per instance × method over the valid seeds: median / mean / min / max makespan and gap,
  sample std of the gap, median / mean primal integral, median_seed = seed whose final makespan is the median
  (odd number of valid seeds; ties → lower primal integral), mean ranks, and ranks of the per-instance medians.
  summary.csv: per method over all instance-seed pairs (39 with complete data) and, prefixed med_, the same
  statistics on the 13 per-instance medians; wins/losses/ties = strictly smaller / larger / equal final
  makespan vs random, CPSAT_1w and C v3 (PolicyC_Dynamic_v3).
  pairwise.csv: every pair of methods, wins/losses/ties over the instance-seed pairs, and a two-sided sign test
  (Binomial(n, 1/2), ties dropped) on the 13 per-instance median makespans.
  family.csv: mean of the per-instance median gaps per family: SWV = swv11/swv12/swv13; 20x20 = ta21/yn1; 30 jobs = ta31/ta41/ta42; 50 jobs = ta51/ta61/ta62; 100x20 = ta71/ta72
Plots: anytime_gap_all13_seed42/43/44.png, anytime_gap_all13_median.png (median-seed run per instance × method),
  final_gap_strip.png (final gap per seed, black bar = median), free_y_distribution.png (all seeds),
  median_sub_time.png / share_time_limit.png (mean over the seeds).
written: 2026-11-28T18:30:50.982
