# Seed comparison: seed 42 (results/benchmark_large_v1 + results/benchmark_large_cpsat_v1) vs seed 43

Same configuration except the seed (fix-and-optimize RNG, Gurobi Seed, CP-SAT random_seed); 20-minute runs.
Rank = by final makespan among the 7 methods per instance (1 = best, ties averaged).

## Ranking per instance

| instance | seed 42 (best → worst) | seed 43 (best → worst) | changed |
|---|---|---|---|
| ta41 | CPSAT_8w < CPSAT_1w < B v2 < C v3 < random < A v2 < gurobi | CPSAT_8w < CPSAT_1w < B v2 < C v3 < random < A v2 < gurobi | no |
| ta61 | CPSAT_8w < C v3 < B v2 < random < CPSAT_1w < gurobi < A v2 | CPSAT_8w < B v2 < C v3 < random < CPSAT_1w < A v2 < gurobi | gurobi 6.0→7.0, A v2 7.0→6.0, B v2 3.0→2.0, C v3 2.0→3.0 |
| swv12 | CPSAT_8w < CPSAT_1w < B v2 < C v3 < random < A v2 < gurobi | CPSAT_8w < CPSAT_1w < B v2 < C v3 < random < A v2 < gurobi | no |
| ta71 | CPSAT_8w < B v2 < random < C v3 < A v2 < gurobi < CPSAT_1w | CPSAT_8w < C v3 < CPSAT_1w < B v2 < random < A v2 < gurobi | random 3.0→5.0, gurobi 6.0→7.0, A v2 5.0→6.0, B v2 2.0→4.0, C v3 4.0→2.0, CPSAT_1w 7.0→3.0 |

Mean rank over the instances (seed 42 → seed 43): random 4.25 → 4.75, gurobi 6.5 → 7.0, A v2 6.0 → 6.0, B v2 2.75 → 3.0, C v3 3.5 → 3.25, CPSAT_1w 4.0 → 3.0, CPSAT_8w 1.0 → 1.0

## Largest primal-gap differences (seed 43 − seed 42)

| instance | method | gap seed 42 | gap seed 43 | difference | makespan 42 → 43 |
|---|---|---|---|---|---|
| swv12 | B v2 | 15.42 % | 20.51 % | 5.09 % | 3466 → 3619 |
| ta71 | CPSAT_1w | 10.4 % | 6.57 % | -3.83 % | 6032 → 5823 |
| ta41 | gurobi | 20.27 % | 16.85 % | -3.42 % | 2427 → 2358 |
| swv12 | A v2 | 29.5 % | 32.9 % | 3.4 % | 3889 → 3991 |
| swv12 | C v3 | 20.01 % | 23.04 % | 3.03 % | 3604 → 3695 |
| ta61 | CPSAT_1w | 12.52 % | 9.52 % | -3.0 % | 3227 → 3141 |
| ta61 | A v2 | 13.42 % | 10.6 % | -2.82 % | 3253 → 3172 |
| swv12 | CPSAT_8w | 4.4 % | 1.93 % | -2.46 % | 3135 → 3061 |

Mean absolute gap difference: 1.5 %; per method: random 0.69 %, gurobi 1.31 %, A v2 1.93 %, B v2 2.27 %, C v3 1.11 %, CPSAT_1w 2.15 %, CPSAT_8w 1.0 %
