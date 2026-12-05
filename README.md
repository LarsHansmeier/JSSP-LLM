# OR Lab B: JSSP with a MIP model, fix-and-optimize and neighbourhood policies

Job shop scheduling with a JuMP/Gurobi MIP model and a fix-and-optimize matheuristic. Three neighbourhood-selection policies (A, B, C) are compared with a random baseline, the full model and CP-SAT on 12 large instances (Taillard, SWV, Yamada–Nakano) × 3 seeds, 20 minutes per run.

## Folder structure

| Folder | Content |
|---|---|
| `src/` | final solution: model, fix-and-optimize loop, policies A/B/C, checker, instance loader (module `JSSPLab`) |
| `src/development/` | Policy D (hybrid), developed but not part of the final solution |
| `scripts/` | final experiments: benchmark drivers, CP-SAT, calibration, report figures (`make_report_figures_v2.jl` with the shared style `report_style.jl`), stall check, setup |
| `scripts/queues/` | shell chains that ran the final benchmark unattended |
| `scripts/development/` | development benchmark (60 s; ft10, la21, ta01, swv12), tuning, early anytime experiments, example |
| `scripts/development/verification/` | checks: smoke run and before/after outputs of the repository restructuring, replay of the Policy A release budget (`policyA_budget/`) |
| `scripts/archive/` | superseded scripts (report figures v1) |
| `results/` | final results: `benchmark_large_*` (3 instance groups × seeds 42/43/44), CP-SAT seed 42 of group v1, three-seed evaluation, calibration, report figures |
| `results/development/` | development benchmarks of all policy versions and early experiments |
| `results/archive/` | superseded evaluations (`*_combined*`), smoke tests, queue state, report figures v1 |
| `data/instances/` | JSPLIB instances and metadata (`jsplib/`), `ft06.txt`, `example3x3.txt` |
| `test/` | test suite (`runtests.jl`) |
| `llm_logs/` | documentation of the LLM use: chat protocols (`chats/`), Claude Code session summaries (`claude_code/`) and raw session transcripts (`claude_code_raw/`) |

## Where the final solution lives

| Part | File | Function / method name |
|---|---|---|
| MIP model (full model) | `src/model.jl` | `build_model`, `solve_model` (method `gurobi`) |
| Fix-and-optimize loop | `src/matheuristic.jl` | `random_fao` |
| Random baseline | `src/matheuristic.jl` | `random_free` (method `random`) |
| Policy A (score-based, budget fill) | `src/score_based.jl` | `policyA_selector(fill_budget = true)` (method `PolicyA_ScoreBased_fill`) |
| Policy B (structural neighbourhoods, v2) | `src/structure_based.jl` | `policyB_v2_selector` (method `PolicyB_StructureBased_v2`) |
| Policy C (adaptive control, v3) | `src/dynamic_v3.jl` | `policyC_v3_selector` (method `PolicyC_Dynamic_v3`) |
| Feasibility checker | `src/checker.jl` | `check_schedule` |
| Instances, start solution, bounds | `src/instance.jl`, `src/jsplib.jl`, `src/initial.jl`, `src/bounds.jl` | `load_jsplib`, `initial_schedule`, `lower_bound` |

**Files that also contain earlier versions:**
- **Mixed files:** `score_based.jl` (Policy A top-k variant) and `structure_based.jl` (Policy B v1, fill variant, v3) also hold superseded versions. They are kept whole because the final versions share their code.
- **Old Policy C:** `src/dynamic.jl` (C v1) and `src/dynamic_v2.jl` (C v2) are superseded but stay in `src/`, because Policy C v3 calls their functions.
- **Window selection:** `src/reference_neighborhoods.jl` holds the window selection used in development and in the calibration.

## Setup

```bash
julia scripts/setup.jl                                   # once: install the Julia packages, test Gurobi
python3 -m venv .venv-cpsat && .venv-cpsat/bin/pip install ortools==9.15.6755   # CP-SAT (Python 3.14)
julia --project=. test/runtests.jl                       # test suite
```

The test count varies slightly between runs, because some tests check every iteration of a run with a wall-clock limit; all must pass. All drivers write `environment.txt` (machine, Julia/Gurobi/Python/OR-Tools versions) into their result folder.

## Reproducing the results

Every command is run from the repository root. Each run takes 1200 s, and the drivers run one at a time.

**Crash safety:**
- A run is written to `<folder>/runs/<instance>__<method>.tmp` and renamed when complete.
- A restart skips completed runs (`DONE`).
- So running a driver again on an existing result folder only re-aggregates. To reproduce from scratch, use a new `--out=` folder where the driver supports it.

### Final benchmark (12 evaluation instances + swv12 × 7 methods × 3 seeds)

Instance groups: v1 = ta41, ta61, swv12, ta71; v2 = swv11, ta31, ta51, ta72; v3 = ta21, yn1, ta42, ta62, swv13.

```bash
# seed 42
julia --project=. scripts/benchmark_large.jl                 # v1, 5 methods      → results/benchmark_large_v1
julia --project=. scripts/benchmark_cpsat.jl                 # v1, CP-SAT 1w/8w   → results/benchmark_large_cpsat_v1
julia --project=. scripts/benchmark_large_v2.jl              # v2, 7 methods      → results/benchmark_large_v2
julia --project=. scripts/benchmark_large_v3.jl --seed=42    # v3, 7 methods      → results/benchmark_large_v3
# seed 43
julia --project=. scripts/benchmark_seed.jl --seed=43        # v1, 5 methods      → results/benchmark_large_v1_seed43
julia --project=. scripts/benchmark_large_seeds.jl --group=v1 --seed=43 --methods=CPSAT_1w,CPSAT_8w \
      --out=benchmark_large_v1_seed43 --env-file=environment_cpsat_seed43.txt   # v1, CP-SAT (same folder)
julia --project=. scripts/benchmark_large_v2_seed.jl --seed=43                  # → results/benchmark_large_v2_seed43
julia --project=. scripts/benchmark_large_v3.jl --seed=43                       # → results/benchmark_large_v3_seed43
# seed 44 (7 methods per group)
julia --project=. scripts/benchmark_large_seeds.jl --group=v1 --seed=44         # → results/benchmark_large_v1_seed44
julia --project=. scripts/benchmark_large_seeds.jl --group=v2 --seed=44         # → results/benchmark_large_v2_seed44
julia --project=. scripts/benchmark_large_seeds.jl --group=v3 --seed=44         # → results/benchmark_large_v3_seed44
# three-seed evaluation (reads the folders above)
julia --project=. scripts/benchmark_large_seeds.jl --combined-13x3              # → results/benchmark_large_combined_13x3
```

**Useful options:**
- `--dry-run` prints the full configuration of every planned run without solving: `benchmark_seed.jl`, `benchmark_large_v2_seed.jl`, `benchmark_large_v3.jl`, `benchmark_large_seeds.jl`.
- `--check` validates a folder, and `--aggregate` rebuilds the aggregated CSVs and plots.
- `python3 scripts/stall_check.py results/<folder> --scan-dir=<dir>` checks runs for machine-sleep stalls.

`scripts/queues/` holds the unattended chains that ran these commands (`queue_seed43.sh`, `queue_v2_repair_seed43.sh`, `queue_v3.sh`, `queue_cpsat43_seed44.sh`). They contain absolute paths of the original machine.

### CP-SAT

`scripts/benchmark_cpsat.jl` covers group v1, seed 42 (above). All other CP-SAT runs are the methods `CPSAT_1w`/`CPSAT_8w` of the benchmark drivers.

The solver itself is `scripts/cpsat_jssp.py`, warm-started with the same initial schedule, which `scripts/export_instances.jl` exports:

```bash
julia --project=. scripts/export_instances.jl --out=<dir> --instances=ft06
.venv-cpsat/bin/python scripts/cpsat_jssp.py --input <dir>/ft06.json --output <dir>/ft06_cpsat --workers 1 --time 5 --seed 42
```

### Calibration (sub-problem size vs. difficulty)

**Caution:** without `CALIB_SMOKE` these scripts write into their result folders (`results/calibration_v1`, `results/calibration_v2/seed<SEED>`) and replace the files there. The same applies to `make_report_figures_v2.jl` without `REPORT_FIGURES_OUT`.

```bash
julia --project=. scripts/calibrate_subproblems.jl                      # seed 42 → results/calibration_v1  (≈ 20 min)
CALIB_SEED=43 julia --project=. scripts/calibrate_subproblems_seed.jl   # → results/calibration_v2/seed43   (≈ 20 min)
CALIB_SEED=44 julia --project=. scripts/calibrate_subproblems_seed.jl   # → results/calibration_v2/seed44
CALIB_SMOKE=<dir> julia --project=. scripts/calibrate_subproblems_seed.jl   # 1-minute functional test into <dir>
```

### Report figures and tables

```bash
julia --project=. scripts/make_report_figures_v2.jl                     # → results/report_figures_v2  (≈ 1 min, no solver)
REPORT_FIGURES_OUT=<dir> julia --project=. scripts/make_report_figures_v2.jl   # same, into another folder
```

It reads the final benchmark folders, `calibration_v1`/`calibration_v2` and the development folders in `results/development/`, cross-checks against `benchmark_large_combined_13x3`, and runs the stall check on every input. `results/report_figures_v2/README.md` documents every figure and table; `FACTS.md` there answers the factual questions about the code.

## Development and archived material

- **Development:** `src/development/` (Policy D), `scripts/development/` (development benchmark `benchmark_window.jl`, tuning, anytime experiments) and `results/development/` (one folder per developed policy version, e.g. `benchmark_policyB_v2`).
- **Archive:** `scripts/archive/` and `results/archive/` hold superseded evaluations and figures, smoke tests and the state of the last benchmark queue.

## Repository restructuring (Dec 2026)

Commit 9e5a674 moved all result folders into `results/old:specific/`. After that, the benchmark drivers could no longer find their inputs: they look up `results/benchmark_large_*` directly, so for example `benchmark_large_seeds.jl --dry-run` failed with "no file at results/benchmark_large_v1/reference_values.csv".

The restructuring on branch `refactor/repo-structure` moved the final folders back to `results/` (development and superseded ones into `results/development/` and `results/archive/`). This makes those inputs reachable again.

Nothing else changed functionally. The tests, a deterministic smoke run and the CSV checksums of the figure script were verified before and after (outputs in `scripts/development/verification/baseline/`). The moves are recorded in the git history (merge commit `2e9002f`).
