# Seed comparison: seed 42 (results/benchmark_large_v3) vs seed 43

Same configuration except the seed (fix-and-optimize RNG, Gurobi Seed, CP-SAT random_seed); 20-minute runs.
Rank = by final makespan among the 7 methods per instance (1 = best, ties averaged).

## Ranking per instance

| instance | seed 42 (best → worst) | seed 43 (best → worst) | changed |
|---|---|---|---|
| ta21 | CPSAT_8w < CPSAT_1w < B v2 < A v2 < C v3 < random < gurobi | CPSAT_1w < CPSAT_8w < B v2 < C v3 < random < A v2 < gurobi | random 6.0→5.0, A v2 4.0→6.0, C v3 5.0→4.0, CPSAT_1w 2.0→1.0, CPSAT_8w 1.0→2.0 |
| yn1 | CPSAT_8w < CPSAT_1w < random < C v3 < B v2 < gurobi < A v2 | B v2 < CPSAT_1w < CPSAT_8w < C v3 < A v2 < random < gurobi | random 3.0→6.0, gurobi 6.5→7.0, A v2 6.5→5.0, B v2 5.0→1.0, CPSAT_1w 2.0→2.5, CPSAT_8w 1.0→2.5 |
| ta42 | CPSAT_8w < C v3 < CPSAT_1w < random < B v2 < gurobi < A v2 | CPSAT_8w < B v2 < C v3 < CPSAT_1w < random < gurobi < A v2 | random 4.0→5.0, B v2 5.0→2.0, C v3 2.0→3.0, CPSAT_1w 3.0→4.0 |
| ta62 | CPSAT_8w < CPSAT_1w < B v2 < random < C v3 < A v2 < gurobi | CPSAT_8w < CPSAT_1w < random < B v2 < C v3 < gurobi < A v2 | random 4.0→3.0, gurobi 7.0→6.0, A v2 6.0→7.0, B v2 3.0→4.0 |
| swv13 | CPSAT_8w < CPSAT_1w < B v2 < C v3 < random < A v2 < gurobi | CPSAT_8w < CPSAT_1w < B v2 < C v3 < random < A v2 < gurobi | no |

Mean rank over the instances (seed 42 → seed 43): random 4.4 → 4.8, gurobi 6.7 → 6.6, A v2 5.9 → 6.2, B v2 3.8 → 2.6, C v3 4.0 → 4.0, CPSAT_1w 2.2 → 2.3, CPSAT_8w 1.0 → 1.5

## Largest primal-gap differences (seed 43 − seed 42)

| instance | method | gap seed 42 | gap seed 43 | difference | makespan 42 → 43 |
|---|---|---|---|---|---|
| ta42 | A v2 | 18.72 % | 12.64 % | -6.09 % | 2302 → 2184 |
| ta42 | B v2 | 8.51 % | 3.56 % | -4.95 % | 2104 → 2008 |
| swv13 | B v2 | 13.14 % | 18.04 % | 4.9 % | 3512 → 3664 |
| swv13 | A v2 | 34.12 % | 29.93 % | -4.19 % | 4163 → 4033 |
| swv13 | C v3 | 20.94 % | 23.87 % | 2.93 % | 3754 → 3845 |
| ta21 | C v3 | 4.57 % | 1.89 % | -2.68 % | 1717 → 1673 |
| swv13 | random | 28.09 % | 25.64 % | -2.45 % | 3976 → 3900 |
| ta62 | A v2 | 14.57 % | 16.97 % | 2.41 % | 3287 → 3356 |

Mean absolute gap difference: 1.5 %; per method: random 1.39 %, gurobi 0.7 %, A v2 3.14 %, B v2 2.57 %, C v3 1.88 %, CPSAT_1w 0.42 %, CPSAT_8w 0.44 %
