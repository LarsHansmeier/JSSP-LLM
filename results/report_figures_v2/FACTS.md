# FACTS: answers from the code and logs

Line numbers refer to the files as of commit 9e5a674 (28 Nov 2026).

The git history cannot answer questions about the development on 23 Nov. It has only two commits (`bd4bde8` on 25 Nov, `9e5a674` on 28 Nov), both made after development, and `src/` is identical in both. Development history is therefore taken from the Claude Code session transcript of this project, `~/.claude/projects/-Users-larshansmeier-Repos-OR-Lab-B/c95e0280-db5e-4c2e-8f4e-1aab41d4fc08.jsonl`, which records every edit with a UTC timestamp. It is quoted as "transcript, <time>".

---

## 1. Per-iteration free-y budget: same draws for Random, Policy A and Policy B?

**Short answer.**
- **Same stream:** for a given seed, all methods start the same RNG stream (`MersenneTwister(seed)`).
- **Policy A and Policy B:** they never touch the RNG, so they draw *identical* budget sequences: iteration t gets the same n in both.
- **Random:** `random_free` also consumes the RNG (`shuffle`) in every iteration. Its budget sequence therefore equals the others only in iteration 1 and diverges from iteration 2 on.
- **Policy C:** the draw is made but not used; C controls its own target.

**How the budget is drawn** (`src/matheuristic.jl`):
- **RNG:** each run creates its own generator, `rng = MersenneTwister(seed)` (line 128). Every method's run starts from the same state for a given seed (`DEFAULT_SEED = 42`, line 47; seeds 43/44 via `scripts/benchmark_seed.jl:87, 97-98`).
- **Cap:** `n_cap = floor(Int, FREE_CAP * length(pairs))` with `FREE_CAP = 0.75` (lines 52, 152).
- **Each iteration:**
  - `n = rand(rng, n_free_min:n_free_max)` (line 161), a uniform integer on the closed range. In the final benchmark the range is 250:4000 (`scripts/benchmark_seed.jl:43` and `:97-98`; same in `scripts/benchmark_large.jl:43`).
  - Then `n = min(n, n_cap)` (line 162). The cap is applied after the draw, so it does not renormalise the distribution.
  - Then `sel = select_free(inst, cur, history, rng, n)` (line 163).
- **Where the cap binds:** only on the 20×20 instances (ta21, yn1). There, 3800 pairs give a cap of 2850. Every draw in 2851–4000 (1150 of 3751 values, 30.7 %) becomes exactly 2850, so the budget has a point mass at the cap. On all other evaluation instances the cap is above 4000 and has no effect.

**Who consumes the RNG:**

| Method | Uses `rng`? | Consequence |
|---|---|---|
| Random (`random_free`) | yes: `shuffle(rng, operations(inst))`, `src/matheuristic.jl:82`, once per iteration | its stream advances by a shuffle per iteration, so the n of iteration t ≥ 2 differs from Policy A/B |
| Policy A | no: `src/score_based.jl:123-130` ("ignores `history` and `rng` (fully deterministic)") | n_t identical to Policy B for the same seed and iteration index |
| Policy B | no: `src/structure_based.jl:424, 468-479` | n_t identical to Policy A |
| Policy C v3 | no; ignores the drawn n and controls its own free-y target between 250 and 4000 (`src/dynamic_v2.jl:39`, `src/dynamic_v3.jl:96-101`; `scripts/benchmark_seed.jl:76`) | the draw is wasted |

**Two further details:**
- Gurobi's `Seed` parameter of every sub-problem is set from the same seed (`src/model.jl:70`; `random_fao` passes `seed`, `src/matheuristic.jl:140`).
- Policy A (fill) and Policy B v2 use n as an upper bound. They enlarge their set while the free y stay ≤ n, and use `y_floor = min(250, cap)` (`scripts/benchmark_seed.jl:73-75`) so that they never stay below the range minimum. Their realised free y therefore differ from n, while Random frees exactly n (`src/matheuristic.jl:81-91`).

---

## 2. Reference values

Source file: `reference_values.csv` of the seed-42 folder, copied unchanged to the seed-43/44 folders. JSPLIB metadata comes from `data/instances/jsplib/instances.json`.

| Instance | Value used | Source recorded in reference_values.csv | JSPLIB metadata | Differs? |
|---|---|---|---|---|
| ta21 | **1642** (proven optimal, LB = UB) | `results/old:specific/benchmark_large_v3/reference_values.csv`, line 2: "optimizizer.com/TA.php (LB = UB = 1642: LB [CPO2015], UB [Shylo2008]; accessed 2026-11-25); JSPLIB metadata outdated (LB 1539, UB 1644)" | UB 1644, LB 1539, no optimum (`instances.json:813-821`) | yes (UB 1644 → 1642) |
| yn1 | **884** (not proven; LB 869) | same file, line 3: "optimizizer.com/Extra.php (Yn01: LB 869 [YMRL2026], UB 884 [GTA2013]; accessed 2026-11-25); JSPLIB metadata outdated (LB 826, UB 885)" | UB 885, LB 826 (`instances.json:597-605`) | yes (885 → 884) |
| ta42 | **1939** (not proven; LB 1887) | same file, line 4: "optimizizer.com/TA.php (LB 1887 [RL2024], UB 1939 [PMAEDC2019]; accessed 2026-11-25); JSPLIB metadata outdated (LB 1867, UB 1956)" | UB 1956, LB 1867 (`instances.json:1024-1032`) | yes (1956 → 1939) |
| ta72 | **5181** (proven optimal) | `results/old:specific/benchmark_large_v2/reference_values.csv`, line 5: "optimizizer.com/TA.php (LB = UB = 5181, [Ta1994]; accessed 2026-11-24); not in JSPLIB metadata" | no bounds (`"bounds": null`, `instances.json:1271-1276`) | not comparable: JSPLIB has no value |

**ta41:**
- **Value used:** 2018, the JSPLIB best known upper bound (`results/old:specific/benchmark_large_v1/reference_values.csv`, line 2; JSPLIB UB 2018, LB 1859, `instances.json:1013-1021`).
- **Where 2006 is recorded:** in the note column of that same line: "optimizizer.com lists a newer UB 2006 (Shylo2008), LB 1912 – not used, to stay comparable with earlier benchmarks". The same text is the constant `REF_NOTES` in `scripts/benchmark_large.jl:49` and `scripts/benchmark_seed.jl:48`.
- No access date is recorded for the 2006 value.

**Change for report_figures_v2.** The addendum sets one rule: the best known upper bound on optimizizer.com for all 12 evaluation instances. Both pages were checked on 2026-11-29 (TA.php and Extra.php; both state "Last update: November 08, 2026"). The SWV instances are listed on Extra.php. Two values change:
- **ta41:** 2018 → **2006** (UB [Shylo2008]; LB 1912 [RL2024]; not proven optimal).
- **swv11:** 2991 → **2983** (UB [GTA2013]; LB = UB = 2983, so now proven optimal). The old value was the JSPLIB best known upper bound.

All other values are unchanged and agree with optimizizer.com: ta21 1642, yn1 884, ta31 1764, ta42 1939, ta51 2760, ta61 2868, ta62 2869, swv13 3104, ta71 5464, ta72 5181. The full table is in `reference_values_v2.csv`. The result folders are not modified: the gaps are recomputed in `scripts/make_report_figures_v2.jl`.

---

## 3. Policy A: was there an age term instead of the release-frequency term?

**Yes.** The first version of Policy A (v1) used an age feature. Git cannot show it because development predates the first commit. The transcript records both versions.

**v1, written 2026-11-23 08:29:59 UTC** (`src/score_based.jl`, header of that version):
- f4 age = min(1, (t − τ[o]) / T) with T = ceil(N / k). τ[o] is the last iteration in which operation o was released; never released gives f4 = 1. t is the iteration index, N the number of operations, and k the release size.
- score = 0.35·f3 (local waiting) + 0.25·f1 (remaining work) + 0.25·f2 (machine load) + **0.15·f4 (age)**.
- R = the top k operations; τ[o] = t for o ∈ R.
- Benchmarked into `results/old:specific/benchmark_policyA_v1` (runs.csv written 09:52 CET).

**v2, written 2026-11-23 09:36:36 UTC (10:36 CET):** replaced by the release-frequency penalty, with no other change to features, k or tie-breaking:
- f4 = 1 − count[o] / maxc, where count[o] = releases of o since the last improvement. Counters reset when the makespan improves.
- score = 0.30·f3 + 0.20·f1 + 0.20·f2 + **0.30·f4** (current file, `src/score_based.jl:26-28, 56-66, 133-135`).

**Reason for the change** (the user's task text, transcript 09:35:53 UTC): f1/f2 are static, f3 changes only with the incumbent, and the age feature caps at 1. Release sets therefore stop changing and cycle: on la21 with a budget of 600, 826 iterations produced only 61 distinct release sets.

Benchmarked into `benchmark_policyA_v2` (written 10:49 CET). The budget-fill variant `PolicyA_ScoreBased_fill`, used in the final benchmark, was added at 10:03–10:14 UTC and benchmarked into `benchmark_policyA_v3` (written 11:14 CET). The top-k variant was kept as the default (transcript 10:18 UTC: "Restore the previous version while keeping this one").

---

## 4. Policy A v1: number of released operations from the budget

`policyA_k` is unchanged since v1 (identical text in the 08:29 UTC version and now, `src/score_based.jl:36-38`):

```julia
policyA_k(inst, n_free_y) = inst.n > 1 ? clamp(fld(n_free_y, inst.n - 1), 1, length(operations(inst))) :
                                         length(operations(inst))
```

- **Count:** k = max(1, ⌊n / (n_jobs − 1)⌋), at most the number of operations. n is the drawn and capped y budget of the iteration.
- **Release:** R = the k operations with the highest score (`policyA_release`, lines 76-81). The freed y are all machine pairs with at least one operation in R (rule "any", line 142).
- **Why ⌊n / (n_jobs − 1)⌋:** each operation has n_jobs − 1 pairs on its machine, so at most n y are freed. In practice fewer are, because released operations on the same machine share pairs. That undershoot (e.g. ft10 median 254 free y vs. 337 for Random) was the reason for the fill variant (transcript 10:03 UTC).
- **v1 also used k for the age scale:** T = ceil(N / k).

---

## 5. Policy B, type M: the "most critical machine"

`m_candidates`, `src/structure_based.jl:197-223`:
- **Score** (line 207-208): `score(m) = Σ p of the critical operations on m + 0.01 · Σ p of all operations on m`.
  - The first term is the processing time of m's operations with slack 0 in the current incumbent (`F.critical`, slack = Cmax − (r + p + q), lines 104-109).
  - The 0.01 × total load only breaks ties.
- **Ranking:** machines are ranked by score, descending; ties go to the lower machine index (line 209). Candidate c starts at the c-th ranked machine.
- **Released set:** the window of k consecutive operations in the machine's current sequence with minimal total slack (`_min_slack_window`, lines 146-151, 217). If the machine has ≤ k operations, all are taken and the next-ranked machines fill the remaining capacity (lines 213-218).
- **In v2 and later:** the fill/budget logic (`_release_set`, lines 366-380) enlarges k until the free y would exceed n.

So "most critical machine" = the largest total processing time of critical operations, not the largest share or count.

---

## 6. Policy C: what the cursor does

Each type has one integer cursor (`cursor::Dict{Symbol,Int}`, starting at 1 for CB, TW and MA; `src/dynamic.jl:64, 70`; v2/v3: `src/dynamic_v2.jl:53, 63`). It selects where that type's ordered candidate list starts, cyclically.

**What each cursor indexes:**
- **CB (c_CB):** index into the critical blocks, sorted by the incumbent start time of their first operation (`policyC_blocks`, `src/dynamic.jl:77-94`). The list starts at block c_CB (mod number of blocks), takes whole blocks cyclically, then machine neighbours, then the rest by start time (v1 `policyC_cb`, lines 104-134; v2/v3 `policyC2_cb_order`, `src/dynamic_v2.jl:74-96`).
- **TW (p_TW):** position in the list of all operations sorted by start time. The window starts there, cyclically (v1 lines 137-142; v2/v3 `policyC2_tw_order`, `src/dynamic_v2.jl:98-100`).
- **MA (c_MA):** index into the machines sorted by load Σp, descending. Whole machines are taken from there, cyclically (v1 lines 146-157; v2/v3 `src/dynamic_v2.jl:102-108`).

**When it advances:** only after a failed iteration (no makespan improvement) in which the type did not switch.
- CB and MA advance by +1. TW advances by ceil(k/2) in v1 (|R| = k), or by ceil(|R_last|/2) released operations in v2/v3.
- Code: v1 `src/dynamic.jl:210-213`; v2 `src/dynamic_v2.jl:185-188`; v3 `src/dynamic_v3.jl:139-142`.
- In v2/v3 a skipped duplicate also counts as a failure, so it advances the cursor too (`src/dynamic_v2.jl:22-26`).
- It does not advance after an improvement, nor in the iteration in which the type switches (fail streak reached F = 2).

**When it is reset:** never.
- The v1 restart (every U_R = 10 iterations without improvement) resets k and the scores, but not the cursors (`src/dynamic.jl:203-209`).
- The v2/v3 restart resets only the size target: "scores, cursors kept" (`src/dynamic_v2.jl:179`, `src/dynamic_v3.jl:133`).
- Cursors are used modulo the list length, so they wrap around.

---

## 7. Policy C v1: why 75–89 % of iterations re-solved a solved sub-problem

Analysed from `results/old:specific/benchmark_policyC_v1/policyC_log.csv`.

**Measurement.** A duplicate is an iteration whose (incumbent makespan, released set) equals an earlier iteration's. The log has no schedule fingerprint, so equal makespan stands in for "same incumbent". Duplicates were 89 % of iterations on ft10 (10 735 of 12 112), 86 % on la21 (2710 of 3164) and 75 % on ta01 (3817 of 5109), but only 18 % on swv12.

**Precondition: the incumbent stopped improving early.** The last improvement came at 1.1 s on ft10 (iteration 53), 5.6 s on la21 (iteration 34) and 6.2 s on ta01 (iteration 472) of a 60 s run. After that the structural features (blocks, start times, loads) no longer change, so the release sets depend only on the controller state.

The controller state then cycles, for three reasons, all visible in the code:

1. **Type sequence locked to CB, CB, TW, TW.**
   - With all scores 0, the switch tie-break CB > TW > MA (`_policyC_switch`, `src/dynamic.jl:160-164`) always picks TW when leaving CB and CB when leaving TW.
   - MA was used only in the warm-up: 2 of 12 112 iterations on ft10, 2 on la21, 14 on ta01.
2. **Size k cycles.** k rises by Δ after each solved failure (rule 1, lines 189-191). The fixed restart every U_R = 10 non-improving iterations resets k to k_min (lines 203-209). So k runs through the same ~10 values over and over (ft10: 22, 24, …, 36, 37, 37, 22, …).
3. **Cursors produce few distinct sets.** Two mechanisms, measured separately:
   - **CB:** the cursor only changes the start block. When k covers all critical blocks (length ≥ 1) plus their machine neighbours, every start block yields the same set (the expansion order depends on start times, not on the cursor). On ft10, 5360 of 6019 CB duplicates had a *different* start block (cursor mod number of blocks) from the earlier identical set; on ta01, 1199 of 2408; on la21, 235 of 1541. The remaining CB duplicates recurred with the same start block, because the cursor wraps modulo the 5–6 blocks.
   - **TW:** the cursor advances by ceil(k/2) modulo N and k cycles, so the same (k, window start) pairs recur. All TW duplicates (ft10 4716, la21 1169, ta01 1409) had the same window start as the earlier identical set.

**Answer.**
- Partly as the question suggests: once all critical blocks were contained, the CB cursor no longer changed the released set. This explains most CB duplicates on ft10 (89 %) and half on ta01, but only 15 % on la21.
- The rest comes from the periodic controller: CB/TW alternation, k reset every 10 failures, and cursors wrapping. These recreate the same (type, k, cursor position) states while the incumbent stands still.
- There was no duplicate check in v1, so every recurrence was solved again.
- The v1 diagnosis that motivated v2 (transcript 13:56 UTC) also lists size control in operations, the fixed restart and the CB > TW > MA tie-break as causes.

---

## 8. Policy C v2 → v3: the duplicate key

**v2: key = the released set only.**
- `solved_sets::Set{Vector{Op}}` holds the "released sets solved for the current incumbent" (`src/dynamic_v2.jl:55`). The check is `skip = R in st.solved_sets` (line 211) and a solved R is added at line 227.
- The set is cleared only when the makespan strictly improves: `improved = Z < st.last_Z`, then `improved && empty!(st.solved_sets)` (lines 155-160).

**v3: key = (schedule fingerprint, released set).**
- `solved::Set{Tuple{Fingerprint,Vector{Op}}}` (`src/dynamic_v3.jl:53`), checked by `skip = (fp, R) in st.solved` (line 166).
- The fingerprint is the exact machine sequences as operation IDs, `schedule_fingerprint` (lines 28-30).
- The set is never cleared (header, lines 16-21).

**Why the v2 key blocked moves between schedules with equal makespan:**
- The shared loop accepts a sub-problem solution with *equal* makespan if its machine sequences differ (`accept_equal = true`; `src/matheuristic.jl:269-276`: `sub_ms < cur_ms || (accept_equal && sub_ms == cur_ms && cand_y != cur_y)`). Such a sideways move changes the incumbent schedule without lowering Z.
- v2 did not clear `solved_sets` on such a move (Z unchanged) and keyed only by R. So every set already solved around the *previous* schedule was treated as a duplicate around the new one and skipped, although the sub-problem was different: the fixed y come from the new incumbent's machine sequences.
- On a plateau, the sets that could exploit the new schedule were therefore never solved. Once all candidate sets of all types were in `solved_sets`, the policy skipped 1000 times in a row and stopped with `STOP_SEARCH`, "exhausted" (`src/dynamic_v2.jl:22-26, 32`).
- The v3 task text (transcript 14:16 UTC) records the early stops: ft10 after 3.0 s, la21 after 27.1 s, ta01 after 29.6 s.
- v3 keys by (fingerprint, R). After a sideways move the same R is new for the new fingerprint, and returning to an earlier schedule does not repeat its sub-problems.
- **Caveat (from `T_dev.csv`):** v3 still ended "exhausted" before 60 s on the three small dev instances, only later than v2: ft10 at 5.1 s (v2: 3.0 s), la21 at 40.8 s (27.1 s), ta01 at 34.2 s (29.6 s). The final gaps on these three are identical to v2. Only swv12 improved (34.7 % vs. 39.6 %). On the large instances, v3 ran out of neighbourhoods in only 5 of 36 runs (ta21, yn1; see report_figures_v1).

---

## 9. Policy B Version 1 (and its fill variant): release size, short candidates, types

**Sources:**
- Code: `src/structure_based.jl`, the default selector `policyB_selector()`, method `PolicyB_StructureBased` (`fill_budget = false`). The fill variant is `policyB_selector(fill_budget = true)`, method `PolicyB_StructureBased_fill` (lines 440-448).
- Dev runs: `results/old:specific/benchmark_policyB` and `benchmark_policyB_fill`, file `policyB_log.csv` (ft10, la21, ta01, swv12; seed 42; 60 s; budget range 200–800).
- Computed by `scripts/make_report_figures_v2.jl` (`T_dev_policyB_v1_types`) into `T_dev_policyB_v1_types.csv`. One logged call per run whose sub-problem was never solved (`improved` empty) is dropped: 1 call each for ta01 (Version 1) and ft10 (fill).

### 9.1 Release size k

**Version 1: yes, the same formula as Policy A.**
- `k = min(policyA_k(inst, n_free_y), length(operations(inst)))` (`src/structure_based.jl:474`), with `policyA_k` = max(1, ⌊n / (n_jobs − 1)⌋) clamped to [1, N] (`src/score_based.jl:36-38`, documented in `src/structure_based.jl:9-12`).
- n is the loop's draw from 200:800, capped at ⌊0.75 · pairs⌋ (`src/matheuristic.jl:161-162`). That cap binds on ft10 (337) and marginally on la21 (787).
- Logged k ranges: ft10 22–37, la21 14–56, ta01 14–57, swv12 4–16. These match the formula for n in [200, min(800, cap)].
- Version 1 releases **exactly k operations**: `policyB_select` passes `n_free_y = nothing` when `fill_budget = false` (line 477), and `_release_set` then returns `_fill_trim(build(k), k, …)` (lines 368-369).
- The freed y are all pairs with at least one released operation (rule "any", lines 481-482), so free y ≤ n but usually fewer.

**Fill variant:**
- k from the same formula is only the starting point. `_release_set` then raises k one step at a time and rebuilds the candidate with `build(k + 1)`, while the set's free y stay ≤ n, stopping at the first k that would exceed n (lines 361-380).
- Logged `k` is the starting value; `n_released` is the final size: ft10 24–72, la21 14–109, ta01 14–110, swv12 4–20.

### 9.2 What each type releases, and what happens when a type has fewer than k candidate operations

Every candidate set goes through `_fill_trim` (lines 128-144). If it has fewer than k operations it is **filled up to exactly k with the operations of smallest slack** (ties by index; slack 0 = critical comes first). If it has more, it is trimmed to the k with the smallest slack. A released set is therefore never smaller than k. Logged `n_released < k`: **0 of 12 521 calls** in Version 1 and **0 of 5 663** in the fill variant.

Types rotate in fixed round robin CB → M → J → TW: type index = mod(iteration − 1, 4) + 1 (lines 24-27, 476; `POLICY_B_TYPES`, line 44). Each type ranks its candidates, and the first candidate that is not tabu is used (`policyB_select`, lines 395-417).

| Type | Code | What is released | If its own operations are fewer than k |
|---|---|---|---|
| **CB** (critical block) | `cb_candidates`, lines 168-195 | Candidates = critical blocks (maximal runs of ≥ 2 consecutive critical operations on a machine, lines 19-22, 110-121), ranked by Σp. Set = the block, then its machine neighbours alternately one before / one after, two before / two after, … (`_expansion_order`, lines 153-166) until k or the machine sequence is exhausted (lines 186-191). | A machine has only n_jobs operations, so whenever k > n_jobs the whole machine is taken and **`_fill_trim` adds the smallest-slack operations from any machine**. If there is no critical block at all, CB has no candidates and the next type is tried (line 402-413; this never happened in the dev runs, `n_blocks` ≥ 1). |
| **M** (machine) | `m_candidates`, lines 197-223 | Machines ranked by Σp of critical operations + 0.01·Σp of all (lines 207-209). Set = the window of k consecutive operations on the machine with minimal total slack (`_min_slack_window`, lines 146-151). | If the machine has ≤ k operations, **all of them are taken and the next-ranked machines fill the rest** (window rule on the last one; lines 212-218). Never short, so no slack fill is needed. |
| **J** (job) | `j_candidates`, lines 225-249 | Jobs ranked by waiting time W_j (line 234). Set = all operations of the top job. | **Next-ranked jobs are added**; the last job is truncated to its latest operations so that exactly k are released (lines 238-245). Never short. |
| **TW** (time window) | `tw_candidates`, lines 251-267 | Operations sorted by head r; candidates = windows of k consecutive operations, ranked by Σp of their critical operations. | **Version 1: never short**, because window starts are limited to 1 … N − k + 1 (line 262). **Fill variant:** the window is rebuilt with the growing k but its start is fixed. A window near the end is cut at N (line 263) and padded by smallest slack in `_fill_trim`. |
| fallback | line 415 | Used only when every candidate of every type is tabu: the k operations with the smallest slack. | Is the slack order itself. |

**How often the type's own operations were fewer than the released size (dev runs):**

| Variant | Instance | CB → slack fill | M → further machines | J → further jobs | TW → cut + slack fill | Released set < k |
|---|---|---|---|---|---|---|
| Version 1 | ft10 | 55 of 55 | 173 of 173 | 245 of 245 | 0 of 1104 | 0 |
| Version 1 | la21 | 222 of 225 | 458 of 478 | 651 of 651 | 0 of 571 | 0 |
| Version 1 | ta01 | 279 of 284 | 995 of 1036 | 951 of 985 | 0 of 1715 | 0 |
| Version 1 | swv12 | 0 of 42 | 0 of 41 | 16 of 41 | 0 of 41 | 0 |
| fill | ft10 | 53 of 53 | 163 of 163 | 123 of 123 | 18 of 173 | 0 |
| fill | la21 | 117 of 117 | 117 of 117 | 117 of 117 | 26 of 116 | 0 |
| fill | ta01 | 688 of 688 | 926 of 926 | 772 of 808 | 114 of 807 | 0 |
| fill | swv12 | 0 of 67 | 0 of 67 | 28 of 67 | 0 of 66 | 0 |

**What these counts mean:**
- **Thresholds:** CB and M are short whenever k > n_jobs (10 / 15 / 15 / 50 operations per machine). J is short whenever k > n_machines (10 / 10 / 15 / 10 operations per job).
- **ft10, la21, ta01:** k (14–57) almost always exceeds a machine's 10–15 operations. CB was therefore really "one critical block plus its machine plus the globally smallest-slack operations": the median share of critical operations in a CB set was only 59 % (ft10), 72 % (la21) and 49 % (ta01), against 100 % on swv12.
- **swv12:** k ≤ 16 fits into a single 50-operation machine, so CB and M were never padded.

**Types that were due but not used:** the scheduled type could not be used when all its candidate sets were tabu or duplicates. Then the next type, or finally the fallback, was used.
- **Version 1 on ft10:** this happened for 1548 of 1603 due CB turns, and **75 % of all iterations (4834 of 6411) were the slack fallback**, with no improvement.
- **Fill variant on ft10:** 70 % of iterations were fallbacks (1188 of 1700).
- No fallback occurred on la21, ta01 or swv12.

### 9.3 Iterations, improvements and success rate per type (`T_dev_policyB_v1_types.csv`)

**Version 1** (`results/old:specific/benchmark_policyB`). Cells: iterations / improving, success rate, share of all improvements.

| Instance | CB | M | J | TW | fallback | Total iterations / improving |
|---|---|---|---|---|---|---|
| ft10 | 55 / 2, 3.6 %, 20 % | 173 / 1, 0.6 %, 10 % | 245 / 4, 1.6 %, 40 % | 1104 / 3, 0.3 %, 30 % | 4834 / 0, 0.0 %, 0 % | 6411 / 10 |
| la21 | 225 / 2, 0.9 %, 20 % | 478 / 2, 0.4 %, 20 % | 651 / 3, 0.5 %, 30 % | 571 / 3, 0.5 %, 30 % | – | 1925 / 10 |
| ta01 | 284 / 5, 1.8 %, 28 % | 1036 / 3, 0.3 %, 17 % | 985 / 5, 0.5 %, 28 % | 1715 / 5, 0.3 %, 28 % | – | 4020 / 18 |
| swv12 | 42 / 13, 31.0 %, 35 % | 41 / 8, 19.5 %, 22 % | 41 / 12, 29.3 %, 32 % | 41 / 4, 9.8 %, 11 % | – | 165 / 37 |

**Version 1 fill** (`results/old:specific/benchmark_policyB_fill`). Cells: iterations / improving, success rate, share of all improvements.

| Instance | CB | M | J | TW | fallback | Total iterations / improving |
|---|---|---|---|---|---|---|
| ft10 | 53 / 3, 5.7 %, 33 % | 163 / 2, 1.2 %, 22 % | 123 / 2, 1.6 %, 22 % | 173 / 2, 1.2 %, 22 % | 1188 / 0, 0.0 %, 0 % | 1700 / 9 |
| la21 | 117 / 7, 6.0 %, 37 % | 117 / 5, 4.3 %, 26 % | 117 / 2, 1.7 %, 11 % | 116 / 5, 4.3 %, 26 % | – | 467 / 19 |
| ta01 | 688 / 8, 1.2 %, 38 % | 926 / 4, 0.4 %, 19 % | 808 / 6, 0.7 %, 29 % | 807 / 3, 0.4 %, 14 % | – | 3229 / 21 |
| swv12 | 67 / 9, 13.4 %, 39 % | 67 / 5, 7.5 %, 22 % | 67 / 6, 9.0 %, 26 % | 66 / 3, 4.5 %, 13 % | – | 267 / 23 |

- The CSV also has, per type: share of iterations, turns due, turns due but another type used, and the counts of the 9.2 table. The file is in `results/report_figures_v2/`.
- **Improvements are spread across all four types** in both variants. No type dominates, unlike BB in Policy B v2 (README, F5 and F9).
- **Success rates are below 2 %** on ft10, la21 and ta01 for every type in Version 1. The fill variant raises them 3–10-fold on la21: CB 0.9 → 6.0 %, M 0.4 → 4.3 %, TW 0.5 → 4.3 %.

---

## 10. Development benchmark: primal integral vs. final gap

**Data and method.**
- `T_dev_pi.csv` / `T_dev_pi.tex`, from `T_dev_pi()` in `scripts/make_report_figures_v2.jl`. `--dev-pi` writes only these two files.
- Twelve rows: T_dev without Policy B v1 (no fill). One run per row and instance, seed 42, 60 s. Input: `traces.csv` in `results/development/`.
- Primal integral (PI): `primal_integral` as in the large benchmark, horizon 60 s, in %. All 48 runs have time-stamped traces that start at the initial solution. An independent Python implementation agrees to 1e-14.
- Ranks per instance over the twelve rows, ties averaged, then the mean over four instances. T_dev has a mean gap but no mean rank, so the gap ranks are computed here from T_dev.csv.

**Consistency check.** 47 of 48 final gaps at 60 s equal T_dev.csv. Deviation: Window on swv12, 35.90 % at 60 s vs. 35.46 % in T_dev. Its last improvement (4081 → 4068) is stamped 60.0039 s, just after the limit. Its gap rank (5) is the same either way.

| Row | PI ft10 | la21 | ta01 | swv12 | Mean rank PI | Mean rank gap | Place PI | Place gap |
|---|---|---|---|---|---|---|---|---|
| Full model | 0.53 | 3.47 | 2.80 | 43.36 | 7.000 | 4.750 | 8 | 4 |
| Random | 4.17 | 2.06 | 6.34 | 36.20 | 5.750 | 6.875 | 5 | 7 |
| Window | 1.52 | 2.28 | 2.34 | 40.14 | 5.250 | 3.500 | 4 | 2 |
| Policy A v1 | 11.20 | 10.00 | 9.14 | 40.63 | 11.250 | 11.500 | 12 | 12 |
| Policy A v2 | 4.62 | 7.94 | 6.11 | 37.93 | 8.750 | 8.375 | 9 | 9 |
| Policy A v3 * | 4.30 | 5.42 | 7.55 | 39.44 | 9.250 | 9.625 | 11 | 11 |
| Policy B v1 fill | 1.30 | 3.37 | 2.05 | 39.38 | 4.250 | 5.000 | 3 | 5 |
| Policy B v2 * | 1.07 | 1.90 | 2.09 | 36.26 | 2.500 | 2.375 | 2 | 1 |
| Policy B v3 | 0.99 | 1.60 | 2.08 | 37.90 | 2.000 | 3.625 | 1 | 3 |
| Policy C v1 | 4.00 | 5.02 | 3.62 | 41.68 | 9.000 | 9.125 | 10 | 10 |
| Policy C v2 | 3.93 | 2.43 | 2.61 | 41.42 | 6.750 | 7.375 | 7 | 8 |
| Policy C v3 * | 3.93 | 2.43 | 2.61 | 40.03 | 6.250 | 5.875 | 6 | 6 |

### 10.1 Order within each policy
- **A: same order**, v2 < v3 < v1 (better first) under both measures.
- **C: same order**, v3 < v2 < v1. v2 and v3 have the same final gaps on ft10, la21 and ta01 and near-identical PI; swv12 separates them.
- **B: different.** Gap: v2 < v3 < v1 fill. PI: v3 < v2 < v1 fill. **v2 and v3 swap.** By PI, v3 is ahead on ft10 (0.99 vs. 1.07), la21 (1.60 vs. 1.90) and ta01 (2.079 vs. 2.088); v2 is ahead on swv12 (36.26 vs. 37.90). By gap they tie on the first three and v2 wins swv12.
  - On ft10 and ta01 the two runs have **identical incumbent sequences**, so the PI difference is only when the same incumbents were reached. Treating these two as ties makes the PI mean ranks equal (2.25 each).
  - On la21, the second v2 run (in `benchmark_policyB_v3`) has PI 2.33 against 1.90 in its own folder, with the same seed. That 0.43 is larger than the 0.30 gap between v2 and v3.
  - The mean PI favours v2 (10.33 vs. 10.64), because of swv12.

### 10.2 All twelve rows
- Spearman correlation of the two mean-rank columns: **0.881** (same with PI rounded to 2 decimals).
- Place change of more than two: **only the full model, 4 → 8.** It ends well on ft10 and ta01 but gets there slowly. Random (7 → 5), Window (2 → 4), B v1 fill (5 → 3) and B v3 (3 → 1) move by exactly two.

### 10.3 Are the frozen versions best of their policy?
| Frozen | By gap | By PI |
|---|---|---|
| A v3 | **no**, v2 is better (8.375 vs. 9.625; mean gap 13.16 vs. 13.50 %) | **no**, v2 is better (8.750 vs. 9.250) |
| B v2 | yes | **no** by the mean-rank rule, v3 (2.000 vs. 2.500); within noise, see 10.1 |
| C v3 | yes | yes |

A v3 is better than A v2 only on la21 by gap, and on ft10 and la21 by PI.

### 10.4 Runs that ended or stalled early
PI − final gap in percentage points, with the time of the last improvement:

| Run | ft10 | la21 | ta01 | swv12 |
|---|---|---|---|---|
| A v3 (ran 60 s, stalled) | 0.32 (8.9 s) | 0.26 (4.6 s) | 0.40 (5.8 s) | 1.71 (58.3 s) |
| C v2 (ended at 3.0 / 27.1 / 29.6 s) | 0.17 (1.2 s) | 0.23 (3.3 s) | 0.25 (3.0 s) | 1.86 (59.8 s) |
| C v3 (ended at 5.1 / 40.8 / 34.2 s) | 0.17 (1.2 s) | 0.23 (3.3 s) | 0.25 (3.4 s) | 5.33 (57.1 s) |

On the three small instances the curve is flat after 1–9 s, so PI ≈ final gap. On swv12 none of them stalled; C v3 improves late there, which costs it rank 3 (gap) → 7 (PI).

### 10.5 Summary
The two measures agree on the order within A and C and correlate at 0.88, so there is no fundamental difference. The only version choice that differs is B v2 vs. B v3, where the literal mean-rank rule prefers v3, but the lead comes from identical incumbent sequences with different timing and from la21 within run-to-run variation, so the data do not support a different choice. A v3 is not the best Policy A version under either measure, so that choice was not driven by gap versus primal integral.


---

## 11. Policy A in the development runs: release budget

**Source.** The development runs logged only the median free y. The values below come from replays of the same runs (seed 42, same settings) for exactly the recorded number of iterations: `scripts/development/verification/policyA_budget/replay.jl` → `summary.csv`. Policy A v1 is not in the repository any more; its source was recovered from the session transcript (`score_based_v1.jl` there). n is the drawn target after the cap (75 % of all y; 337 on ft10, 787 on la21; no effect on ta01 and swv12).

**Validity.** All 16 replays reproduce the recorded median free y, and 15 also the incumbent sequence and final makespan. † A v2 on swv12 diverged (final makespan 4047 instead of 4054; 11 sub-problems hit the 1 s wall-clock limit), so its shares are approximate.

| Instance | Version | Iterations | Median free y | Median drawn n | Min. free y | Share free y < 200 | Share free y < n |
|---|---|---|---|---|---|---|---|
| ft10 | Random | 4794 | 337 | 337 | 200 | 0.0 % | 0.0 % |
| ft10 | A v1 | 9145 | 235 | 337 | 139 | 12.2 % | 100.0 % |
| ft10 | A v2 | 6041 | 254 | 337 | 150 | 9.1 % | 100.0 % |
| ft10 | A v3 | 3462 | 337 | 337 | 198 | 0.1 % | 20.6 % |
| la21 | Random | 1680 | 497 | 497 | 200 | 0.0 % | 0.0 % |
| la21 | A v1 | 5715 | 430 | 501 | 182 | 3.3 % | 100.0 % |
| la21 | A v2 | 4363 | 430 | 498 | 178 | 3.5 % | 100.0 % |
| la21 | A v3 | 1429 | 498 | 499 | 197 | 0.8 % | 68.5 % |
| ta01 | Random | 3464 | 501.5 | 501.5 | 200 | 0.0 % | 0.0 % |
| ta01 | A v1 | 3703 | 444 | 499 | 179 | 2.4 % | 100.0 % |
| ta01 | A v2 | 4205 | 449 | 497 | 183 | 2.0 % | 100.0 % |
| ta01 | A v3 | 4119 | 493 | 496 | 190 | 0.3 % | 75.9 % |
| swv12 | Random | 408 | 504 | 504 | 200 | 0.0 % | 0.0 % |
| swv12 | A v1 | 589 | 474 | 493 | 193 | 8.7 % | 100.0 % |
| swv12 | A v2 † | 415 | 436 | 475 | 193 | 8.9 % | 100.0 % |
| swv12 | A v3 | 365 | 439 | 478 | 193 | 7.9 % | 97.0 % |

- **Below the drawn n:** A v1 and A v2 freed fewer y than drawn in every replayed iteration. The cause is k = ⌊n / (n_jobs − 1)⌋ and pairs shared by released operations (§4).
- **Below 200:** A v1 in 2.4–12.2 % and A v2 in 2.0–9.1 % of the iterations, all at low drawn n. A v3 also fell below 200: 0.1–0.8 % on ft10, la21 and ta01, but 7.9 % on swv12, because its fill skips operations that would exceed n and had no `y_floor` in the development runs. Random never did.

**Conclusion.** "A v2 freed fewer y than the drawn budget" is correct (in every iteration); "A v2 violated the release range" is true only for 2–9 % of its iterations and does not separate it from A v3 on swv12 (8.9 % vs. 7.9 %).
