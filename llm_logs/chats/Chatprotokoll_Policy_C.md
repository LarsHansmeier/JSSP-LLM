# Chatprotokoll Policy C

- **Tool:** Claude (Chat)
- **Modell:** Claude Opus 5.5
- **Hinweis:** Manuell aus dem Chatfenster kopiert. Anhänge sind nur namentlich genannt; die zugehörigen Ergebnisordner sind nicht mehr eindeutig zuzuordnen. Teile der Prompts sind Ausgaben des Coding-Agents. Format, Überschriften und Labels wurden nachträglich bereinigt, der Wortlaut nicht.

---

## Prompt 1

Create a policy for policy C:  
Adaptive deterministic control: The LLM designs a deterministic Julia rule that selects the  
neighborhood type and size based on the observed search history.  
Keep it rather simple and be specific when describing how this approach works exactly.  
Do not implement anything but only describe the exact approach and method  
Do not reuse any possible implementations of policy c already in this project, they are outdated artifacts  

## Response 1

Policy C: Adaptive deterministic control  
Policy C is a fixed rule with no randomness. After each fix-and-optimize iteration it looks at what just happened and picks two things for the next one: which kind of neighborhood to use (the type) and how many operations to release (the size k). Given the same instance and the same search history, it always makes the same choice.  

1. Setting it plugs into  
Subproblem: the disjunctive JSSP model has a binary order variable y₍a,b₎ for each pair of operations a, b on the same machine. When the policy releases a set R of operations, every y₍a,b₎ with a, b ∈ R stays free. All other order variables are fixed to their incumbent values. Start times stay continuous and free.  
Solving: Gurobi gets the incumbent as a warm start and a fixed per-subproblem limit T_sub. To keep runs reproducible, set Threads=1 and a fixed Seed, and preferably use WorkLimit instead of a wall-clock limit.  
Release budget: k always stays inside the course-wide range [k_min, k_max], counted in operations. This is the same range Policies A and B use.  
Acceptance: the new solution replaces the incumbent only if Z_new < Z_inc (makespans are integers).  
2. Three neighborhood types  
Each type has a cursor that moves forward after every iteration that doesn’t improve the incumbent. This is needed because a rejected iteration leaves the incumbent unchanged. Without the cursor, a deterministic rule would release exactly the same set again.  

| Type | How exactly k operations are chosen | Cursor after a failed iteration |
|---|---|---|
| CB: Critical blocks (intensify) | Compute the incumbent’s critical path, the longest path in the disjunctive graph. Split it into critical blocks, i.e., maximal runs of consecutive critical operations on the same machine. Start at block number c_CB and add whole blocks, wrapping around cyclically, until k is reached. If all critical operations are in and there are still fewer than k, add the operations directly before and after each released operation on its machine, in increasing start time. Trim to exactly k by start time. | c_CB ← next block |
| TW: Time window (local in time) | Sort all N operations by incumbent start time S, breaking ties by operation index. Release the k consecutive operations starting at position p_TW, wrapping around. | p_TW ← (p_TW + ⌈k/2⌉) mod N |
| MA: Machines (local in resources) | Sort machines by load (total processing time), highest first, ties by index. Starting at machine c_MA, release all operations of whole machines while they fit in k. Fill any remaining slots with the next machine’s operations, earliest start times first. | c_MA ← next machine |

Ties are always broken by a fixed priority order: CB, then TW, then MA.  

3. What the policy tracks  
After each iteration, these values are updated:  

t: iteration counter  
τ, k: current type and size  
improved: whether the last iteration improved the incumbent  
status: either solved (Gurobi proved the subproblem optimal within its limit) or hard (Gurobi hit the limit)  
fail_streak: consecutive failures of the current type  
u: iterations since the last improvement of the incumbent  
s_CB, s_TW, s_MA: one score per type, updated by exponential smoothing: s_τ ← (1−α)·s_τ + α·r, where r = (Z_old − Z_new)/Z_old if the iteration improved and r = 0 otherwise. All scores start at 0.  
the cursors from section 2  
4. Decision rule  
Warm-up (t = 1, 2, 3): run CB, TW and MA once each, in that order, all with k = k_min. This gives every type a first score.  

From then on, after every iteration, apply these steps in order:  

Size:  
If it improved, keep k. The neighborhood worked.  
If it didn’t improve and the status is solved, set k ← min(k_max, k + Δ). The neighborhood was searched completely and contains nothing better, so make it larger.  
If it didn’t improve and the status is hard, set k ← max(k_min, k − Δ). The subproblem was too big to solve within the limit, so make it smaller.  
Type:  
If it improved, keep τ and set fail_streak = 0.  
Otherwise increase fail_streak by 1. When fail_streak reaches F, switch to whichever of the other two types has the highest score, and reset fail_streak to 0.  
Restart: when u reaches U_R, set k = k_min, reset all scores to 0, and set u = 0. This deliberately starts a new small-to-large cycle when the search has stalled.  
If the type stays the same and the iteration failed, move that type’s cursor forward as described in section 2.  
The underlying idea: the size reacts to how hard the subproblem was, and the type reacts to how successful each type has been.  

5. Parameters (fix these before benchmarking)  

| Parameter | Value |
|---|---|
| k_min, k_max | the course-wide release-budget range |
| Δ (size step) | max(1, round(0.1·(k_max − k_min))) |
| α (score smoothing) | 0.3 |
| F (failures before switching type) | 2 |
| U_R (iterations without improvement before restart) | 10 |
| T_sub | same as for the other policies |

6. Logging per iteration  
For the anytime analysis and the report, log: t, elapsed time, τ, k, the size of the released set |R|, the Gurobi status and subproblem gap, Z_inc, improved, all three scores, and whether a restart happened. With this log, every decision the policy made can be reconstructed exactly from its history.  

Do you want me to save this as a spec document in the project, so it sits next to your other files and can go into the report?  

## Prompt 2

Create a prompt for integrating this solution into my existing code. It should create a new file src/"dynamic.js" for the approach. It should reuse everything else like the release budget range and take this logic from the two other already implemented policies. Benchmarking should also work the same as the other policies and be saved into a folder results/benchmark_policyA_v1  

## Response 2

I wrote the prompt so the agent checks your code before changing anything. It uses the policy spec from above unchanged.  

````markdown
# Task: Implement Policy C (adaptive deterministic control) in the existing JSSP fix-and-optimize codebase

## 0. Explore the codebase first (no code changes yet)
Before writing anything, read the repository and identify:
- The fix-and-optimize loop (incumbent handling, subproblem construction, Gurobi call, acceptance).
- How Policy A and Policy B are implemented: their file locations, function signatures, and how they are registered with/called by the main loop.
- Where the **release-budget range** [k_min, k_max] is defined and how policies receive it.
- How the subproblem is built from a set of released operations: which order variables are freed or fixed, warm start, per-subproblem time/work limit, Gurobi parameters.
- Existing helpers you can reuse: critical-path computation, operation start times, machine sequences, machine loads, logging, validation/feasibility checker.
- How benchmarking works for Policies A and B: runner script, instance list, seeds, time limits, output format, file naming.

Write a short summary of what you found (file names + function names) before implementing.

**Ignore any existing file called `policy_c.jl` or other older Policy C drafts.** They are outdated. Do not copy or reuse them.

## 1. Constraints
- Create **one new file: `src/dynamic.jl`** containing Policy C. Change other files only as much as needed to register/call the policy and run the benchmark, in the same way Policies A and B are wired in.
- Reuse everything that already exists: release-budget range, subproblem builder, Gurobi configuration, warm start, acceptance rule, validator, logging utilities, benchmark runner. Do not duplicate these. If a helper Policy C needs already exists (e.g., critical path), call it.
- Policy C must use the **same interface** as Policies A and B (same inputs/outputs), so the main loop treats all policies the same way.
- No randomness inside Policy C. Same instance + same history → same decisions.
- Do not change the behavior of Policy A, Policy B, the random baseline or the full Gurobi model.

## 2. Policy C specification

### 2.1 Neighborhood types
k is the number of released operations, always clamped to [k_min, k_max] from the existing release-budget range. Each type has a cursor that advances after every non-improving iteration of that type. Ties are broken by operation/machine index, and type ties by the fixed priority CB > TW > MA.

- **CB (critical blocks):** Compute the incumbent's critical path and split it into critical blocks (maximal runs of consecutive critical operations on the same machine). Starting at block `c_CB`, add whole blocks cyclically until k is reached. If all critical operations are added and there are still fewer than k, add the immediate machine predecessor/successor of each released operation, in increasing start time, until k. Trim to exactly k by start time. On failure: `c_CB` → next block (cyclic).
- **TW (time window):** Sort all N operations by incumbent start time (ties: operation index). Release the k consecutive operations starting at position `p_TW` (cyclic). On failure: `p_TW = (p_TW + ceil(k/2)) mod N`.
- **MA (machines):** Sort machines by load (sum of processing times), descending (ties: index). Starting at machine `c_MA`, release all operations of whole machines while they fit into k. Fill the remaining slots with the next machine's operations, earliest start time first. On failure: `c_MA` → next machine (cyclic).

### 2.2 History state (kept inside the policy across iterations)
`t` (iteration), current type `τ`, current size `k`, `improved` (last iteration), `status` ∈ {solved, hard}, `fail_streak`, `u` (iterations since the last incumbent improvement), scores `s_CB, s_TW, s_MA` (initialized to 0), cursors `c_CB, p_TW, c_MA` (initialized to the first element).
- `solved` = Gurobi proved the subproblem optimal within its limit; `hard` = it hit the time/work limit.
- Improvement = `Z_new < Z_inc` (integer makespan).
- Score update after each iteration of type τ: `s_τ = (1-α)*s_τ + α*r`, where `r = (Z_old - Z_new)/Z_old` if improved and `r = 0` otherwise.

### 2.3 Decision rule
**Warm-up (t = 1, 2, 3):** CB, TW, MA in this order, each with k = k_min.

**After every later iteration, apply in this order:**
1. Size:
   - improved → keep k
   - not improved and `solved` → `k = min(k_max, k + Δ)`
   - not improved and `hard` → `k = max(k_min, k - Δ)`
2. Type:
   - improved → keep τ and set `fail_streak = 0`
   - otherwise `fail_streak += 1`; if `fail_streak ≥ F`, switch to the higher-scoring of the **other two** types (ties: CB > TW > MA) and set `fail_streak = 0`.
3. Restart: if `u ≥ U_R`, set `k = k_min`, reset all scores to 0 and set `u = 0`.
4. If the type stays the same and the iteration failed, advance that type's cursor.

### 2.4 Parameters (constants at the top of `src/dynamic.jl`, frozen for benchmarking)
- `Δ = max(1, round(Int, 0.1*(k_max - k_min)))`
- `α = 0.3`
- `F = 2`
- `U_R = 10`
- Per-subproblem limit and Gurobi settings: **same as Policies A/B** (reuse, do not redefine).

## 3. Logging
Per iteration, log (using the existing logging format, extended where needed): `t`, elapsed time, type, k, size of the released set, Gurobi status, subproblem gap, Z_inc, improved, s_CB, s_TW, s_MA, restart flag.

## 4. Benchmarking
- Run Policy C through the **same benchmark runner** as Policies A and B: same instances, initial solutions, seeds, time limits, Gurobi configuration and release-budget range.
- Save all outputs in **`results/benchmark_policyC_v1/`**, using the same file structure and naming scheme as the existing Policy A/B result folders.
- Do not overwrite or modify any existing results folder.

## 5. Checks before you finish
1. Every released set has size within [k_min, k_max]. Add an assertion.
2. Every final and intermediate incumbent passes the existing feasibility checker.
3. Determinism: running one small instance twice with identical settings gives the identical sequence of (type, k, released set).
4. A short smoke run on one small instance completes and writes to `results/benchmark_policyC_v1/`.
5. Policies A and B still run unchanged.

## 6. Report back
List the files you created or changed, how Policy C is registered, the command to run the benchmark, and the smoke-test results.
````

I changed two things from what you asked for. Check whether they’re right before you paste the prompt:  

dynamic.jl instead of dynamic.js. Your project is in Julia (JuMP/Gurobi), so a .js file wouldn’t run. If you really want JavaScript, change the name back in section 1.  
results/benchmark_policyC_v1/ instead of benchmark_policyA_v1. Saving into the Policy A folder would overwrite or mix in your existing Policy A results. If you did mean the Policy A folder, change it in section 4.  

## Prompt 3 (enthält Output des Coding-Agents)

- [Anhang: `comparison.csv`]
- [Anhang: `policyC_log.csv`]

- [Anhang: `runs.csv`]

- [Anhang: `traces.csv`]
Policy C is worse than the baselines on all four instances except Gurobi on swv12, and it stops improving after a few seconds. All four solutions passed the feasibility checker.  

Final primal gap after 60 s (Gurobi, random and window from benchmark_prev; A and B v2 from earlier runs, for context):  

Instance    Gurobi    Random    Window    Policy A    Policy B v2    Policy C  
ft10    0.00 %    3.98 %    0.86 %    3.87 %    0.65 %    3.87 % (966)  
la21    1.53 %    1.72 %    1.15 %    7.84 %    0.67 %    4.78 % (1096)  
ta01    1.14 %    5.52 %    1.38 %    5.93 %    1.79 %    3.17 % (1270)  
swv12    41.82 %    32.20 %    35.46 %    35.00 %    31.14 %    40.56 % (4221)  
From policyC_log.csv:  

ft10    la21    ta01    swv12  
Iterations    12,112    3,164    5,109    308  
Last improvement    it. 53, after 1.1 s    it. 34, after 5.6 s    it. 472, after 6.2 s    it. 128, after 32.6 s  
Types CB / TW / MA    6048 / 6062 / 2    1573 / 1589 / 2    2553 / 2542 / 14    157 / 149 / 2  
Improvements CB / TW / MA    1 / 10 / 0    5 / 13 / 0    28 / 12 / 4    10 / 2 / 0  
k range, median k    22–37, 32    14–56, 34    14–57, 34    4–16, 9  
Restarts    1207    312    500    26  
Median free y (iterations below 200)    222 (3774 = 31 %)    386 (316)    393 (606)    436 (29)  
Subproblems hitting the time limit    0    3    0    29  
Why C falls behind  

It stalls early. On ft10 the last improvement is in iteration 53; the remaining roughly 12,000 iterations bring nothing.  
The restart fires every 10 iterations without improvement. That resets k to k_min and all scores to 0, which happened 1207 times on ft10. So k can never grow for long, and the scores carry almost no information.  
MA is almost never used, as I noted after the smoke test. With scores at 0, the tie-break CB > TW > MA makes C alternate between CB and TW. On ta01, the only instance where MA got more than 2 iterations, it improved 4 times out of 14.  
The subproblems are too small. Almost all are solved optimally in about 4–12 ms, and 31 % of the ft10 iterations free fewer than the 200 y at the low end of the budget range. That is the same issue as in Policy A and the original Policy B, caused by the operations-to-k conversion.  
Possible adjustments, if C is allowed to change. None of this is implemented yet.  

A much larger restart threshold, so k can actually grow.  
Including the current type in the switch decision, or breaking ties in favour of the type used longest ago.  
Filling up to the y budget as in _fill. In Policy B, that last change brought the biggest gain.  
Each method was run once with seed 42, so small differences are not meaningful.  

Which changes would you recommend?  

## Response 3

I’d make three changes, in this order. The first fixes a rule violation, the second explains most of the stalling, and neither of them is parameter tuning. I also checked the log, and it adds two findings to your analysis.  

What the log adds  
1. Most iterations re-solve a subproblem that was already solved. I counted iterations where both the incumbent and the released set were identical to an earlier iteration:  

|  | ft10 | la21 | ta01 | swv12 |
|---|---|---|---|---|
| Exact repeats | 89 % | 86 % | 75 % | 18 % |

You can see this at the start of ft10. Iterations 16, 17, 20 and 21 release exactly the same 37 operations, even though the CB cursor moves from 2 to 5. Once k is large enough to include every critical block plus its neighbours, the cursor no longer changes anything. The window positions in TW also repeat after a few steps, because the incumbent stays the same. So after iteration 53 on ft10, the policy mostly re-solves the same dozen subproblems. That is why it stops improving: the 12,000 iterations are not 12,000 different searches.  

2. On ft10, C never comes close to large neighbourhoods. The maximum k of 37 operations gives at most 281 free y, so the upper part of the 200–800 range is never used. 31 % of iterations are even below 200. On la21 and ta01, k reaches its maximum in only 1 % of iterations, because the restart resets it first.  

Recommended changes  
1. Control the size in free y, not in operations. Make the size target a number of free y within [200, 800]. Adjust it by Δ_y = 10 % of the range, using the same up/down rule as now. Build the released set by adding operations in the type’s order until the free y reach the target, as _fill does in Policy B.  

The course requires that all policies respect the same release-budget range, and C currently doesn’t. So this is a compliance fix that you can justify in the report, not tuning.  
It also gave the biggest gain in B.  
2. Skip subproblems that were already solved. Keep a list of the released sets already solved for the current incumbent, and clear it whenever the incumbent improves. If a newly built set is on the list, don’t call Gurobi. Treat it as “searched completely, no improvement”: move the cursor forward and increase the size right away.  

This is deterministic and only a few lines of code.  
It attacks the 75–89 % waste directly and pushes the size upward when the neighbourhoods are exhausted, which the current restart prevents.  
3. Replace the fixed restart. Reset the size to its minimum only after F consecutive failures at the maximum size. Don’t reset the scores at all.  

With change 2, the size grows quickly through exhausted neighbourhoods, so a restart only happens once the large neighbourhoods have failed too. That is what the restart was meant to do.  
Resetting the scores 1,207 times means C was effectively not adaptive, so stop doing that.  
4. Break score ties by the type used longest ago, instead of the fixed CB > TW > MA order. This is a small change and it fixes MA almost never being used. On ta01, the only instance where MA got a real chance, it improved in 4 of 14 iterations.  

I wouldn’t include the current type in the switch decision. Switching after F failures is intended, and once changes 2 and 3 are in, the problem you saw there mostly goes away.  

Method notes for the report  
Call the result Policy C v2, freeze it, and report v1 alongside it, as you did for B. The assignment only requires the policies to be frozen before the final benchmark.  
Changes 1, 2 and 4 are structural fixes based on what the log shows. They don’t tune parameters to these four instances, so you can defend them even though you diagnosed them on the benchmark set. I’d leave α, F and Δ as they are. Tuning those on four instances with one seed would be overfitting.  
If you like, I can update the spec and the integration prompt for v2. The prompt would write to a new folder, results/benchmark_policyC_v2/, so v1 is kept.  

## Prompt 4

Create a prompt for these changes as C v2  

## Response 4

Here’s the prompt for Policy C v2. It leaves v1 untouched, so you can report v1 and v2 side by side.  

````markdown
# Task: Implement Policy C v2 (adaptive deterministic control, revised) in the existing JSSP fix-and-optimize codebase

## 0. Context and exploration (no code changes yet)
Policy C v1 is implemented in `src/dynamic.jl` and was benchmarked to `results/benchmark_policyC_v1/` (method name `PolicyC_Dynamic`). The log analysis found the following problems with v1:
- 75–89 % of iterations re-solved an identical subproblem (same incumbent, same released set).
- Size was controlled in operations, so the free y often fell below the release-budget minimum (31 % of ft10 iterations had < 200 free y; ft10 never exceeded 281).
- A fixed restart every 10 non-improving iterations reset size and scores, so k rarely grew and the scores carried almost no information.
- The fixed tie-break CB > TW > MA meant MA was almost never selected.

Before writing code, read and summarize (file + function names):
- `src/dynamic.jl` (Policy C v1) and how it is registered with the main loop and the benchmark runner.
- Policy B v2, especially the `_fill` helper: how it counts free y for a set of released operations and how it fills a set up to a y budget.
- Where the release-budget range for free y (currently 200:800) is defined and how policies receive it.
- The benchmark runner, its output files (`runs.csv`, `traces.csv`, policy log) and folder naming.

## 1. Constraints
- Create a **new file `src/dynamic_v2.jl`** with method name **`PolicyC_Dynamic_v2`**. **Do not modify `src/dynamic.jl`** or any v1 results; v1 must stay reproducible.
- Reuse everything that already exists: the release-budget range, free-y counting, `_fill` (or its underlying logic), the subproblem builder, Gurobi settings, warm start, acceptance, validator, logging and benchmark runner. Do not duplicate them. If `_fill` is private to Policy B, move it to a shared location, but leave Policy B's behavior unchanged.
- Same interface as the other policies. No randomness.
- Do not change the parameter values α = 0.3 and F = 2.

## 2. What stays the same as v1
- Three neighborhood types: CB (critical blocks), TW (time window), MA (machines). They use the same orderings, the same cursors and the same cursor-advance rules as v1, except where section 3 changes them.
- History state, the score update `s_τ = (1-α)·s_τ + α·r` with `r = (Z_old - Z_new)/Z_old` (or `r = 0` if there is no improvement), the warm-up (CB, TW, MA once each), the `solved`/`hard` status definition, the acceptance rule (`Z_new < Z_inc`) and the type-switch rule (after `F` consecutive failures, switch to the higher-scoring of the **other two** types).

## 3. Changes in v2

### Change 1 — Size is a free-y target, filled as in `_fill`
- Replace `k` (number of operations) with **`y_target` ∈ [y_min, y_max]**, the existing release-budget range in free y. Start at `y_target = y_min` (also during warm-up).
- Size step: `Δ_y = max(1, round(Int, 0.1*(y_max - y_min)))`.
- Size update after each iteration, using the same logic as v1 but in y:
  - improved → keep `y_target`
  - not improved and `solved` → `y_target = min(y_max, y_target + Δ_y)`
  - not improved and `hard` → `y_target = max(y_min, y_target - Δ_y)`
- **Construction:** each type produces an **ordered candidate list of operations**, starting at its cursor. Add operations in this order using the `_fill` logic until the released set's free y ≥ `y_target`, never exceeding `y_max`. Follow `_fill`'s existing rule for operations that would overshoot.
  - **CB order:** critical blocks starting at block `c_CB` (cyclic), then the machine predecessors/successors of already listed operations in increasing start time, then all remaining operations in increasing start time, starting cyclically at the start time of block `c_CB`.
  - **TW order:** all operations sorted by start time (ties: operation index), starting at position `p_TW`, cyclic. Cursor advance on failure: `p_TW = (p_TW + ceil(n_released/2)) mod N`.
  - **MA order:** machines by load, descending (ties: index), starting at machine `c_MA`, cyclic. Within a machine, operations are ordered by start time.
- If an instance cannot reach `y_min` at all, handle it the same way Policies A/B do.

### Change 2 — Skip duplicate subproblems
- Keep a set `solved_sets` of the released sets (as sorted operation-ID tuples) already solved **for the current incumbent**. Clear it whenever the incumbent improves.
- If a newly built released set is already in `solved_sets`, **do not call Gurobi**. Treat the iteration as "not improved, status `solved`": advance the cursor, apply the size increase, `fail_streak += 1`, `u += 1`, and count it toward Change 3. **Do not update the scores** for skipped iterations.
- Check the time limit on every iteration, including skipped ones.
- Safety guard: after 1000 consecutive skipped iterations, stop the search, keep the incumbent and log `stop_reason = "exhausted"`. The trace must still be written up to the time limit the same way as for other methods.

### Change 3 — Restart only after failing at maximum size, never reset the scores
- Remove the fixed restart (`U_R = 10`) and its score reset.
- Track `fails_at_max`: consecutive non-improving iterations (skipped iterations included) with `y_target == y_max`. Reset it to 0 on improvement or whenever `y_target < y_max`.
- If `fails_at_max ≥ F`, then set `y_target = y_min` and `fails_at_max = 0`. **Do not touch the scores, cursors or `solved_sets`.**

### Change 4 — Least-recently-used tie-break
- Track `last_used[τ]` (the iteration number of the last time type τ was used, including skipped iterations).
- When switching types and the two candidates have equal scores (`abs(diff) < 1e-12`), choose the one with the **smaller `last_used`**. Only if that is also tied, fall back to CB > TW > MA.

## 4. Logging
Use the same policy-log columns as v1, but replace `k` with `y_target` and add `skipped` (bool), `fails_at_max`, `last_used_CB`, `last_used_TW`, `last_used_MA` and `stop_reason`. Write `sub_status = SKIPPED_DUPLICATE` for skipped iterations. Count only real Gurobi calls in `iterations`, `share_time_limit` and `median_sub_time` in `runs.csv`, and add a separate column `n_skipped`.

## 5. Benchmarking
- Use the same runner, instances (ft10, la21, ta01, swv12), initial solutions, seed (42), 60 s time limit, Gurobi configuration and release-budget range as v1 and the baselines.
- Save everything to **`results/benchmark_policyC_v2/`** with the same file structure as `results/benchmark_policyC_v1/`. Do not overwrite any existing folder.
- Also produce the comparison table and the anytime plot as before, now including `PolicyC_Dynamic_v2` next to `PolicyC_Dynamic` (v1).

## 6. Checks before you finish
1. Every **solved** subproblem has free y within [y_min, y_max]. Assert this.
2. No Gurobi call happens for a released set that is already in `solved_sets`. Assert this. Report the share of duplicate (skipped) iterations per instance.
3. The scores are never reset. Restarts happen only when `fails_at_max ≥ F`.
4. Determinism: two runs on ft10 with identical settings produce the same sequence of (type, y_target, released set).
5. All incumbents pass the feasibility checker.
6. On ft10, `n_free_y` reaches values near `y_max`. Report the min/median/max of `n_free_y` and the number of iterations per type (MA should now be selected regularly).
7. Policies A, B, C v1 and the baselines run unchanged.

## 7. Report back
List the files you created or changed, where `_fill` now lives, the command to run the benchmark, and a per-instance summary for v2 vs v1: final gap, last improvement (iteration and time), Gurobi calls, skipped iterations, restarts, iterations per type and the n_free_y range.
````

I added one rule you didn’t explicitly ask for: the guard that stops the search after 1000 skipped subproblems in a row. Without it, the policy could get stuck skipping duplicates forever, without calling Gurobi again, once every neighbourhood around the current solution has been tried. Write it in the report as a safety measure, not as a change to the policy.  

## Prompt 5 (enthält Output des Coding-Agents)

Policy C v2 beats v1 on all four instances, but on three of them it stops searching long before the 60 s limit. All solutions passed the feasibility checker, and all 1526 tests pass.  

Final primal gap after 60 s  

| Instance | Gurobi | Random | Window | Policy B v2 | C v1 | C v2 |
|---|---|---|---|---|---|---|
| ft10 | 0.00 % | 3.98 % | 0.86 % | 0.65 % | 3.87 % | 3.76 % (965) |
| la21 | 1.53 % | 1.72 % | 1.15 % | 0.67 % | 4.78 % | 2.20 % (1069) |
| ta01 | 1.14 % | 5.52 % | 1.38 % | 1.79 % | 3.17 % | 2.36 % (1260) |
| swv12 | 41.82 % | 32.20 % | 35.46 % | 31.14 % | 40.56 % | 39.56 % (4191) |

Policy B v2 is from its earlier run, for context.  

C v1 vs. C v2 per instance  

|  | ft10 v1 / v2 | la21 v1 / v2 | ta01 v1 / v2 | swv12 v1 / v2 |
|---|---|---|---|---|
| Last improvement | it. 53, 1.1 s / it. 24, 1.2 s | it. 34, 5.6 s / it. 33, 3.3 s | it. 472, 6.2 s / it. 94, 3.0 s | it. 128, 32.6 s / it. 231, 59.8 s |
| Gurobi calls | 12,112 / 99 | 3,164 / 284 | 5,109 / 1,905 | 308 / 168 |
| Skipped iterations (share of all iterations) | – / 1,045 (91 %) | – / 1,170 (80 %) | – / 6,035 (76 %) | – / 64 (28 %) |
| Search ended | 60 s / exhausted after 3.0 s | 60 s / exhausted after 27.1 s | 60 s / exhausted after 29.6 s | 60 s / 60 s |
| Restarts | 1207 / 94 | 312 / 118 | 500 / 658 | 26 / 11 |
| Iterations CB / TW / MA | 6048/6062/2 / 573/1/571 | 1573/1589/2 / 527/498/430 | 2553/2542/14 / 2839/2555/2547 | 157/149/2 / 118/28/86 |
| n_free_y min / median / max (solved) | 107/222/281 / 204/270/337 | 105/386/649 / 200/560/787 | 105/393/712 / 200/564/800 | 190/436/772 / 235/588/798 |

What the four changes achieved  

Change 1 (size in free y): works. Every solved subproblem has free y within [y_min, y_max], and the maximum is reached (337 on ft10, 787–800 on the others).  
Change 4 (least-recently-used tie-break): MA is now selected regularly.  
Changes 2 and 3 (duplicate skipping, restart at max size): they cause the early stop. After the last improvement, the state (type, cursor, y_target) runs through a short cycle, so the same sets keep coming back. They are all skipped until the safety guard ends the search after 1000 skips in a row. The incumbent is kept and the trace is drawn to 60 s, as specified.  
TW is starved on ft10: it was used only once outside warm-up. Its score stays 0 after warm-up, so the switch only alternates between CB and MA, which have scores above 0. The tie-break only applies when scores are equal.  
On swv12, the time limit now matters more: 27 % of subproblems hit the limit, compared with 9 % in v1, because the larger sets make the subproblems harder.  
To use the rest of the time limit, the policy would need a way out of these cycles instead of stopping. Two options:  

Advance the cursors further when a set is skipped (e.g. +1 per skip, regardless of type).  
When exhausted, restart with a different TW start position.  
I haven't implemented either, since the spec defines the stop.  

Checks  

Free y range: an assertion enforces y_min ≤ free y ≤ y_max for every solved set; never violated.  
No duplicate solves: an assertion prevents solving a set already in solved_sets. An independent check found 0 sets solved twice for the same incumbent. Skip shares are in the table.  
Scores and restarts: scores are never reset, and restarts happen only after F failures at y_max (both checked over whole runs and in the tests).  
Determinism: two ft10 runs made identical (type, y_target, released set) decisions over all 1145 iterations.  
Feasibility: every incumbent the policy saw, and every final solution, passed check_schedule.  
ft10 range: n_free_y of solved sets is 204 / 270 / 337 (min / median / max), with y_max = 337. On ft10, MA was used regularly, but TW was not (see above).  
Other policies unchanged:  
score_based.jl and dynamic.jl are byte-identical to before.  
All four Policy B variants produce exactly the same release sets as the saved version.  
Policy A, Policy B and C v1 report n_skipped = 0.  
One deviation from the spec, then corrected: at first I cleared solved_sets on every accepted incumbent change, including moves with equal makespan. That let the search move back and forth between equivalent schedules and solve 124 sets twice. Now solved_sets is cleared only on improvement, as specified.  

Files  

src/dynamic_v2.jl (new):  
PolicyCv2State holds the per-run state; policyC_v2_selector creates it.  
policyC2_cb_order, policyC2_tw_order and policyC2_ma_order build each type's ordered operation list.  
policyC2_fill adds operations until free y ≥ y_target and skips operations that would exceed y_max.  
_policyC2_switch implements the least-recently-used tie-break.  
policyC_v2_log joins the policy log with the loop's iteration log.  
It reuses policyC_blocks and the constants α, F, warm-up and priority from v1.  
src/matheuristic.jl:  
A selector may now return SKIP_ITERATION (no Gurobi call) or STOP_SEARCH (end the search; the trace is drawn to the time limit).  
The result has stop_reason.  
fao_diagnostics counts only real Gurobi calls and adds n_skipped.  
src/structure_based.jl: _pairs_of(inst) is extracted as a helper, unchanged in behaviour.  
src/JSSPLab.jl: include line and exports.  
scripts/benchmark_window.jl: registers PolicyC_Dynamic_v2; runs.csv gets n_skipped and stop_reason; policy logs are written with cols = :union, so v1 and v2 share policyC_log.csv.  
test/runtests.jl: Policy C v2 tests.  
Where the fill logic lives  

Free y are counted with _pairs_of / _n_free_y from src/structure_based.jl.  
Policy B's _fill (_release_set) stays there unchanged.  
C v2 uses its own policyC2_fill. Policy B's rule stops at the first operation that would overshoot, which could leave a set below y_min. C v2 therefore uses Policy A's rule: skip that operation and continue.  
Command  

````sh
julia --project=. scripts/benchmark_window.jl --methods=PolicyC_Dynamic_v2 --out=benchmark_policyC_v2 --reuse=benchmark_policyC_v1
````

From Julia: random_fao(inst; select_free = policyC_v2_selector()).  

Results are in results/benchmark_policyC_v2/: runs.csv, traces.csv, comparison.csv, anytime.png, median_sub_time.png and policyC_log.csv (v2 rows; v1's log remains in benchmark_policyC_v1). comparison.csv and the anytime plot also include C v1, Gurobi, random and window. results/benchmark_policyC_v1/ was not changed.  

Each method was run once with seed 42, so small differences are not meaningful.  
- [Anhang: `comparison.csv`]
- [Anhang: `policyC_log.csv`]

- [Anhang: `runs.csv`]

- [Anhang: `traces.csv`]

## Response 5

C v2 is a real improvement, and the agent’s report holds up. All four changes did what they were meant to, the checks are solid, and it handled the equal-makespan problem correctly. I checked the v2 log and found the actual cause of the early stop. It’s smaller than the report suggests.  

Overall result  
v2 beats v1 on all four instances. The biggest gains are on la21 (4.78 % → 2.20 %) and ta01 (3.17 % → 2.36 %).  
Against the baselines: C v2 beats random on ta01 and Gurobi on swv12. Window and B v2 are still better on every instance.  
Change 1 (size in free y) fixed the budget compliance. The higher subproblem times in the second plot are the expected cost of larger neighbourhoods.  
Why the search runs out  
1. The scores become meaningless and starve TW. Final scores on ft10:  

|  | s_CB | s_TW | s_MA |
|---|---|---|---|
| ft10 | 3·10⁻⁵ | 0 | 1.26·10⁻¹² |
| ta01 | 3·10⁻¹⁹ | 4·10⁻²⁵⁵ | 3·10⁻²¹ |

After many failures, each score shrinks by a factor of 0.7 per use, so after a while they only compare noise. On ft10, MA beats TW because 1.26·10⁻¹² is just above the 10⁻¹² tie tolerance, so the least-recently-used tie-break never applies. As a result, ft10 tried only 76 new sets after its last improvement, all of them CB and MA. TW, with about 100 window positions at each of 11 size levels, was never tried. “Exhausted” on ft10 therefore means exhausted for CB and MA only, not for the policy.  

2. Equal-makespan moves aren’t fully used. According to the report, your loop accepts new schedules with equal makespan. However, solved_sets is keyed only by the released set. A set that was solved around a different schedule with the same makespan counts as a duplicate and gets skipped, even though it’s a new subproblem. That blocks exactly the sideways movement that could lead out of a local optimum.  

Recommendation: one more version (v3), then freeze  
I’d make exactly two changes. Both fix specific errors in the v2 rules rather than tuning parameters:  

Ignore scores that are too small to mean anything. When switching types, compare scores only if at least one of the two candidates has s ≥ ε = 10⁻⁴, i.e. a smoothed relative improvement of 0.01 %. Otherwise choose the least recently used type. This fixes TW starvation without changing α.  
Key duplicates by schedule, not by makespan. Make each solved_sets entry the pair (fingerprint of the incumbent’s machine sequences, released set), and never clear the set during a run. A set solved around a new equal-makespan schedule is then allowed, and moving back to an earlier schedule is still recognised. This also prevents the back-and-forth that produced the 124 double solves.  
Keep the 1000-skip guard. After these changes, it should only fire when there’s genuinely nothing left to try.  

I would not use the agent’s two suggestions. Moving the cursors further per skip or restarting TW at a different position only changes the order of the same few sets. It doesn’t enlarge the set of neighbourhoods.  

For the report, whatever you decide  
The early stop is a finding worth reporting. A purely deterministic policy reaches a local optimum with respect to its own neighbourhoods within a few seconds. Random and window keep improving because their neighbourhoods keep changing. That is a fair point about Policy C’s design.  

Since this is now v3, I’d freeze it whatever the result. Otherwise you are tuning on the four benchmark instances.  

Should I write the v3 prompt in the same format, saving results to results/benchmark_policyC_v3/?  

## Prompt 6

Write the prompt for your suggested changes  

## Response 6

Here’s the prompt for Policy C v3. Like the previous one, it leaves v1 and v2 unchanged.  

````markdown
# Task: Implement Policy C v3 (final version) in the existing JSSP fix-and-optimize codebase

## 0. Context and exploration (no code changes yet)
Policy C v2 is implemented in `src/dynamic_v2.jl` (method `PolicyC_Dynamic_v2`, results in `results/benchmark_policyC_v2/`). The v2 log showed two problems:
- **Scores become meaningless and starve a type.** After many failures, the scores decay to values like 10⁻¹² to 10⁻²⁵⁵, so comparing them compares noise. On ft10 the final scores were s_CB = 3·10⁻⁵, s_TW = 0, s_MA = 1.26·10⁻¹². MA beat TW because it was just above the 10⁻¹² tie tolerance, so the least-recently-used tie-break never applied and TW was used only once after warm-up. Of the 76 new sets solved after the last improvement on ft10, none was TW.
- **Duplicates are keyed by makespan instead of schedule.** The main loop accepts new schedules with equal makespan, but `solved_sets` is cleared only on improvement and contains only released sets. A set solved around a *different* schedule with the same makespan is wrongly skipped as a duplicate. This blocks sideways movement on plateaus and leads to the early "exhausted" stops (ft10 after 3.0 s, la21 after 27.1 s, ta01 after 29.6 s).

Before writing code, read and summarize (file + function names):
- `src/dynamic_v2.jl`: state struct, selector, the order/fill helpers, `_policyC2_switch`, the duplicate handling and logging.
- In `src/matheuristic.jl`: **confirm exactly when the loop accepts a new incumbent schedule** (strictly better only, or equal makespan too) and how the selector can see the current incumbent schedule. Report this explicitly. Do **not** change the acceptance rule; it is shared by all methods.

## 1. Constraints
- Create a **new file `src/dynamic_v3.jl`** with method name **`PolicyC_Dynamic_v3`**. Reuse the v2 helpers (ordering, `policyC2_fill`, block computation, constants) by calling them, not by copying them. **Do not modify `src/dynamic.jl` or `src/dynamic_v2.jl`**, and do not modify any existing results folder.
- Everything not listed in section 2 stays exactly as in v2: the three types and their orders, the cursors, the free-y size target with Δ_y, the size update, warm-up, the score update with α = 0.3, F = 2, restart at max size (`fails_at_max ≥ F`, scores never reset), skip semantics (no Gurobi call, cursor advance, size increase, `fail_streak`/`u`/`fails_at_max` updates, no score update), the 1000-skip safety guard and the time-limit check on every iteration.
- No randomness. Same interface as the other policies.

## 2. Changes in v3

### Change A — Switch by score only when the scores mean something
When a type switch is triggered (`fail_streak ≥ F`), the candidates are the **other two** types a and b:
1. If `max(s_a, s_b) ≥ ε` with **ε = 1e-4**: choose the type with the higher score. If `abs(s_a - s_b) < 1e-12`, apply step 2.
2. Otherwise choose the type with the smaller `last_used`. If that is also tied, fall back to CB > TW > MA.

Rationale (for code comments and the report): s is a smoothed relative improvement, so 1e-4 corresponds to 0.01 %. Below that, a type has effectively stopped improving and its score carries no information.

### Change B — Duplicate detection per schedule
- Define the **schedule fingerprint** of an incumbent as its machine sequences: for each machine, the ordered list of operation IDs. Store it in an exact, comparable form (e.g. `Vector{Vector{Int}}` or a tuple), not just a hash, so collisions are impossible.
- Replace `solved_sets` with a set of pairs **(fingerprint, sorted released-set tuple)**. **Never clear it during a run.**
- A newly built released set is a duplicate if and only if (current incumbent fingerprint, set) is already stored. Handle duplicates exactly as skips in v2.
- Consequences:
  - After a sideways move to a new equal-makespan schedule, the sets can be solved again around that new schedule.
  - Returning to an earlier schedule makes its pairs count as duplicates again, so back-and-forth between equivalent schedules is ruled out.
- If section 0 shows that the loop does **not** accept equal-makespan schedules, implement Change B anyway (it is then equivalent to v2's rule) and state this clearly in the report.

## 3. Logging
Use the same columns as the v2 policy log, plus:
- `schedule_id`: an integer index for each distinct fingerprint, in order of first visit
- `sideways` (bool): the incumbent schedule changed with equal makespan in this iteration
- `switch_mode` ∈ {`score`, `lru`, `priority`, empty if no switch}

In `runs.csv`, add `n_schedules` (number of distinct schedules visited) and `n_sideways`.

## 4. Benchmarking
- Use the same runner, instances (ft10, la21, ta01, swv12), initial solutions, seed (42), 60 s limit, Gurobi configuration and release-budget range as before.
- Save everything to **`results/benchmark_policyC_v3/`** with the same structure as `results/benchmark_policyC_v2/`, reusing the stored v1/v2 and baseline results for the comparison.
- `comparison.csv` and the anytime and median_sub_time plots must include `PolicyC_Dynamic`, `PolicyC_Dynamic_v2` and `PolicyC_Dynamic_v3` next to gurobi, random and window.

## 5. Checks before you finish
1. No (fingerprint, released set) pair is solved twice in any run. Assert this, and also check it independently from the log.
2. Every solved subproblem has free y within [y_min, y_max]. Assert this.
3. On ft10, TW is selected after warm-up. Report iterations and improvements per type for every instance, and how often each `switch_mode` occurred.
4. Determinism: two ft10 runs with identical settings produce the same sequence of (type, y_target, released set, schedule_id).
5. All incumbents and final solutions pass `check_schedule`.
6. `src/dynamic.jl` and `src/dynamic_v2.jl` are byte-identical to before. Policies A, B, C v1 and C v2 produce exactly the same decisions as their saved versions. The full test suite passes, with new tests for Changes A and B.

## 6. Report back
- Files created or changed, and the benchmark command.
- What the loop's acceptance rule is (section 0).
- A per-instance table of v3 vs v2: final gap, last improvement (iteration and time), Gurobi calls, skipped iterations, `n_schedules`, `n_sideways`, iterations and improvements per type, restarts and `stop_reason`/end time.

**This is the final version of Policy C.** After this benchmark, do not tune or change it further. Report any remaining weaknesses as findings instead of fixing them.
````

Check the result in section 0 of the agent’s report first. Change B only takes effect if your loop really accepts schedules with equal makespan. The v2 report suggests it does, but the prompt has the agent confirm it.  

## Prompt 7 (enthält Output des Coding-Agents)

Policy C v3 is done and benchmarked. It is clearly better than v2 only on swv12; on ft10, la21 and ta01 it ends at exactly the same makespan, and on all three it still stops searching well before 60 s. All solutions passed the feasibility checker, and all 1833 tests pass.  

Acceptance rule (section 0). The loop in random_fao (src/matheuristic.jl, line 228) accepts a solution if sub_ms < cur_ms || (accept_equal && sub_ms == cur_ms && cand_y != cur_y). accept_equal defaults to true, and the benchmark doesn't change it. So equal-makespan schedules with different machine sequences are accepted (sideways moves); improved is set only for a strictly smaller makespan. The selector receives the current schedule as incumbent. So Change B really has an effect here: it is not equivalent to v2's rule.  

Final primal gap after 60 s:  

| Instance | Gurobi | Random | Window | C v1 | C v2 | C v3 |
|---|---|---|---|---|---|---|
| ft10 | 0.00 % | 3.98 % | 0.86 % | 3.87 % | 3.76 % | 3.76 % (965) |
| la21 | 1.53 % | 1.72 % | 1.15 % | 4.78 % | 2.20 % | 2.20 % (1069) |
| ta01 | 1.14 % | 5.52 % | 1.38 % | 3.17 % | 2.36 % | 2.36 % (1260) |
| swv12 | 41.82 % | 32.20 % | 35.46 % | 40.56 % | 39.56 % | 34.70 % (4045) |

v2 vs. v3 per instance:  

|  | ft10 v2 / v3 | la21 v2 / v3 | ta01 v2 / v3 | swv12 v2 / v3 |
|---|---|---|---|---|
| Last improvement | it. 24, 1.2 s / same | it. 33, 3.3 s / same | it. 94, 3.0 s / it. 141, 3.4 s | it. 231, 59.8 s / it. 199, 57.1 s |
| Gurobi calls | 99 / 212 | 284 / 528 | 1905 / 2251 | 168 / 231 |
| Skipped | 1045 / 1157 | 1170 / 1564 | 6035 / 2830 | 64 / 4 |
| Distinct schedules / sideways moves (v3 only) | 16 / 4 | 20 / 4 | 70 / 54 | 47 / 7 |
| Iterations CB/TW/MA after warm-up | 572/0/570 / 467/440/460 | 526/497/429 / 708/699/683 | 2838/2554/2546 / 1713/1694/1672 | 117/27/85 / 107/70/55 |
| Improvements CB/TW/MA | 8/0/4 / 8/0/4 | 11/4/0 / 11/4/0 | 28/4/2 / 24/8/2 | 12/1/1 / 31/7/1 |
| Type switches by score / LRU / priority (v3) | 17 / 658 / 0 | 14 / 1022 / 0 | 26 / 2494 / 0 | 28 / 62 / 0 |
| Restarts | 94 / 112 | 118 / 171 | 658 / 420 | 11 / 10 |
| End of search | exhausted 3.0 s / exhausted 5.1 s | exhausted 27.1 s / exhausted 40.8 s | exhausted 29.6 s / exhausted 34.2 s | 60 s / 60 s |

Checks  

No (schedule, set) pair solved twice: enforced by an assertion. Two independent checks agree, with 0 duplicates in every run:  
the test harness records every pair actually sent to Gurobi;  
the log is checked by (schedule_id, released).  
Free y range: an assertion enforces y_min ≤ free y ≤ y_max for every solved set; never violated (ft10: 200…337, the others up to 787–800).  
TW on ft10: TW is now selected regularly (440 iterations after warm-up, compared with 0 in v2). It still produced no improvement there.  
Determinism: two ft10 runs made identical (type, y_target, released set, schedule_id) decisions over all 1370 iterations.  
Feasibility: every incumbent the policy saw, and every final solution, passed check_schedule.  
Other policies unchanged:  
dynamic.jl, dynamic_v2.jl and all other src files except JSSPLab.jl (include and exports) are byte-identical to before this task. So A, B, C v1 and C v2 make exactly the same decisions.  
The full suite passes, including new tests for Change A (all three switch modes, including v2's 1.26·10⁻¹² case) and Change B (fingerprint, no duplicates, sideways counting, TW after warm-up).  
Remaining weaknesses (findings, not fixed, as agreed)  

The search still stops early on three instances: ft10 after 5.1 s, la21 after 40.8 s, ta01 after 34.2 s. Sideways moves do happen, but rarely (4 on ft10 and la21). So few new schedules appear, and every (schedule, set) pair is eventually used up.  
Change A in practice: after the first improvements, most switches use least-recently-used order (between 69 % of switches on swv12 and 99 % on ta01). The scores fall below ε quickly, so in effect the policy rotates through the three types.  
Same final result as v2 on ft10, la21 and ta01: the extra sets mostly come after the last improvement. Only on swv12, which never stopped early, did v3's better use of TW and the sideways moves pay off: 34.70 % vs. 39.56 %.  
Behind Policy B v2 on all four instances: B v2 reached 0.65 / 0.67 / 1.79 / 31.14 %.  
Harder subproblems on swv12: 16 % hit the 1-s time limit (v2: 27 %).  
Files  

src/dynamic_v3.jl (new):  
PolicyCv3State holds the per-run state; policyC_v3_selector creates it.  
schedule_fingerprint gives the exact machine sequences as operation IDs.  
_policyC3_switch implements Change A, with ε = 1e-4.  
policyC_v3_log joins the policy log with the loop's iteration log.  
It reuses policyC2_*_order, policyC2_fill, policyC_blocks, _pairs_of and the constants from v1 and v2.  
src/JSSPLab.jl: include line and exports.  
scripts/benchmark_window.jl: registers PolicyC_Dynamic_v3; runs.csv gets n_schedules and n_sideways.  
test/runtests.jl: Policy C v3 tests.  
The policy log has the new columns schedule_id, sideways (shifted to the iteration whose result moved sideways) and switch_mode.  
Command  

````sh
julia --project=. scripts/benchmark_window.jl --methods=PolicyC_Dynamic_v3 --out=benchmark_policyC_v3 --reuse=benchmark_policyC_v2
````

From Julia: random_fao(inst; select_free = policyC_v3_selector()).  

Results are in results/benchmark_policyC_v3/: runs.csv, traces.csv, comparison.csv, anytime.png, median_sub_time.png and policyC_log.csv. The comparison and both plots include Gurobi, random, window and C v1–v3. No existing results folder was changed. Each method was run once with seed 42, so small differences are not meaningful.  
- [Anhang: `comparison.csv`]
- [Anhang: `policyC_log.csv`]

- [Anhang: `runs.csv`]

- [Anhang: `traces.csv`]

## Response 7

The agent did what the prompt asked, and the checks are complete. My recommendation: freeze v3 as the final Policy C and don’t build a v4.  

Assessment  
swv12 is the only instance where v3 changes the result, from 39.56 % to 34.70 %. That beats window (35.46 %) and Gurobi (41.82 %), but stays behind random (32.20 %) and B v2 (31.14 %). It fits the diagnosis: swv12 was the only instance where v2 used the full 60 s, so TW and the sideways moves had time to help.  
On ft10, la21 and ta01, v3 gives exactly the same result as v2. The traces show why. Until the last improvement, v3 makes the same decisions as v2 (ft10 and la21 even have practically the same timestamps), because the two changes only take effect once the scores fall below ε or a sideways move happens. After that, there are only 4 sideways moves on ft10 and la21, too few to lead anywhere new.  
The early stop now means something real. In v2 it was partly caused by a broken rule (TW starvation). In v3, every type gets its turn, no subproblem is solved twice for the same schedule, and the search still runs out after 5 s on ft10 and about 35–40 s on la21 and ta01. That shows a real limit of a purely deterministic policy: it reaches a local optimum with respect to all of its own neighbourhoods, and there is no random element to move it away from there. Another fix would turn C into a different method, such as one with random restarts, and that would no longer be Policy C.  
For the report  
Development history as part of the method. For each version, the log finding and the structural change:  
v1 → v2: budget compliance (free y), duplicate skipping, restart only at maximum size, least-recently-used tie-break  
v2 → v3: scores that are too small no longer count, duplicates are checked per schedule  
Point out that the changes were derived from logs of the four benchmark instances, but that α, F and Δ were never tuned.  

Main finding for C. Adaptive control without randomness quickly runs out of neighbourhoods. Size control and type selection work (MA and TW are now used, and the budget is used in full), but on small instances the deterministic neighbourhood system runs out in seconds. Random and window keep changing their neighbourhoods and therefore keep improving.  
Positioning. C v3 is mid-field. It beats random on ta01 and Gurobi and window on swv12, but is behind B v2 on all four instances. Since each method was run once (seed 42), present this as a trend, not a significant result.  
The claude/policy_c.jl file in the project is still the outdated draft. Should I replace it with a short final spec of C v3, covering the rules, parameters and version history? That way the project and your report describe the same version.  

