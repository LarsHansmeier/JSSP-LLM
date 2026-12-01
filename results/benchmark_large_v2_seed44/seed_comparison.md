# Seed comparison: seed 42 (results/benchmark_large_v2) vs seed 44

Same configuration except the seed (fix-and-optimize RNG, Gurobi Seed, CP-SAT random_seed); 20-minute runs.
Rank = by final makespan among the 7 methods per instance (1 = best, ties averaged).

## Ranking per instance

| instance | seed 42 (best → worst) | seed 44 (best → worst) | changed |
|---|---|---|---|
| swv11 | CPSAT_8w < CPSAT_1w < B v2 < C v3 < random < A v2 < gurobi | CPSAT_8w < CPSAT_1w < B v2 < C v3 < random < A v2 < gurobi | no |
| ta31 | CPSAT_8w < CPSAT_1w < C v3 < random < B v2 < A v2 < gurobi | CPSAT_8w < CPSAT_1w < random < A v2 < C v3 < B v2 < gurobi | random 4.0→3.0, A v2 6.0→4.0, B v2 5.0→6.0, C v3 3.0→5.0 |
| ta51 | CPSAT_8w < CPSAT_1w < B v2 < random < C v3 < gurobi < A v2 | CPSAT_8w < CPSAT_1w < B v2 < random < A v2 < C v3 < gurobi | gurobi 6.0→7.0, A v2 7.0→5.0, C v3 5.0→6.0 |
| ta72 | CPSAT_8w < B v2 < C v3 < random < gurobi < A v2 < CPSAT_1w | CPSAT_8w < B v2 < random < gurobi < C v3 < A v2 < CPSAT_1w | random 4.0→3.0, gurobi 5.0→4.0, C v3 3.0→5.0 |

Mean rank over the instances (seed 42 → seed 44): random 4.25 → 3.75, gurobi 6.25 → 6.25, A v2 6.25 → 5.25, B v2 3.25 → 3.5, C v3 3.75 → 5.0, CPSAT_1w 3.25 → 3.25, CPSAT_8w 1.0 → 1.0

## Largest primal-gap differences (seed 44 − seed 42)

| instance | method | gap seed 42 | gap seed 44 | difference | makespan 42 → 44 |
|---|---|---|---|---|---|
| swv11 | C v3 | 22.63 % | 28.42 % | 5.78 % | 3668 → 3841 |
| ta31 | C v3 | 3.68 % | 8.28 % | 4.59 % | 1829 → 1910 |
| ta31 | gurobi | 10.77 % | 15.14 % | 4.37 % | 1954 → 2031 |
| ta51 | random | 15.0 % | 11.3 % | -3.7 % | 3174 → 3072 |
| ta51 | A v2 | 19.82 % | 16.59 % | -3.22 % | 3307 → 3218 |
| swv11 | B v2 | 21.46 % | 18.29 % | -3.18 % | 3633 → 3538 |
| ta31 | B v2 | 7.65 % | 10.66 % | 3.0 % | 1899 → 1952 |
| ta31 | random | 4.82 % | 6.8 % | 1.98 % | 1849 → 1884 |

Mean absolute gap difference: 1.65 %; per method: random 2.02 %, gurobi 1.84 %, A v2 1.72 %, B v2 2.02 %, C v3 3.34 %, CPSAT_1w 0.44 %, CPSAT_8w 0.17 %
