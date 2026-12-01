# Refactor plan: repository structure (branch `refactor/repo-structure`)

Status: **Steps 1–5 done** (branch `refactor/repo-structure`, commits `115ad45`…). Previously: **steps 1–2 done.** Plan approved on 1 Dec with the answers in §4. The baseline was recorded on branch commit `bc3a71e` and later. Nothing has been moved yet.

**Ground rules**
- Every move uses `git mv`, there is one commit per step, history is never rewritten and nothing is deleted.
- Code changes are limited to path edits (`include`, `joinpath`/`@__DIR__`, hard-coded `results/…`/`scripts/…` paths, absolute paths in shell scripts).
- Data files (CSV, logs, JSON) and result files are never edited.

---

## 1. Inventory and classification

Classes:
- **a** = final solution
- **b** = final experiments (scripts and results)
- **c** = development
- **d** = archive
- **e** = tests and documentation
- **?** = unclear; see §4

### 1.1 Top level

| Path | Purpose | Class |
|---|---|---|
| `Project.toml`, `Manifest.toml` | Julia environment (CSV, DataFrames, Gurobi, JuMP, Plots) | a (stays) |
| `README.md` | old German README from the start of the assignment (21 Nov): describes only src/ up to `reference_neighborhoods.jl` | e: replaced by a new README; old one archived (§4 Q5) |
| `.DS_Store` (tracked) | macOS metadata | stays |
| `.venv-cpsat/` (not tracked; has its own `.gitignore`) | Python venv with OR-Tools 9.15 for CP-SAT | b (stays, not in git) |
| `data/instances/` (167 files) | JSPLIB instances + `instances.json`, `metadata.csv`; `example3x3.txt`, `ft06.txt` | a (stays) |
| `test/runtests.jl` | test suite (174 `@test`s) | e (unchanged) |
| `prompts/` (`README.md`, `Policy A/…`) | LLM documentation required for submission | e (stays) |
| `report/` (`.gitkeep` only) | report folder, empty | e (stays) |
| `logs/` (`.gitkeep`, `.DS_Store`) | empty | e (stays) |

### 1.2 `src/` (all included by `src/JSSPLab.jl`)

| File | Content | Class |
|---|---|---|
| `JSSPLab.jl` | main module, includes all parts, exports | a |
| `instance.jl`, `jsplib.jl` | instance data structure and reader, JSPLIB loader | a |
| `schedule.jl`, `checker.jl`, `initial.jl`, `bounds.jl` | solution representation, feasibility checker, MWKR start solution, lower bounds | a |
| `model.jl` | MIP model (full model, `solve_model`, `build_model`) | a |
| `matheuristic.jl` | fix-and-optimize loop `random_fao` + random baseline `random_free` | a |
| `score_based.jl` | Policy A: top-k variant (A v2) **and** budget-fill variant (A v3, final) | a (mixed file: stays whole) |
| `structure_based.jl` | Policy B v1, v1 fill, **v2 (final)**, v3 (rejected) | a (mixed file: stays whole) |
| `dynamic_v3.jl` | Policy C v3 (final) | a |
| `dynamic.jl` | Policy C v1 only, **but** C v3 uses its constants and functions (`POLICY_C_*`, `policyC_blocks`, `policyC_delta`) | **?** (§4 Q1), proposed: stays in `src/` |
| `dynamic_v2.jl` | Policy C v2 only, **but** C v3 uses its functions (`policyC2_fill`, `policyC2_*_order`, `_rotate`) | **?** (§4 Q1), proposed: stays in `src/` |
| `reference_neighborhoods.jl` | `window_free` (window baseline, dev) – **also used by the final calibration scripts** (45 s reference run) | **?** (§4 Q2), proposed: stays in `src/` |
| `hybrid.jl` | Policy D (hybrid), only used by the dev benchmark `benchmark_window.jl` | c → `src/development/` |

### 1.3 `scripts/`

| File | Purpose | Class |
|---|---|---|
| `benchmark_large.jl` | final benchmark, group v1 (ta41, ta61, swv12, ta71), seed 42; also the worker | b |
| `benchmark_seed.jl` | worker/driver with `--seed` (v1 seed 43; worker for all later seed runs) | b |
| `benchmark_large_v2.jl`, `benchmark_large_v2_seed.jl` | final benchmark, group v2 (seed 42 / seed 43) | b |
| `benchmark_large_v3.jl` | final benchmark, group v3 (seeds 42, 43), `--combined-13x2` | b |
| `benchmark_large_seeds.jl` | seed 44 (all groups), CP-SAT seed 43 for v1, `--combined-13x3` | b |
| `benchmark_cpsat.jl`, `cpsat_jssp.py` | CP-SAT runs (v1 seed 42) / CP-SAT solver (Python) | b |
| `export_instances.jl` | exports instances + initial schedule as JSON for CP-SAT | b |
| `calibrate_subproblems.jl`, `calibrate_subproblems_seed.jl` | calibration seed 42 / seeds 43, 44 | b |
| `make_report_figures_v2.jl` | final report figures and tables → `results/report_figures_v2` | b |
| `stall_check.py` | stall check; **needed** by the benchmark drivers and `make_report_figures_v2.jl` | b (not archive, §4 Q3) |
| `queue_seed43.sh`, `queue_v2_repair_seed43.sh`, `queue_v3.sh`, `queue_cpsat43_seed44.sh` | unattended launch chains of the final benchmark (absolute paths) | b → `scripts/queues/` |
| `setup.jl` | one-time package installation | b (stays) |
| `benchmark_window.jl` | development benchmark (ft10, la21, ta01, swv12; 60 s) incl. all policy versions | c |
| `run_anytime.jl` | early anytime comparison gurobi vs. random_fao → `results/gurobi`, `random_fao`, `comparison` | c |
| `tune_fao.jl`, `compare_tuning.jl` | parameter study random/window → `results/tuning`, `tuning_window` | c |
| `run_example.jl` | small example (loads instances, checks start solution) | c |
| `make_report_figures.jl` | report figures v1 (superseded by v2) | d |

### 1.4 `results/` (today: `results/` + `results/old:specific/`, which commit 9e5a674 created)

| Folder/file | Content | Class |
|---|---|---|
| `old:specific/benchmark_large_v1`, `_v1_seed43`, `_v1_seed44`, `_v2`, `_v2_seed43`, `_v2_seed44`, `_v3`, `_v3_seed43`, `_v3_seed44` | final benchmark (13 instances × 3 seeds) | b |
| `old:specific/benchmark_large_cpsat_v1` | CP-SAT v1 seed 42 | b |
| `old:specific/calibration_v1` | calibration seed 42 (input of C1–C3) | b |
| `benchmark_large_combined_13x3` (already at top level) | three-seed evaluation, cross-check basis of the figures | b |
| `calibration_v2` (already at top level) | calibration seeds 43, 44 | b |
| `report_figures_v2` (already at top level) | final figures/tables | b |
| `old:specific/benchmark_prev`, `benchmark_policyA_v1…v3`, `benchmark_policyB`, `_fill`, `_v2`, `_v3`, `benchmark_policyC_v1…v3`, `benchmark_policyD_v1` | development benchmark (60 s) | c |
| `old:specific/comparison`, `gurobi`, `random_fao`, `tuning`, `tuning_window` | early experiments (anytime, tuning) | c |
| `old:specific/benchmark_large_combined`, `_combined_13x2`, `_combined_2seeds` | superseded combined evaluations (8 instances / 2 seeds) | d |
| `old:specific/benchmark_large_cpsat_v1_smoke`, `benchmark_large_v1_smoke`, `benchmark_large_v2_smoke` | smoke tests | d |
| `old:specific/queue_cpsat43_seed44.log`, `.pid`, `queue_cpsat43_seed44_state/` | queue log/state of the last chain | d |
| `old:specific/.DS_Store` | macOS | d (moves along, §4 Q6) |
| `report_figures_v1` | superseded figures v1 | d |
| `report_figures_v2.zip` | zip snapshot of report_figures_v2 | d |
| `OR_LabB_Report_v5.zip` | report (LaTeX + PDF; uses its own `figures/` folder, no repo paths in the text) | e → `report/` (§4 Q4) |
| `.gitkeep`, `.DS_Store` | | stay |

---

## 2. Target tree

```
README.md                 new (§Step 5)
REFACTOR_PLAN.md
Project.toml, Manifest.toml
data/instances/           unchanged
src/                      final solution
  JSSPLab.jl instance.jl jsplib.jl schedule.jl checker.jl initial.jl bounds.jl model.jl
  matheuristic.jl         loop + random baseline
  score_based.jl          Policy A (final: fill variant)
  structure_based.jl      Policy B (final: v2)
  dynamic_v3.jl           Policy C (final)
  dynamic.jl dynamic_v2.jl     C v1/v2 – kept because C v3 builds on them
  reference_neighborhoods.jl   window_free – used by the calibration
  development/hybrid.jl   Policy D (not in the final solution)
scripts/                  final experiments
  benchmark_large.jl benchmark_seed.jl benchmark_large_v2.jl benchmark_large_v2_seed.jl
  benchmark_large_v3.jl benchmark_large_seeds.jl benchmark_cpsat.jl cpsat_jssp.py export_instances.jl
  calibrate_subproblems.jl calibrate_subproblems_seed.jl make_report_figures_v2.jl stall_check.py setup.jl
  queues/                 queue_seed43.sh queue_v2_repair_seed43.sh queue_v3.sh queue_cpsat43_seed44.sh
  development/            benchmark_window.jl run_anytime.jl tune_fao.jl compare_tuning.jl run_example.jl
  archive/                make_report_figures.jl
results/                  final results (names unchanged)
  benchmark_large_v1 … _v3_seed44 (9), benchmark_large_cpsat_v1, benchmark_large_combined_13x3,
  calibration_v1, calibration_v2, report_figures_v2
  development/            benchmark_prev, benchmark_policy{A_v1,A_v2,A_v3,B,B_fill,B_v2,B_v3,C_v1,C_v2,C_v3,D_v1},
                          comparison, gurobi, random_fao, tuning, tuning_window
  archive/                benchmark_large_combined, _combined_13x2, _combined_2seeds, *_smoke (3),
                          queue_cpsat43_seed44{.log,.pid,_state}, report_figures_v1, report_figures_v2.zip,
                          old:specific/.DS_Store
report/                   OR_LabB_Report_v5.zip
test/                     unchanged
prompts/, logs/           unchanged
docs/README_initial.md    the old README (§4 Q5)
```

**Side effect:** today every benchmark driver looks up `results/benchmark_large_*` directly. Since 9e5a674 these folders sit in `old:specific/`, so drivers such as `benchmark_large_seeds.jl --check` currently do not find their inputs. Moving them back to `results/` restores the paths the drivers expect, without any code edit.

---

## 3. Path references found and the edits needed

Searched: all `.jl`, `.py`, `.sh`, `.toml`, `.md` and `.tex` files (including the `.tex` inside the report zip) for `src/`, `scripts/`, `results/`, `include(`, `joinpath`, `@__DIR__`, `cd(`, `Pkg.activate` and absolute paths.

**Unaffected:**
- All scripts find the project and module via `@__DIR__` + `".."`. Scripts that stay in `scripts/` therefore need no edit.
- `src/jsplib.jl` (`../data/instances/jsplib`) and `test/runtests.jl` stay where they are.
- `cpsat_jssp.py` and `stall_check.py` only take paths as arguments.
- `Project.toml` has no paths.
- The report's `.tex` files only reference their own `figures/`.

| # | File (after the move) | Edit |
|---|---|---|
| E0 | `scripts/make_report_figures_v2.jl` | **before the baseline:** `OUT` overridable via env variable `REPORT_FIGURES_OUT` (default unchanged), so that step 2/4 can write into a temporary folder. Path edit only. |
| E1 | `src/JSSPLab.jl` | `include("hybrid.jl")` → `include("development/hybrid.jl")` |
| E2 | `scripts/development/{benchmark_window,run_anytime,tune_fao,compare_tuning,run_example}.jl` | `joinpath(@__DIR__, "..")` → `joinpath(@__DIR__, "..", "..")` (Pkg.activate, `include(... src/JSSPLab.jl)`, ROOT); results root → `results/development` (`benchmark_window.jl` `RESULTS`; `run_anytime.jl` `method_dir`/`COMPARISON_DIR`; `tune_fao.jl` `out_dir`; `compare_tuning.jl` `RES`) |
| E3 | `scripts/archive/make_report_figures.jl` | `ROOT = dirname(@__DIR__)` → `dirname(dirname(@__DIR__))`; `OUT` → `results/archive/report_figures_v1` (inputs stay `results/benchmark_large_*`) |
| E4 | `scripts/make_report_figures_v2.jl` | `RES` (`results/old:specific`) → `results` for final inputs (`benchmark_large_*`, `calibration_v1`); new `RES_DEV = results/development` for `benchmark_prev`/`benchmark_policy*` (T_dev, F9, Policy B V1 table). See §4 Q7 for the `folder` column |
| E5 | `scripts/benchmark_large_v2.jl` (combined → `results/benchmark_large_combined`), `benchmark_large_v2_seed.jl` (`…_combined_2seeds`), `benchmark_large_v3.jl` and `benchmark_large_seeds.jl` (`…_combined_13x2`) | output path of these superseded combined evaluations → `results/archive/…`. `benchmark_large_seeds.jl --combined-13x3` stays `results/benchmark_large_combined_13x3` |
| E6 | `scripts/queues/*.sh` | `ROOT` stays absolute; references to archived folders → `results/archive/…` (`queue_seed43.sh` `COMB=…/benchmark_large_combined/summary.csv`; `queue_cpsat43_seed44.sh` `STATE=…/queue_cpsat43_seed44_state` and `C2=…_combined_13x2`; `queue_v3.sh`/`queue_v2_repair_seed43.sh` only mention combined folders in log text). The drivers' `scripts/x.jl` paths stay (scripts stay in `scripts/`) |
| E7 | `benchmark_seed.jl`, `benchmark_large.jl` | smoke folders `benchmark_large_v1_smoke` etc. were created by explicit `--out=` arguments, not defaults: no edit expected (re-checked by grep during step 3) |

**References that become stale and are not edited (result/doc files, rule "never edit data files"):**
- `results/report_figures_v2/T_dev.csv`, `T_dev_policyB_v1_types.csv` (column `folder` = `results/old:specific/<folder>`).
- `results/report_figures_v2/README.md`, `FACTS.md` (text mentions `results/old:specific/…`).
- `results/benchmark_large_combined_13x3/README.txt`, and the logs/README files inside benchmark folders (absolute or `results/…` paths at run time).

The moved-files table (step 5) gives old → new for all of them. `runs_used.csv` (`folder` = folder **name** only) and `comparison_all.csv` (`source` = name only) stay correct, because the names don't change.

---

## 4. Unclear items: please decide

- **Q1:** `dynamic.jl` / `dynamic_v2.jl` contain only superseded Policy C versions, but the final C v3 calls their functions and constants. **Proposal:** keep them in `src/` and document this in the README (alternative: `src/development/` + include path; works, but would put dependencies of the final policy under "development").
- **Q2:** `reference_neighborhoods.jl` (`window_free`) is a development baseline but required by the final calibration. **Proposal:** stays in `src/`.
- **Q3:** "stall checks" for the archive. The *script* `stall_check.py` is required by the final drivers and the figure script, so it stays in `scripts/`. The *scan output folders* (`stall_checks/` inside the benchmark and figure folders) are part of those result folders and are not split out (only whole folders move). **Proposal:** as described.
- **Q4:** `results/OR_LabB_Report_v5.zip` (the report) → `report/`? **Proposal:** yes. `results/report_figures_v2.zip` → `results/archive/`.
- **Q5:** The old `README.md` must make room for the new one and must not be deleted. **Proposal:** `git mv README.md docs/README_initial.md` (renamed, content unchanged).
- **Q6:** `results/old:specific/` is empty after the moves except for its tracked `.DS_Store`. **Proposal:** move it to `results/archive/old:specific/.DS_Store`, so `old:specific/` disappears.
- **Q7: `folder` column of T_dev / T_dev_policyB_v1_types.** The figure script writes the literal string `results/old:specific/<folder>`.
  - **(a)** After E4 it writes the true new path `results/development/<folder>`. The checksums of these **2 CSVs** then differ from the baseline, explainably and in this column only.
  - **(b)** Keep the old string. The checksums stay identical, but the column then points to a path that no longer exists.

  **Proposal: (a)**, with the difference reported in step 4. The committed `results/report_figures_v2` is not regenerated either way.
- **Q8:** `queue_*.sh` → `scripts/queues/` (they are final-experiment launchers, but contain an absolute `ROOT` and no logic that depends on their own location). **Proposal:** yes.

---

## 5. Baseline / verification method (steps 2 and 4)

1. **Test suite:**
   ```
   julia --project=. test/runtests.jl > baseline/tests.txt
   ```
   Compared by pass/fail counts per testset. Some tests use wall-clock limits; their assertions are robust, so only the counts are compared.
2. **Deterministic smoke run** (new helper in the scratchpad, not in the repo; it takes the repo root as an argument and `include`s `src/JSSPLab.jl`):
   - **Setup:** ft06 and la16, seed 42, `threads = 1`, sub-problem limit 60 s (never reached on these instances), overall time limit 600 s.
   - **Methods:** Random, Policy A (fill), Policy B v2, Policy C v3.
   - **Iteration limit:** the loop has no iteration parameter, so it is enforced by a wrapper around `select_free` that returns the existing `STOP_SEARCH` after 40 calls.
   - **Full model:** `solve_model` on ft06, solved to optimality.
   - **Saved:** final makespans and the sequence of accepted makespans (from `history`).
3. **Figure script:**
   ```
   REPORT_FIGURES_OUT=<tmp> julia --project=. scripts/make_report_figures_v2.jl
   ```
   then `shasum -a 256` of all CSVs written (after E0).
4. **Dry or minimal runs** (nothing writes into existing result folders):
   - **Final benchmark drivers:**
     ```
     julia --project=. scripts/benchmark_large_seeds.jl --group=v1 --seed=44 --dry-run
     julia --project=. scripts/benchmark_seed.jl --seed=43 --dry-run
     ```
     These print the full configuration and need their seed-42 input folders. **Before the move they are expected to fail**, because the folders sit in `old:specific/` (§2); I will record that.
   - **CP-SAT:** `benchmark_cpsat.jl` has no dry run (its `--aggregate` writes into its result folder). Instead the CP-SAT chain is tested in a temporary folder:
     ```
     julia --project=. scripts/export_instances.jl --out=<tmp> --instances=ft06
     .venv-cpsat/bin/python scripts/cpsat_jssp.py --input <tmp>/ft06.json --output <tmp>/ft06_cpsat \
         --workers 1 --time 5 --seed 42
     ```
     This compares the makespan (ft06 → 55).
   - **Calibration:**
     ```
     CALIB_SMOKE=<tmp> julia --project=. scripts/calibrate_subproblems_seed.jl
     ```
     ft10 with short limits, about 1 min, writes only to tmp. This is a start-and-inputs check; its numbers are timing-dependent and are not compared.

After each move commit the test suite is run. In step 4 all baseline runs are repeated and compared.

---

## 5a. Decisions (approved)

| Q | Decision |
|---|---|
| Q1 | `dynamic.jl` and `dynamic_v2.jl` stay in `src/`, with a header comment saying which versions they hold and that C v3 calls them |
| Q2 | `reference_neighborhoods.jl` stays in `src/`, with a header comment (window selection, development and calibration) |
| Q3 | as proposed |
| Q4 | `OR_LabB_Report_v5.zip` goes to **`report/archive/`**; `report_figures_v2.zip` to `results/archive/` |
| Q5 | as proposed |
| Q6 | **changed:** `results/old:specific/.DS_Store` is untracked (`git rm --cached`), the empty folder is deleted and `.DS_Store` is added to `.gitignore`. This is the only removal |
| Q7 | (a): the two `folder` columns are reported in step 4 and listed in §6 |
| Q8 | as proposed |
| hybrid.jl | **is** included by `src/JSSPLab.jl` (line 19). No final script uses it (the only user is `scripts/benchmark_window.jl`), so only the include path changes |
| smoke wrapper | `scripts/development/verification/smoke_run.jl` (not in `src/`) |

## 5b. Baseline (step 2, before any move)

All files are in `scripts/development/verification/baseline/`.

| Check | Command | Result |
|---|---|---|
| Test suite | `julia --project=. test/runtests.jl` | **2277 / 2277 pass**, 113 s (`tests_before.txt`) |
| Smoke run | `julia --project=. scripts/development/verification/smoke_run.jl <csv>` | `smoke_before.csv`. Byte-identical in two independent runs (deterministic). Final makespans: ft06 full model 55 (optimal), all policies 55; la16 Random 1000, Policy A 1015, Policy B v2 985, Policy C v3 976; 40 iterations each |
| Figure script | `REPORT_FIGURES_OUT=<tmp> julia --project=. scripts/make_report_figures_v2.jl` | exit 0; 54 CSVs → `figure_csv_checksums_before.txt`. **All 54 identical to the committed `results/report_figures_v2` CSVs** |
| Dry run, seed-44 driver | `julia --project=. scripts/benchmark_large_seeds.jl --group=v1 --seed=44 --dry-run` | **fails as predicted:** `no file at results/benchmark_large_v1/reference_values.csv` (inputs in `old:specific/`) |
| Dry run, seed-43 worker | `julia --project=. scripts/benchmark_seed.jl --seed=43 --dry-run` | prints the configuration, then **fails as predicted:** `no file at results/benchmark_large_v1/runs.csv` |
| CP-SAT chain | `export_instances.jl --out=<tmp> --instances=ft06`, then `cpsat_jssp.py --input <tmp>/ft06.json … --workers 1 --time 5 --seed 42` | export ok (initial makespan 61; checksum in `cpsat_export_checksum_before.txt`); CP-SAT OPTIMAL 55 |
| Calibration | `CALIB_SMOKE=<tmp> julia --project=. scripts/calibrate_subproblems_seed.jl` | exit 0, 0.9 min, all 10 output files written to tmp (start and inputs check; numbers timing-dependent, not compared) |

## 5c. Steps 3 and 4: moves and verification

**Commits** (test suite after each one; all tests pass every time):

| Commit | Step |
|---|---|
| `b4651db` | 3a: result folders moved; result path edits; `.DS_Store` untracked; `.gitignore` |
| `4fb3c99` | 3b: scripts moved; `@__DIR__` depths |
| `f4037f9` | 3c: `hybrid.jl` moved; include path; comment lines |
| `534c347` | 3d: report zip moved; old README moved |

**Verification (step 4):**

| Check | Before | After | Verdict |
|---|---|---|---|
| Test suite | 2277/2277 pass | 2252, 2172, 2122, 2190 tests after the four commits, **all pass, 0 fail/error** | ok. The **total count** varies between runs, because the Policy C v1 test (`test/runtests.jl:367-390`) runs `random_fao(ft10; time_limit = 4)` and adds one `@test` per qualifying iteration (line 389). The number of iterations in 4 s depends on machine speed. `test/` and the tested code are unchanged |
| Smoke run (`smoke_before.csv` vs `smoke_after.csv`) | — | **byte-identical** | ok: final makespans, accepted-makespan sequences, statuses and free-y counts of all 9 runs are identical |
| Figure-script CSVs (54) | `figure_csv_checksums_before.txt` | `figure_csv_checksums_after.txt` | **52 byte-identical.** The 2 that differ (Q7 a) are `T_dev.csv` and `T_dev_policyB_v1_types.csv`. In both, **only the `folder` column** differs (`results/old:specific/<f>` → `results/development/<f>`): after substituting the prefix they are byte-identical (14 and 41 rows) |
| `benchmark_large_seeds.jl --group=v1 --seed=44 --dry-run` | failed (`no file at results/benchmark_large_v1/reference_values.csv`) | **exit 0**: prints the settings diff vs. seed 43 (identical except the seed) and all 28 planned runs, initial makespans "same" (`dryrun_seeds_after.txt`) | intended fix |
| `benchmark_seed.jl --seed=43 --dry-run` | failed (`no file at results/benchmark_large_v1/runs.csv`) | **exit 0**: configuration plus per-instance comparison with `benchmark_large_v1/runs.csv` (`dryrun_seed43_after.txt`) | intended fix |
| CP-SAT chain (export ft06 + `cpsat_jssp.py`) | export JSON hash; OPTIMAL 55 | **same hash**; OPTIMAL 55 | ok |
| Calibration (`CALIB_SMOKE`) | exit 0, 10 files | exit 0, 10 files | ok (start and inputs) |
| Policy D after the move | — | `scripts/development/benchmark_window.jl 2 ft06 --methods=PolicyD_Hybrid_v1 --out=<tmp>` exit 0 (gap 0.0, 75 iterations, `policyD_log.csv`); `policyD_selector`/`policyD_log` defined in `src/development/hybrid.jl` (`hybrid_check_after.txt`) | ok |
| Git content check (`main` vs `HEAD`) | — | 3475 moved files: identical file sets and blob hashes per moved unit. **No result file changed content.** Changed content only in scripts/src (path edits, 3 comment lines). One removal: `results/old:specific/.DS_Store` (untracked, Q6) | ok |

**Grep after the last move** (all `.jl/.py/.sh/.toml` files):
- **`old:specific`:** 0 hits.
- **`include(`:** 15 scripts include `src/JSSPLab.jl`. 9 in `scripts/` and `test/` use `"..", "src"`, 5 in `scripts/development/` use `"..", "..", "src"`, and the smoke run uses `_ROOT`. `src/JSSPLab.jl` has 15 relative includes, incl. `development/hybrid.jl`. **All 84 literal `@__DIR__`/`include` path expressions were resolved programmatically: every one exists.**
- **`@__DIR__`:** the same expressions, plus `joinpath(@__DIR__, "<sibling script>")` calls to `benchmark_seed.jl`, `cpsat_jssp.py`, `stall_check.py` and `export_instances.jl`. All siblings stay in `scripts/`. ROOT in `scripts/archive/make_report_figures.jl` is `dirname(dirname(@__DIR__))`.
- **`results/benchmark_large…`:** existing folders, except text-only mentions that remain:
  - `results/benchmark_large_` + `$(…)` templates (`benchmark_large_seeds.jl:1061` error message, `benchmark_large_v3.jl:9` comment, `queue_cpsat43_seed44.sh`);
  - the archived `…_combined`, `…_combined_13x2`, `…_combined_2seeds` in comments, docstrings and log messages (`benchmark_large_v2.jl:28`, `benchmark_large_v2_seed.jl:15/604`, `benchmark_large_v3.jl:11/607`, `benchmark_large_seeds.jl:769`, `queue_v3.sh:8/140`, `queue_v2_repair_seed43.sh:10/201`, `queue_cpsat43_seed44.sh:6`).

  The code paths for these were changed to `results/archive/…` (E5, E6). The text was left as it was (no functional effect).

## 6. Moved files (old → new)

Every move used `git mv` of a whole file or folder. In the tables below, folder rows include all their files.

| Old path | New path |
|---|---|
| `results/old:specific/benchmark_large_v1` | `results/benchmark_large_v1` |
| `results/old:specific/benchmark_large_v1_seed43` | `results/benchmark_large_v1_seed43` |
| `results/old:specific/benchmark_large_v1_seed44` | `results/benchmark_large_v1_seed44` |
| `results/old:specific/benchmark_large_v2` | `results/benchmark_large_v2` |
| `results/old:specific/benchmark_large_v2_seed43` | `results/benchmark_large_v2_seed43` |
| `results/old:specific/benchmark_large_v2_seed44` | `results/benchmark_large_v2_seed44` |
| `results/old:specific/benchmark_large_v3` | `results/benchmark_large_v3` |
| `results/old:specific/benchmark_large_v3_seed43` | `results/benchmark_large_v3_seed43` |
| `results/old:specific/benchmark_large_v3_seed44` | `results/benchmark_large_v3_seed44` |
| `results/old:specific/benchmark_large_cpsat_v1` | `results/benchmark_large_cpsat_v1` |
| `results/old:specific/calibration_v1` | `results/calibration_v1` |
| `results/old:specific/benchmark_prev` | `results/development/benchmark_prev` |
| `results/old:specific/benchmark_policyA_v1` | `results/development/benchmark_policyA_v1` |
| `results/old:specific/benchmark_policyA_v2` | `results/development/benchmark_policyA_v2` |
| `results/old:specific/benchmark_policyA_v3` | `results/development/benchmark_policyA_v3` |
| `results/old:specific/benchmark_policyB` | `results/development/benchmark_policyB` |
| `results/old:specific/benchmark_policyB_fill` | `results/development/benchmark_policyB_fill` |
| `results/old:specific/benchmark_policyB_v2` | `results/development/benchmark_policyB_v2` |
| `results/old:specific/benchmark_policyB_v3` | `results/development/benchmark_policyB_v3` |
| `results/old:specific/benchmark_policyC_v1` | `results/development/benchmark_policyC_v1` |
| `results/old:specific/benchmark_policyC_v2` | `results/development/benchmark_policyC_v2` |
| `results/old:specific/benchmark_policyC_v3` | `results/development/benchmark_policyC_v3` |
| `results/old:specific/benchmark_policyD_v1` | `results/development/benchmark_policyD_v1` |
| `results/old:specific/comparison` | `results/development/comparison` |
| `results/old:specific/gurobi` | `results/development/gurobi` |
| `results/old:specific/random_fao` | `results/development/random_fao` |
| `results/old:specific/tuning` | `results/development/tuning` |
| `results/old:specific/tuning_window` | `results/development/tuning_window` |
| `results/old:specific/benchmark_large_combined` | `results/archive/benchmark_large_combined` |
| `results/old:specific/benchmark_large_combined_13x2` | `results/archive/benchmark_large_combined_13x2` |
| `results/old:specific/benchmark_large_combined_2seeds` | `results/archive/benchmark_large_combined_2seeds` |
| `results/old:specific/benchmark_large_cpsat_v1_smoke` | `results/archive/benchmark_large_cpsat_v1_smoke` |
| `results/old:specific/benchmark_large_v1_smoke` | `results/archive/benchmark_large_v1_smoke` |
| `results/old:specific/benchmark_large_v2_smoke` | `results/archive/benchmark_large_v2_smoke` |
| `results/old:specific/queue_cpsat43_seed44.log` | `results/archive/queue_cpsat43_seed44.log` |
| `results/old:specific/queue_cpsat43_seed44.pid` | `results/archive/queue_cpsat43_seed44.pid` |
| `results/old:specific/queue_cpsat43_seed44_state` | `results/archive/queue_cpsat43_seed44_state` |
| `results/report_figures_v1` | `results/archive/report_figures_v1` |
| `results/report_figures_v2.zip` | `results/archive/report_figures_v2.zip` |
| `results/OR_LabB_Report_v5.zip` | `report/archive/OR_LabB_Report_v5.zip` |
| `README.md` | `docs/README_initial.md` |
| `src/hybrid.jl` | `src/development/hybrid.jl` |
| `scripts/benchmark_window.jl` | `scripts/development/benchmark_window.jl` |
| `scripts/run_anytime.jl` | `scripts/development/run_anytime.jl` |
| `scripts/tune_fao.jl` | `scripts/development/tune_fao.jl` |
| `scripts/compare_tuning.jl` | `scripts/development/compare_tuning.jl` |
| `scripts/run_example.jl` | `scripts/development/run_example.jl` |
| `scripts/make_report_figures.jl` | `scripts/archive/make_report_figures.jl` |
| `scripts/queue_seed43.sh` | `scripts/queues/queue_seed43.sh` |
| `scripts/queue_v2_repair_seed43.sh` | `scripts/queues/queue_v2_repair_seed43.sh` |
| `scripts/queue_v3.sh` | `scripts/queues/queue_v3.sh` |
| `scripts/queue_cpsat43_seed44.sh` | `scripts/queues/queue_cpsat43_seed44.sh` |

**Removed from tracking (Q6):** `results/old:specific/.DS_Store` (file deleted, folder `results/old:specific/` removed, `.DS_Store` in `.gitignore`).

**New files:** `README.md`, `REFACTOR_PLAN.md`, `.gitignore`, `scripts/development/verification/` (smoke run and baseline/after outputs).

**References in result and documentation files that now point to old paths** (not edited, by rule):

| File | Old reference | Now |
|---|---|---|
| `results/report_figures_v2/T_dev.csv`, column `folder` (13 rows) | `results/old:specific/<folder>` | `results/development/<folder>`. A rerun of `make_report_figures_v2.jl` writes the new path (Q7 a) |
| `results/report_figures_v2/T_dev_policyB_v1_types.csv`, column `folder` (40 rows) | `results/old:specific/benchmark_policyB`, `…_fill` | `results/development/benchmark_policyB`, `…_fill` (same) |
| `results/report_figures_v2/README.md`, `FACTS.md` | `results/old:specific/…` (inputs, dev folders, calibration_v1) | final folders and `calibration_v1` → `results/`, development folders → `results/development/` (see the table above) |
| logs/READMEs inside the benchmark folders (`run.log`, `README.txt`, `queue.log` …) | `results/<folder>` at run time (correct again after the move) or `results/benchmark_large_combined*` | `results/archive/benchmark_large_combined*` |
| `runs_used.csv` (`folder`), `comparison_all.csv` (`source`) | folder **names** only | unchanged and still correct |

