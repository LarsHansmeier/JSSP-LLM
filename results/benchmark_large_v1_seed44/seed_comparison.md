# Seed comparison: seed 42 (results/benchmark_large_v1 + results/benchmark_large_cpsat_v1) vs seed 44

Same configuration except the seed (fix-and-optimize RNG, Gurobi Seed, CP-SAT random_seed); 20-minute runs.
Rank = by final makespan among the 7 methods per instance (1 = best, ties averaged).

## Ranking per instance

| instance | seed 42 (best → worst) | seed 44 (best → worst) | changed |
|---|---|---|---|
| ta41 | CPSAT_8w < CPSAT_1w < B v2 < C v3 < random < A v2 < gurobi | CPSAT_8w < CPSAT_1w < B v2 < C v3 < random < A v2 < gurobi | no |
| ta61 | CPSAT_8w < C v3 < B v2 < random < CPSAT_1w < gurobi < A v2 | CPSAT_8w < random < C v3 < B v2 < CPSAT_1w < A v2 < gurobi | random 4.0→2.0, gurobi 6.0→7.0, A v2 7.0→6.0, B v2 3.0→4.0, C v3 2.0→3.0 |
| swv12 | CPSAT_8w < CPSAT_1w < B v2 < C v3 < random < A v2 < gurobi | CPSAT_8w < CPSAT_1w < B v2 < C v3 < A v2 < random < gurobi | random 5.0→6.0, A v2 6.0→5.0 |
| ta71 | CPSAT_8w < B v2 < random < C v3 < A v2 < gurobi < CPSAT_1w | CPSAT_8w < B v2 < C v3 < random < A v2 < gurobi < CPSAT_1w | random 3.0→4.0, C v3 4.0→3.0 |

Mean rank over the instances (seed 42 → seed 44): random 4.25 → 4.25, gurobi 6.5 → 6.75, A v2 6.0 → 5.5, B v2 2.75 → 3.0, C v3 3.5 → 3.5, CPSAT_1w 4.0 → 4.0, CPSAT_8w 1.0 → 1.0

## Largest primal-gap differences (seed 44 − seed 42)

| instance | method | gap seed 42 | gap seed 44 | difference | makespan 42 → 44 |
|---|---|---|---|---|---|
| swv12 | C v3 | 20.01 % | 23.61 % | 3.6 % | 3604 → 3712 |
| swv12 | B v2 | 15.42 % | 18.35 % | 2.93 % | 3466 → 3554 |
| ta41 | B v2 | 6.79 % | 9.32 % | 2.53 % | 2155 → 2206 |
| ta61 | A v2 | 13.42 % | 11.19 % | -2.23 % | 3253 → 3189 |
| ta41 | random | 12.19 % | 14.32 % | 2.13 % | 2264 → 2307 |
| ta61 | random | 6.73 % | 4.85 % | -1.88 % | 3061 → 3007 |
| ta41 | CPSAT_1w | 6.74 % | 5.15 % | -1.59 % | 2154 → 2122 |
| swv12 | A v2 | 29.5 % | 28.04 % | -1.47 % | 3889 → 3845 |

Mean absolute gap difference: 1.04 %; per method: random 1.25 %, gurobi 0.26 %, A v2 1.31 %, B v2 1.56 %, C v3 1.34 %, CPSAT_1w 0.84 %, CPSAT_8w 0.7 %
