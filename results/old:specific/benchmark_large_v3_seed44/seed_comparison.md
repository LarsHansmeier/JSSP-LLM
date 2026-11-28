# Seed comparison: seed 42 (results/benchmark_large_v3) vs seed 44

Same configuration except the seed (fix-and-optimize RNG, Gurobi Seed, CP-SAT random_seed); 20-minute runs.
Rank = by final makespan among the 7 methods per instance (1 = best, ties averaged).

## Ranking per instance

| instance | seed 42 (best → worst) | seed 44 (best → worst) | changed |
|---|---|---|---|
| ta21 | CPSAT_8w < CPSAT_1w < B v2 < A v2 < C v3 < random < gurobi | CPSAT_1w < CPSAT_8w < A v2 < B v2 < C v3 < random < gurobi | A v2 4.0→3.0, B v2 3.0→4.0, CPSAT_1w 2.0→1.0, CPSAT_8w 1.0→2.0 |
| yn1 | CPSAT_8w < CPSAT_1w < random < C v3 < B v2 < gurobi < A v2 | B v2 < CPSAT_8w < CPSAT_1w < C v3 < A v2 < random < gurobi | random 3.0→6.0, gurobi 6.5→7.0, A v2 6.5→5.0, B v2 5.0→1.0, CPSAT_1w 2.0→3.0, CPSAT_8w 1.0→2.0 |
| ta42 | CPSAT_8w < C v3 < CPSAT_1w < random < B v2 < gurobi < A v2 | CPSAT_8w < C v3 < B v2 < CPSAT_1w < random < gurobi < A v2 | random 4.0→5.0, B v2 5.0→3.0, CPSAT_1w 3.0→4.0 |
| ta62 | CPSAT_8w < CPSAT_1w < B v2 < random < C v3 < A v2 < gurobi | CPSAT_8w < C v3 < B v2 < CPSAT_1w < random < A v2 < gurobi | random 4.0→5.0, C v3 5.0→2.0, CPSAT_1w 2.0→4.0 |
| swv13 | CPSAT_8w < CPSAT_1w < B v2 < C v3 < random < A v2 < gurobi | CPSAT_8w < CPSAT_1w < B v2 < C v3 < random < A v2 < gurobi | no |

Mean rank over the instances (seed 42 → seed 44): random 4.4 → 5.4, gurobi 6.7 → 6.8, A v2 5.9 → 5.4, B v2 3.8 → 2.8, C v3 4.0 → 3.4, CPSAT_1w 2.2 → 2.8, CPSAT_8w 1.0 → 1.4

## Largest primal-gap differences (seed 44 − seed 42)

| instance | method | gap seed 42 | gap seed 44 | difference | makespan 42 → 44 |
|---|---|---|---|---|---|
| swv13 | B v2 | 13.14 % | 21.3 % | 8.15 % | 3512 → 3765 |
| ta62 | C v3 | 11.26 % | 6.76 % | -4.5 % | 3192 → 3063 |
| ta42 | B v2 | 8.51 % | 5.16 % | -3.35 % | 2104 → 2039 |
| ta62 | CPSAT_1w | 6.0 % | 9.1 % | 3.1 % | 3041 → 3130 |
| swv13 | random | 28.09 % | 25.52 % | -2.58 % | 3976 → 3896 |
| ta62 | gurobi | 15.65 % | 18.09 % | 2.44 % | 3318 → 3388 |
| ta21 | B v2 | 0.97 % | 3.35 % | 2.38 % | 1658 → 1697 |
| ta42 | A v2 | 18.72 % | 16.45 % | -2.27 % | 2302 → 2258 |

Mean absolute gap difference: 1.35 %; per method: random 0.86 %, gurobi 0.71 %, A v2 1.21 %, B v2 3.13 %, C v3 1.69 %, CPSAT_1w 0.99 %, CPSAT_8w 0.88 %
