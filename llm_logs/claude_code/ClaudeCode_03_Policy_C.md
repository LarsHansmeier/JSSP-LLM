# Claude-Code-Log: Policy C (adaptive deterministic control): Implementierung v1–v3

- **Tool:** Claude Code (VS Code), Modell `claude-opus-5-5`
- **Zeitraum (UTC):** 2026-11-23 13:32 bis 2026-11-23 14:23
- **Rohlog:** `c95e0280…jsonl`
- **Hinweis:** Automatisch aus dem Rohlog erzeugte Lesefassung. Nutzer-Prompts und Antworten des Agents sind vollständig; Tool-Aufrufe sind kurz dargestellt, Tool-Ausgaben gekürzt. Nicht enthalten: interne Denkschritte (im Rohlog leer), Editor-Hinweise, Systemnachrichten. Maßgeblich ist das Rohlog.

---

## Prompt 1 (2026-11-23 13:32 UTC)

````text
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

### Agent

I'll start with step 0: looking for older Policy C drafts and the loop parts that Policy C will read (status, makespan of the subproblem).

**Tool: Bash** (Find Policy C drafts and read loop result handling)
````sh
cd "/Users/larshansmeier/Repos/OR Lab B" && find . -iname "*policy*c*" -o -iname "*dynamic*" | grep -v "^./results" ; ls prompts prompts/*; sed -n 188,232p src/matheuristic.jl
````

<details><summary>Tool-Ausgabe</summary>

````
prompts/README.md

prompts:
Policy A
README.md

prompts/Policy A:
Discussion Policy A
Implementation Policy A

        # (3) check remaining time again (setup counts), then solve
        remaining = time_limit - elapsed()
        remaining < 0.05 && break
        sub_limit = max(0.01, min(sub_time_limit, remaining))
        set_attribute(model, "TimeLimit", sub_limit)
        t_sub = time()
        optimize!(model)
        sub_time = time() - t_sub
        sub_time > sub_limit + 5 &&
            @warn "$(inst.name), iteration $it: subproblem ran $(round(sub_time, digits = 1)) s " *
                  "with limit $(round(sub_limit, digits = 2)) s – machine asleep/paused?"

        # (4) read, check, accept
        status = string(termination_status(model))
        sub_ms = missing
[… gekürzt, vollständig im Rohlog]
````

</details>

There are no older Policy C drafts in the repo (no `policy_c.jl`), so there's nothing to ignore.

**Step 0 summary**
- **Loop:** `random_fao` in `src/matheuristic.jl`.
  - Each iteration it draws the budget n ~ U{`n_free_min`:`n_free_max`} = 200:800 free y, caps it at 75 % of all pairs, and calls `select_free(inst, incumbent, history, rng, n)`. The selector returns the y pairs to leave free; all others are fixed.
  - It then sets the warm start and the time limit `min(sub_time_limit = 1 s, remaining)` and solves with Gurobi.
  - Acceptance: a strictly better solution, or an equal makespan with changed sequences. Every accepted solution goes through `check_schedule`.
  - `history` holds one `IterationRecord` per iteration with `sub_status` (OPTIMAL/TIME_LIMIT), `sub_makespan`, `improved`, `time` and so on. It has no subproblem gap.
- **Policies A and B** are closures/callable objects with exactly this `select_free` signature:
  - Policy A: `src/score_based.jl`, `policyA_selector`, which converts n into an operation count with `policyA_k(inst, n) = floor(n/(n_jobs−1))`.
  - Policy B: `src/structure_based.jl`, `policyB_*_selector`, with `compute_structural_features` for heads, tails, slack, critical operations and machine sequences.
  - Both release y by the rule "at least one of the two operations is released".
- **Budget:** there is no k_min/k_max in operations, only the y range 200:800. For Policy C I convert it the same way A and B do: k_min = `policyA_k(n_free_min)`, k_max = `policyA_k(min(n_free_max, 75 % cap))`. On ft10 that gives 22…37 operations.
- **Benchmark:** `scripts/benchmark_window.jl`. Settings: seed 42, 60 s, Big-M from the start solution, instances ft10, la21, ta01 and swv12. Each method registers by name in `METHODS` and `run_one`. Policy B writes its own log (`policyB_log.csv`); Policy C will do the same.

**Planned changes outside `src/dynamic.jl`**
- `src/matheuristic.jl`: the iteration log gets a `sub_gap` field (Gurobi's relative gap of the subproblem), because the spec asks to log it. Behaviour does not change.
- `src/JSSPLab.jl`: include line and export.
- `scripts/benchmark_window.jl`: register Policy C and write its log.

**Tool: Bash** (Add subproblem gap to iteration log)
````sh
cd "/Users/larshansmeier/Repos/OR Lab B" && SP=/private/tmp/claude-501/-Users-larshansmeier-Repos-OR-Lab-B/c95e0280-db5e-4c2e-8f4e-1aab41d4fc08/scratchpad && cp src/matheuristic.jl $SP/matheuristic_before_C.jl && cp -R src $SP/src_before_C && python3 - <<'EOF'
p='src/matheuristic.jl'; s=open(p).read()
rep=[
("""    (:iteration, :time, :n_free_y, :sub_status, :sub_makespan, :improved,
     :setup_time, :sub_time, :accepted),
    Tuple{Int, Float64, Int, String, Union{Missing,Int}, Bool, Float64, Float64, Bool}}""",
"""    (:iteration, :time, :n_free_y, :sub_status, :sub_makespan, :improved,
     :setup_time, :sub_time, :accepted, :sub_gap),
    Tuple{Int, Float64, Int, String, Union{Missing,Int}, Bool, Float64, Float64, Bool,
          Union{Missing,Float64}}}"""),
("""        sub_ms = missing
        improved = accepted = false
        if has_values(model)""", """        sub_ms = missing
        sub_gap = has_values(model) ? relative_gap(model) : missing   # Gurobi MIP gap of the subproblem
        improved = accepted = false
        if has_values(model)"""),
("""                        setup_time = setup_time, sub_time = sub_time, accepted = accepted))""",
"""                        setup_time = setup_time, sub_time = sub_time, accepted = accepted,
                        sub_gap = sub_gap))"""),
]
for a,b in rep:
    assert s.count(a)==1, a[:60]; s=s.replace(a,b)
open(p,'w').write(s)
print("ok")
EOF
````

<details><summary>Tool-Ausgabe</summary>

````
ok
````

</details>

Now `src/dynamic.jl`:

**Tool: Write** `/Users/larshansmeier/Repos/OR Lab B/src/dynamic.jl` (261 Zeilen)

<details><summary>Tool-Ausgabe</summary>

````
File created successfully at: /Users/larshansmeier/Repos/OR Lab B/src/dynamic.jl (file state is current in your context — no need to Read it back)
````

</details>

A small cleanup in the neighbourhood dispatch (CB returns two values), then the integration:

**Tool: Edit** `/Users/larshansmeier/Repos/OR Lab B/src/dynamic.jl`
````diff
-     nb = missing
-     R = if st.tau == :CB
-         R, nb = policyC_cb(inst, incumbent, F, k, st.cursor[:CB]); R
-     elseif st.tau == :TW
-         policyC_tw(inst, incumbent, k, st.cursor[:TW])
-     else
-         policyC_ma(inst, incumbent, k, st.cursor[:MA])
-     end
+     nb = missing                                       # number of critical blocks (CB only)
+     if st.tau == :CB
+         R, nb = policyC_cb(inst, incumbent, F, k, st.cursor[:CB])
+     elseif st.tau == :TW
+         R = policyC_tw(inst, incumbent, k, st.cursor[:TW])
+     else
+         R = policyC_ma(inst, incumbent, k, st.cursor[:MA])
+     end
````

**Tool: Bash** (Locate policy log handling in benchmark)
````sh
cd "/Users/larshansmeier/Repos/OR Lab B" && grep -n "policy_log\|policyB_log\|function run_one\|PolicyB\")" scripts/benchmark_window.jl
````

<details><summary>Tool-Ausgabe</summary>

````
The file /Users/larshansmeier/Repos/OR Lab B/src/dynamic.jl has been updated successfully. (file state is current in your context — no need to Read it back)
````

</details>

<details><summary>Tool-Ausgabe</summary>

````
23:#   policyB_log.csv     Policy B only: one row per iteration (type, candidate, |R|, critical ops, improved)
52:function run_one(method, inst; time_limit, n_free_min, n_free_max)
59:    if startswith(method, "PolicyB")                            # fresh Policy B state per run
65:        return merge(res, (policy_log = policyB_log(st, res.iterations),))
97:    runs, traces, policy_log = DataFrame(), DataFrame(), DataFrame()
113:        if haskey(res, :policy_log)               # Policy B: per-iteration log
114:            foreach(row -> push!(policy_log, merge((instance = name, method = method), row);
115:                                 promote = true), res.policy_log)
116:            CSV.write(joinpath(OUT, "policyB_log.csv"), policy_log)
````

</details>

**Tool: Bash** (Register Policy C in module and benchmark)
````sh
cd "/Users/larshansmeier/Repos/OR Lab B" && python3 - <<'EOF'
def apply(p, rep):
    s=open(p).read()
    for a,b in rep:
        assert s.count(a)==1, (p, a[:70]); s=s.replace(a,b)
    open(p,'w').write(s)
apply('src/JSSPLab.jl',[
('include("structure_based.jl")  # Policy B: structural neighbourhoods (policyB_selector)\n',
 'include("structure_based.jl")  # Policy B: structural neighbourhoods (policyB_selector)\ninclude("dynamic.jl")          # Policy C: adaptive deterministic control (policyC_selector)\n'),
("policyB_v3_selector, policyB_log,", "policyB_v3_selector, policyB_log, policyC_selector, policyC_log,"),
])
apply('scripts/benchmark_window.jl',[
('''#   policyB_log.csv     Policy B only: one row per iteration (type, candidate, |R|, critical ops, improved)''',
 '''#   policyB_log.csv     Policy B only: one row per iteration (type, candidate, |R|, critical ops, improved)
#   policyC_log.csv     Policy C only: one row per iteration (type, k, |R|, status, gap, Z_inc, scores, restart)'''),
('''                 "PolicyB_StructureBased_v3"]
const FAO_METHODS''', '''                 "PolicyB_StructureBased_v3", "PolicyC_Dynamic"]
const FAO_METHODS'''),
('''"PolicyB_StructureBased_v2", "PolicyB_StructureBased_v3"]''',
 '''"PolicyB_StructureBased_v2", "PolicyB_StructureBased_v3",
                     "PolicyC_Dynamic"]'''),
('''                   "PolicyB_StructureBased_v3" => (:olive, :solid))''',
 '''                   "PolicyB_StructureBased_v3" => (:olive, :solid),
                   "PolicyC_Dynamic" => (:brown, :solid))'''),
('''    if startswith(method, "PolicyB")                            # fresh Policy B state per run''',
 '''    if method == "PolicyC_Dynamic"                              # fresh Policy C state per run
        st = policyC_selector(; n_free_min, n_free_max)
        res = random_fao(inst; time_limit = time_limit, n_free_min = n_free_min,
                         n_free_max = n_free_max, ub = ub, wall_start = t0, select_free = st)
        return merge(res, (policy_log = policyC_log(st, res.iterations), log_name = "policyC_log.csv"))
    end
    if startswith(method, "PolicyB")                            # fresh Policy B state per run'''),
('''        return merge(res, (policy_log = policyB_log(st, res.iterations),))''',
 '''        return merge(res, (policy_log = policyB_log(st, res.iterations), log_name = "policyB_log.csv"))'''),
('''    runs, traces, policy_log = DataFrame(), DataFrame(), DataFrame()''',
 '''    runs, traces = DataFrame(), DataFrame()
    policy_logs = Dict{String,DataFrame}()        # file name => per-iteration policy log'''),
('''        if haskey(res, :policy_log)               # Policy B: per-iteration log
            foreach(row -> push!(policy_log, merge((instance = name, method = method), row);
                                 promote = true), res.policy_log)
            CSV.write(joinpath(OUT, "policyB_log.csv"), policy_log)''',
 '''        if haskey(res, :policy_log)               # Policy B / C: per-iteration log
            policy_log = get!(policy_logs, res.log_name, DataFrame())
            foreach(row -> push!(policy_log, merge((instance = name, method = method), row);
                                 promote = true), res.policy_log)
            CSV.write(joinpath(OUT, res.log_name), policy_log)'''),
])
print("ok")
EOF
````

<details><summary>Tool-Ausgabe</summary>

````
ok
````

</details>

Now a few unit-level checks before the smoke test. They cover warm-up, set sizes, determinism, feasibility of every incumbent the policy sees, and the control rules over a longer run:

**Tool: Bash** (Check Policy C sizes, determinism, feasibility)
````sh
cd "/Users/larshansmeier/Repos/OR Lab B" && caffeinate -i julia --project=. -e '
include("src/JSSPLab.jl"); using .JSSPLab
function run(inst, tl)
    st = policyC_selector(); feas = Ref(true); seen = Ref(0)
    f = (i, c, h, r, n) -> (feas[] &= check_schedule(i, c; verbose = false)[1]; seen[] += 1; st(i, c, h, r, n))
    res = random_fao(inst; time_limit = tl, select_free = f, ub = makespan(inst, initial_schedule(inst)))
    return res, policyC_log(st, res.iterations), feas[], seen[]
end
for (name, tl) in (("ft06", 3), ("ft10", 10))
    inst = load_jsplib(name)
    run(inst, 1)                                              # warm-up (JIT)
    (r1, l1, f1, n1), (r2, l2, _, _) = run(inst, tl), run(inst, tl)
    m = min(length(l1), length(l2))
    key(l) = [(x.type, x.k, x.released) for x in l[1:m]]
    println(name, ": iterations ", length(l1), "/", length(l2), ", k range [", l1[1].k_min, ", ", l1[1].k_max, "], Δ=", JSSPLab.policyC_delta(l1[1].k_min, l1[1].k_max),
            "\n  first types: ", join([x.type * "(" * string(x.k) * ")" for x in l1[1:min(12, end)]], " "),
            "\n  all |R| in [k_min,k_max]: ", all(x -> x.k_min <= x.n_released <= x.k_max, l1),
            ", every incumbent seen by the policy feasible: ", f1, " (", n1, " calls)",
            ", final feasible: ", check_schedule(inst, r1.schedule; claimed_makespan = r1.incumbent, verbose = false)[1],
            "\n  deterministic (type, k, released) on first ", m, ": ", key(l1) == key(l2),
            "\n  type counts: ", Dict(t => count(x -> x.type == t, l1) for t in ("CB", "TW", "MA")),
            ", restarts: ", count(x -> x.restart, l1), ", improvements: ", count(x -> x.improved === true, l1),
            ", incumbent ", r1.incumbent, ", statuses: ", Dict(s => count(x -> x.sub_status == s, l1) for s in unique(skipmissing(x.sub_status for x in l1))))
end' 2>&1 | grep -v "^Set\|^Academic"
````

<details><summary>Tool-Ausgabe</summary>

````
ft06: iterations 1771/1770, k range [13, 13], Δ=1
  first types: CB(13) TW(13) MA(13) MA(13) CB(13) CB(13) CB(13) TW(13) TW(13) CB(13) CB(13) TW(13)
  all |R| in [k_min,k_max]: true, every incumbent seen by the policy feasible: true (1771 calls), final feasible: true
  deterministic (type, k, released) on first 1770: true
  type counts: Dict("MA" => 2, "TW" => 883, "CB" => 886), restarts: 176, improvements: 2, incumbent 55, statuses: Dict("OPTIMAL" => 1771)
ft10: iterations 1883/1867, k range [22, 37], Δ=2
  first types: CB(22) TW(22) MA(22) MA(24) CB(26) CB(28) TW(30) TW(32) TW(32) TW(32) TW(34) TW(34)
  all |R| in [k_min,k_max]: true, every incumbent seen by the policy feasible: true (1883 calls), final feasible: true
  deterministic (type, k, released) on first 1867: true
  type counts: Dict("MA" => 2, "TW" => 948, "CB" => 933), restarts: 184, improvements: 11, incumbent 966, statuses: Dict("OPTIMAL" => 1883)
````

</details>

**Tool: Edit** `/Users/larshansmeier/Repos/OR Lab B/test/runtests.jl`
````diff
-     @testset "Lower bounds" begin
+     @testset "Policy C (adaptive deterministic control)" begin
+         ft10 = load_jsplib("ft10")
+         s0 = initial_schedule(ft10)
+         runs = map(1:2) do _
+             st = policyC_selector()
+             feasible = Ref(true)
+             f = (i, c, h, r, n) -> (feasible[] &= check_schedule(i, c; verbose = false)[1];
+                                     st(i, c, h, r, n))
+             res = random_fao(ft10; time_limit = 4, ub = makespan(ft10, s0), select_free = f)
+             res, policyC_log(st, res.iterations), feasible[]
+         end
+         (res, log, feas), (_, log2, _) = runs
+         @test feas                                                  # every incumbent seen
+         @test check_schedule(ft10, res.schedule; claimed_makespan = res.incumbent, verbose = false)[1]
+         @test [r.type for r in log[1:3]] == ["CB", "TW", "MA"] && all(r -> r.k == r.k_min, log[1:3])
+         @test (log[1].k_min, log[1].k_max) == (22, 37)              # policyA_k(200), policyA_k(337)
+         @test all(r -> r.k_min <= r.n_released == r.k <= r.k_max, log)
+         @test all(r -> r.s_CB >= 0 && r.s_TW >= 0 && r.s_MA >= 0, log)
+         m = min(length(log), length(log2))
+         @test [(r.type, r.k, r.released) for r in log[1:m]] == [(r.type, r.k, r.released) for r in log2[1:m]]
+         # size rule: after a failed, optimally solved iteration (t ≥ 3) k grows by Δ (unless restart/k_max)
+         Δ = JSSPLab.policyC_delta(22, 37)
+         for i in 3:length(log)-1
+             a, b = log[i], log[i+1]
+             (a.improved === false && a.sub_status == "OPTIMAL" && !b.restart) || continue
+             @test b.k == min(a.k_max, a.k + Δ)
+         end
+         # neighbourhoods return exactly k distinct operations
+         F = compute_structural_features(ft10, s0)
[… gekürzt, vollständig im Rohlog]
````

**Tool: Bash** (Confirm A/B files unchanged and run tests)
````sh
cd "/Users/larshansmeier/Repos/OR Lab B" && SP=/private/tmp/claude-501/-Users-larshansmeier-Repos-OR-Lab-B/c95e0280-db5e-4c2e-8f4e-1aab41d4fc08/scratchpad && for f in score_based.jl structure_based.jl reference_neighborhoods.jl model.jl checker.jl initial.jl; do cmp -s src/$f $SP/src_before_C/$f && echo "$f unchanged" || echo "$f CHANGED"; done; diff $SP/src_before_C/matheuristic.jl src/matheuristic.jl; caffeinate -i julia --project=. test/runtests.jl 2>&1 | grep -v "^Set\|^Academic" | tail -3
````

<details><summary>Tool-Ausgabe</summary>

````
The file /Users/larshansmeier/Repos/OR Lab B/test/runtests.jl has been updated successfully.
````

</details>

<details><summary>Tool-Ausgabe</summary>

````
score_based.jl unchanged
structure_based.jl unchanged
reference_neighborhoods.jl unchanged
model.jl unchanged
checker.jl unchanged
initial.jl unchanged
53,54c53,55
<      :setup_time, :sub_time, :accepted),
<     Tuple{Int, Float64, Int, String, Union{Missing,Int}, Bool, Float64, Float64, Bool}}
---
>      :setup_time, :sub_time, :accepted, :sub_gap),
>     Tuple{Int, Float64, Int, String, Union{Missing,Int}, Bool, Float64, Float64, Bool,
>           Union{Missing,Float64}}}
203a205
>         sub_gap = has_values(model) ? relative_gap(model) : missing   # Gurobi MIP gap of the subproblem
229c231,232
<                         setup_time = setup_time, sub_time = sub_time, accepted = accepted))
---
>                         setup_time = setup_time, sub_time = sub_time, accepted = accepted,
>                         sub_gap = sub_gap))
Test Summary: | Pass  Total     Time
JSSPLab       | 1409   1409  1m21.3s
````

</details>

**Tool: Bash** (Smoke run Policy C and check A/B still run)
````sh
cd "/Users/larshansmeier/Repos/OR Lab B" && ls results | grep -c policyC_v1; julia --project=. scripts/benchmark_window.jl 10 ft10 --methods=PolicyC_Dynamic --out=benchmark_policyC_v1 2>&1 | grep -E "✓|✗|Warn|Error|Ergebnisse"; ls results/benchmark_policyC_v1; head -3 results/benchmark_policyC_v1/policyC_log.csv | cut -c1-400; S=/private/tmp/claude-501/-Users-larshansmeier-Repos-OR-Lab-B/c95e0280-db5e-4c2e-8f4e-1aab41d4fc08/scratchpad/bC && rm -rf $S && mkdir -p $S && cp -R src scripts data Project.toml Manifest.toml $S/ && cd $S && julia --project=. scripts/benchmark_window.jl 5 ft10 --methods=gurobi,random,PolicyA_ScoreBased,PolicyB_StructureBased_v2,PolicyC_Dynamic --out=t 2>&1 | grep -E "✓|✗|Warn|Error"; ls results/t
````

<details><summary>Tool-Ausgabe</summary>

````
0
ft10   PolicyC_DynamicInc=  966  PG=3.87 %  It=1677  TL-Anteil=0.0  sub(med)=0.004 s  ✓
Ergebnisse: /Users/larshansmeier/Repos/OR Lab B/results/benchmark_policyC_v1
anytime.png
comparison.csv
median_sub_time.png
policyC_log.csv
runs.csv
traces.csv
instance,method,t,type,k,n_released,n_free_y,Z_inc,s_CB,s_TW,s_MA,restart,fail_streak,u,cursor,n_blocks,k_min,k_max,released,time,sub_status,sub_gap,sub_makespan,improved
ft10,PolicyC_Dynamic,1,CB,22,22,138,1108,0.0,0.0,0.0,false,0,0,1,5,22,37,1-8 2-1 2-9 3-2 3-3 3-4 3-5 3-7 4-3 4-6 4-7 5-1 5-8 6-10 7-9 8-2 8-9 9-1 9-3 9-8 10-5 10-10,0.024551868438720703,OPTIMAL,0.0,1082,true
ft10,PolicyC_Dynamic,2,TW,22,22,157,1082,0.0070397111913357395,0.0,0.0,false,0,0,1,,22,37,2-1 2-2 2-3 3-1 3-2 3-3 3-4 4-1 4-2 4-3 6-1 8-1 8-2 8-3 9-1 9-2 9-3 10-1 10-2 10-3 10-4 10-5,0.038947105407714844,OPTIMAL,0.0,1079,true
ft10   gurobi  Inc=  952  PG=2.37 %  ✓
ft10   random  Inc=  967  PG=3.98 %  It=301  TL-Anteil=0.0  sub(med)=0.011 s  ✓
ft10   PolicyA_ScoreBasedInc=  983  PG=5.7 %  It=473  TL-Anteil=0.0  sub(med)=0.009 s  ✓
ft10   PolicyB_StructureBased_v2Inc=  936  PG=0.65 %  It=87  TL-Anteil=0.0  sub(med)=0.014 s  ✓
ft10   PolicyC_DynamicInc=  966  PG=3.87 %  It=787  TL-Anteil=0.0  sub(med)=0.004 s  ✓
anytime.png
comparison.csv
median_sub_time.png
policyB_log.csv
policyC_log.csv
runs.csv
traces.csv
Shell cwd was reset to /Users/larshansmeier/Repos/OR Lab B
````

</details>

Policy C is implemented in `src/dynamic.jl`, registered in the benchmark as `PolicyC_Dynamic`, and the smoke run finished. All 1409 tests pass, and every solution passed the feasibility checker.

**Smoke test** (ft10, 10 s, Policy C only, written to `results/benchmark_policyC_v1/`): final makespan 966 (3.87 % gap), 1677 iterations, median subproblem time 0.004 s, none hit the time limit. The folder has the same structure as the A/B folders: `runs.csv`, `traces.csv`, `comparison.csv`, `anytime.png`, `median_sub_time.png`, plus `policyC_log.csv` with one row per iteration. It contains every field you asked for (t, elapsed time, type, k, released set, Gurobi status, subproblem gap, Z_inc, improved, the three scores, restart flag), plus a few extra columns.

**Two things you should know before the full benchmark:**
1. **Policy C frees fewer y than the budget range.** k is measured in operations, converted the same way as for A and B: k_min = floor(200/(n_jobs−1)), k_max = floor(min(800, 75 % of pairs)/(n_jobs−1)). That gives 22…37 on ft10. Released operations on the same machine share pairs, so with k = 22 Policy C frees only 138–157 y. That is below the y range's lower bound of 200; Policy A and the original Policy B had the same issue. If you want k to grow until n_free_y reaches the target, as in the `_fill` variants, I can add that.
2. **MA is practically never used after warm-up** (2 iterations out of about 1880 on ft10). After two failures the policy switches to the better-scoring of the *other two* types, but the scores are almost always 0, because the restart resets them roughly every 10 iterations. With equal scores, the tie-break (CB > TW > MA) means a switch from CB goes to TW and a switch from TW goes to CB. So C alternates between CB and TW. That is a property of the spec; I implemented it unchanged.

**Files**
- **`src/dynamic.jl` (new):**
  - `PolicyCState` keeps all per-run state: iteration, type, k, fail streak, u, scores and cursors.
  - `policyC_selector(; n_free_min, n_free_max)` creates a fresh Policy C.
  - The three neighbourhoods are `policyC_cb` (with its blocks from `policyC_blocks`), `policyC_tw` and `policyC_ma`.
  - `policyC_log` joins Policy C's own log with the loop's iteration log.
  - The constants α = 0.3, F = 2 and U_R = 10 are at the top of the file; Δ is computed per instance by `policyC_delta`.
- **`src/matheuristic.jl`:** the iteration log gets a field `sub_gap` (Gurobi's relative gap of the subproblem), so it can be logged. The loop's behaviour is unchanged.
- **`src/JSSPLab.jl`:** include line and exports.
- **`scripts/benchmark_window.jl`:** registers `PolicyC_Dynamic` and writes `policyC_log.csv`. Policy B's log file name is unchanged.
- **`test/runtests.jl`:** new Policy C tests.

**How Policy C is wired in:** exactly like A and B. `policyC_selector()` returns a callable object with the same `select_free` signature, which `random_fao` calls in every iteration. It reuses `compute_structural_features` from Policy B for the critical operations. Start solution, warm start, subproblem time limit, Gurobi settings and acceptance all stay with the loop. Policy C ignores the budget n the loop draws each iteration; it controls k itself within [k_min, k_max].

**Assumptions about the spec**
- **Warm-up:** the decision rules apply from the result of iteration 3 onward, so iteration 4 is the first one decided by the rules. Scores are already updated after every warm-up iteration.
- **Cursors:** a cursor only moves under rule 4 (same type and failed). After a type switch, the old type's cursor stays where it was.
- **Solved vs. hard:** "solved" means Gurobi status OPTIMAL; any other status counts as "hard".
- **CB:**
  - Blocks include runs of length 1, so that together they cover all critical operations. They are ordered by the start time of their first operation.
  - Trimming drops the latest-starting operations of the last block added.
  - If the machine neighbours are exhausted, the remaining slots are filled by start time.
- **Start times:** I sort by the incumbent's start times; the critical path comes from the left-shifted incumbent.

**Checks**
1. **Size:** `@assert k_min ≤ |R| = k ≤ k_max` runs in every iteration, and the tests check it across whole runs.
2. **Feasibility:** every incumbent the policy saw (1883 calls on ft10) passed `check_schedule`, as did every final solution.
3. **Determinism:** two runs on ft06 and ft10 gave identical (type, k, released set) sequences, compared over 1770 and 1867 iterations.
4. **Smoke run:** completed and wrote to `results/benchmark_policyC_v1/`.
5. **Policies A and B unchanged:** the files `score_based.jl`, `structure_based.jl`, `model.jl`, `checker.jl` and `initial.jl` are byte-identical to before. In a short benchmark on a scratchpad copy, Gurobi, random, Policy A, Policy B v2 and Policy C all ran and produced feasible solutions.

**Full benchmark command:** this overwrites the 10-s smoke results in that folder.
```bash
julia --project=. scripts/benchmark_window.jl --methods=PolicyC_Dynamic --out=benchmark_policyC_v1 --reuse=benchmark_prev
```
It takes about 4 minutes, with Gurobi, random and window reused from `benchmark_prev`. From Julia: `random_fao(inst; select_free = policyC_selector())`.

## Prompt 2 (2026-11-23 13:45 UTC)

Run the benchmark with Policy C only

### Agent

**Tool: Bash** (Run benchmark with Policy C only)
````sh
cd "/Users/larshansmeier/Repos/OR Lab B" && julia --project=. scripts/benchmark_window.jl --methods=PolicyC_Dynamic --out=benchmark_policyC_v1 --reuse=benchmark_prev 2>&1 | grep -v "^Set\|^Academic"
````

<details><summary>Tool-Ausgabe</summary>

````
Command running in background with ID: bxkkst1xm. Output is being written to: /private/tmp/claude-501/-Users-larshansmeier-Repos-OR-Lab-B/c95e0280-db5e-4c2e-8f4e-1aab41d4fc08/tasks/bxkkst1xm.output. You will be notified when it completes — do not poll that file or sleep while waiting. Read the file only if the user asks for progress, or if you need a line it prints before you can go on, such as a server's ready line or port.
Session cwd remains /Users/larshansmeier/Repos/OR Lab B; directory changes made by the backgrounded command do not apply to subsequent commands.
````

</details>

The Policy C benchmark is running in the background: ft10, la21, ta01 and swv12, 60 s each, about 4 minutes. It writes to `results/benchmark_policyC_v1/` and replaces the 10-s smoke-test results there. The Gurobi, random and window results for comparison are reused from `benchmark_prev`. I'll report back when it's done.

*2026-11-23 13:50 – Hintergrundaufgabe gemeldet: Background command "Run benchmark with Policy C only" completed (exit code 0)*

**Tool: Bash** (Show Policy C benchmark results and log stats)
````sh
cd "/Users/larshansmeier/Repos/OR Lab B" && grep -E "✓|✗|Warn|Error" /private/tmp/claude-501/-Users-larshansmeier-Repos-OR-Lab-B/c95e0280-db5e-4c2e-8f4e-1aab41d4fc08/tasks/bxkkst1xm.output; ls results/benchmark_policyC_v1; python3 - <<'EOF'
import csv, collections, statistics as st
runs = list(csv.DictReader(open('results/benchmark_policyC_v1/runs.csv')))
for r in runs: print(r['instance'], r['method'], r['source'], r['incumbent'], round(float(r['primal_gap'])*100,2), r['iterations'], r['median_n_free_y'], r['feasible'])
log = list(csv.DictReader(open('results/benchmark_policyC_v1/policyC_log.csv')))
for inst in ('ft10','la21','ta01','swv12'):
    L = [x for x in log if x['instance']==inst]
    cnt = collections.Counter(x['type'] for x in L); imp = collections.Counter(x['type'] for x in L if x['improved']=='true')
    ks = [int(x['k']) for x in L]
    stat = collections.Counter(x['sub_status'] for x in L)
    last = max((int(x['t']) for x in L if x['improved']=='true'), default='-')
    lastt = max((float(x['time']) for x in L if x['improved']=='true'), default='-')
    print(inst, len(L), 'types', dict(cnt), 'impr', dict(imp), 'k range', L[0]['k_min'], L[0]['k_max'], 'k median', st.median(ks), 'k max used', max(ks),
          'restarts', sum(x['restart']=='true' for x in L), 'status', dict(stat), 'last impr it', last, 'at', lastt if lastt=='-' else round(lastt,1), 's',
          'free y median', st.median(int(x['n_free_y']) for x in L), 'below 200', sum(int(x['n_free_y'])<200 for x in L))
EOF
````

<details><summary>Tool-Ausgabe</summary>

````
ft10   PolicyC_DynamicInc=  966  PG=3.87 %  It=12112  TL-Anteil=0.0  sub(med)=0.004 s  ✓
la21   PolicyC_DynamicInc= 1096  PG=4.78 %  It=3164  TL-Anteil=0.001  sub(med)=0.01 s  ✓
ta01   PolicyC_DynamicInc= 1270  PG=3.17 %  It=5109  TL-Anteil=0.0  sub(med)=0.012 s  ✓
swv12  PolicyC_DynamicInc= 4221  PG=40.56 %  It=308  TL-Anteil=0.094  sub(med)=0.066 s  ✓
anytime.png
comparison.csv
median_sub_time.png
policyC_log.csv
runs.csv
traces.csv
ft10 gurobi results/benchmark_prev 930 0.0   true
ft10 random results/benchmark_prev 967 3.98 4775 337.0 true
ft10 window results/benchmark_prev 938 0.86 150 337.0 true
la21 gurobi results/benchmark_prev 1062 1.53   true
la21 random results/benchmark_prev 1064 1.72 1674 495.0 true
la21 window results/benchmark_prev 1058 1.15 96 480.0 true
ta01 gurobi results/benchmark_prev 1245 1.14   true
ta01 random results/benchmark_prev 1299 5.52 3534 501.0 true
ta01 window results/benchmark_prev 1248 1.38 327 474.0 true
swv12 gurobi results/benchmark_prev 4259 41.82   true
swv12 random results/benchmark_prev 3970 32.2 409 504.0 true
swv12 window results/benchmark_prev 4068 35.46 62 469.5 true
ft10 PolicyC_Dynamic this run 966 3.87 12112 222.0 true
la21 PolicyC_Dynamic this run 1096 4.78 3164 386.0 true
ta01 PolicyC_Dynamic this run 1270 3.17 5109 393.0 true
[… gekürzt, vollständig im Rohlog]
````

</details>

Policy C is worse than the baselines on all four instances except Gurobi on swv12, and it stops improving after a few seconds. All four solutions passed the feasibility checker.

**Final primal gap after 60 s** (Gurobi, random and window from `benchmark_prev`; A and B v2 from earlier runs, for context):

| Instance | Gurobi | Random | Window | Policy A | Policy B v2 | **Policy C** |
|---|---|---|---|---|---|---|
| ft10 | **0.00 %** | 3.98 % | 0.86 % | 3.87 % | 0.65 % | 3.87 % (966) |
| la21 | 1.53 % | 1.72 % | 1.15 % | 7.84 % | **0.67 %** | 4.78 % (1096) |
| ta01 | **1.14 %** | 5.52 % | 1.38 % | 5.93 % | 1.79 % | 3.17 % (1270) |
| swv12 | 41.82 % | 32.20 % | 35.46 % | 35.00 % | **31.14 %** | 40.56 % (4221) |

**From `policyC_log.csv`:**

| | ft10 | la21 | ta01 | swv12 |
|---|---|---|---|---|
| Iterations | 12,112 | 3,164 | 5,109 | 308 |
| Last improvement | it. 53, after 1.1 s | it. 34, after 5.6 s | it. 472, after 6.2 s | it. 128, after 32.6 s |
| Types CB / TW / MA | 6048 / 6062 / 2 | 1573 / 1589 / 2 | 2553 / 2542 / 14 | 157 / 149 / 2 |
| Improvements CB / TW / MA | 1 / 10 / 0 | 5 / 13 / 0 | 28 / 12 / 4 | 10 / 2 / 0 |
| k range, median k | 22–37, 32 | 14–56, 34 | 14–57, 34 | 4–16, 9 |
| Restarts | 1207 | 312 | 500 | 26 |
| Median free y (iterations below 200) | 222 (3774 = 31 %) | 386 (316) | 393 (606) | 436 (29) |
| Subproblems hitting the time limit | 0 | 3 | 0 | 29 |

**Why C falls behind**
- **It stalls early.** On ft10 the last improvement is in iteration 53; the remaining roughly 12,000 iterations bring nothing.
- **The restart fires every 10 iterations without improvement.** That resets k to k_min and all scores to 0, which happened 1207 times on ft10. So k can never grow for long, and the scores carry almost no information.
- **MA is almost never used,** as I noted after the smoke test. With scores at 0, the tie-break CB > TW > MA makes C alternate between CB and TW. On ta01, the only instance where MA got more than 2 iterations, it improved 4 times out of 14.
- **The subproblems are too small.** Almost all are solved optimally in about 4–12 ms, and 31 % of the ft10 iterations free fewer than the 200 y at the low end of the budget range. That is the same issue as in Policy A and the original Policy B, caused by the operations-to-k conversion.

**Possible adjustments**, if C is allowed to change. None of this is implemented yet.
- A much larger restart threshold, so k can actually grow.
- Including the current type in the switch decision, or breaking ties in favour of the type used longest ago.
- Filling up to the y budget as in `_fill`. In Policy B, that last change brought the biggest gain.

Each method was run once with seed 42, so small differences are not meaningful.

Results in `results/benchmark_policyC_v1/`:
- `comparison.csv`
- `anytime.png`
- `median_sub_time.png`
- `runs.csv`
- `traces.csv`
- `policyC_log.csv`

## Prompt 3 (2026-11-23 13:56 UTC)

````text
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

### Agent

Before coding, step 0. Most of this I know from the last tasks; the key point here is Change 2. Skipping a Gurobi call is not possible through the current interface: `random_fao` calls `select_free` and then always solves.

**Summary**
- **Policy C v1:** `src/dynamic.jl` with `PolicyCState`, `policyC_selector`, `policyC_cb`/`policyC_tw`/`policyC_ma`, `policyC_blocks`, `policyC_log`. Registered in `scripts/benchmark_window.jl` as `PolicyC_Dynamic` (`run_one`; writes `policyC_log.csv`).
- **Fill logic, Policy B `_fill`:** in `src/structure_based.jl`.
  - `pairs_of` (pairs per operation, built inline in `policyB_select`) and `_n_free_y(R, pairs_of)` count free y under the rule "at least one operation released".
  - `_release_set` grows k while the set stays ≤ n, and stops at the first set that would exceed n.
- **Fill logic, Policy A `policyA_release_fill`:** adds operations in order, skips any that would overshoot, and continues.
- **Budget:** `random_fao(...; n_free_min = 200, n_free_max = 800)`. Each iteration n is drawn and capped at `FREE_CAP` = 75 % of all pairs. A policy only receives the drawn n; Policy C v1 received the range through its constructor.
- **Benchmark:** `scripts/benchmark_window.jl` writes `runs.csv` (from `fao_diagnostics`), `traces.csv`, `comparison.csv`, plots and the policy logs. `--reuse` takes other methods' results from an existing folder.

**Planned changes outside `src/dynamic_v2.jl`**
1. **`src/matheuristic.jl`:**
   - A selector may return the new markers `SKIP_ITERATION` (no Gurobi call; the iteration is logged with `sub_status = SKIPPED_DUPLICATE`) or `STOP_SEARCH` (end the search; the trace is continued up to the time limit).
   - `fao_diagnostics` counts only real Gurobi calls and gets `n_skipped`.
   - Nothing changes for selectors that never return these markers.
2. **`src/structure_based.jl`:** the inline `pairs_of` construction becomes the helper `_pairs_of(inst)`, which C v2 reuses. Policy B behaves exactly as before.
3. **`src/JSSPLab.jl` and the benchmark:** registration, an `n_skipped` column, and policy logs written with `cols = :union`, so that v1 and v2 rows can share `policyC_log.csv`.

**Tool: Bash** (Back up src and read loop selection and diagnostics code)
````sh
cd "/Users/larshansmeier/Repos/OR Lab B" && SP=/private/tmp/claude-501/-Users-larshansmeier-Repos-OR-Lab-B/c95e0280-db5e-4c2e-8f4e-1aab41d4fc08/scratchpad && rm -rf $SP/src_before_C2 && cp -R src $SP/src_before_C2 && cp scripts/benchmark_window.jl $SP/benchmark_before_C2.jl && sed -n 140,160p src/matheuristic.jl && sed -n 236,290p src/matheuristic.jl
````

<details><summary>Tool-Ausgabe</summary>

````
    ops = operations(inst)
    Svars = [S[op] for op in ops]
    cur_y = y_values(inst, cur, pairs)             # y values of the current solution
    y_state = fill(Int8(-1), length(pairs))        # -1 free, 0/1 fixed to this value
    y_start = fill(Int8(-1), length(pairs))        # last start value set (-1: none)
    S_start = fill(-1, length(ops))
    build_time = elapsed()

    n_cap = floor(Int, FREE_CAP * length(pairs))
    history = IterationRecord[]

    it = 0
    while best_ms > lb && time_limit - elapsed() >= 0.05
        it += 1
        t_setup = time()
        n = rand(rng, n_free_min:n_free_max)
        n = min(n, n_cap)
        free_set = Set(select_free(inst, cur, history, rng, n))

        # (1) fix/unfix y – pass only status changes to Gurobi
        n_free = 0
    push!(trace, (time = runtime, incumbent = best_ms, bound = lb))
    return (
        status      = best_ms <= lb ? "OPTIMAL" : "TIME_LIMIT",
        incumbent   = best_ms,
[… gekürzt, vollständig im Rohlog]
````

</details>

**Tool: Bash** (Add skip/stop markers to loop, refactor pairs_of helper)
````sh
cd "/Users/larshansmeier/Repos/OR Lab B" && python3 - <<'EOF'
def apply(p, rep):
    s=open(p).read()
    for a,b in rep:
        assert s.count(a)==1, (p, a[:70]); s=s.replace(a,b)
    open(p,'w').write(s)
apply('src/matheuristic.jl',[
("""const DEFAULT_SEED = 42
""", """const DEFAULT_SEED = 42
# Markers a `select_free` may return instead of a pair list (used by Policy C v2):
const SKIP_ITERATION = :skip_iteration   # no Gurobi call; logged as sub_status "SKIPPED_DUPLICATE"
const STOP_SEARCH = :stop_search         # end the search; incumbent kept, trace continued to time_limit
"""),
("""        free_set = Set(select_free(inst, cur, history, rng, n))
""", """        sel = select_free(inst, cur, history, rng, n)
        if sel === STOP_SEARCH
            stopped = true
            break
        elseif sel === SKIP_ITERATION                 # duplicate subproblem: no Gurobi call
            push!(history, (iteration = it, time = elapsed(), n_free_y = 0,
                            sub_status = "SKIPPED_DUPLICATE", sub_makespan = missing,
                            improved = false, setup_time = time() - t_setup, sub_time = 0.0,
                            accepted = false, sub_gap = missing))
            continue
        end
        free_set = Set(sel)
"""),
("""    it = 0
    while best_ms > lb && time_limit - elapsed() >= 0.05""",
 """    it = 0
    stopped = false                                # STOP_SEARCH returned by select_free
    while best_ms > lb && time_limit - elapsed() >= 0.05"""),
("""    push!(trace, (time = runtime, incumbent = best_ms, bound = lb))
    return (""", """    push!(trace, (time = runtime, incumbent = best_ms, bound = lb))
    # stopped by the policy: the incumbent is held until the time limit (same trace end as others)
    stopped && runtime < time_limit && push!(trace, (time = Float64(time_limit), incumbent = best_ms, bound = lb))
    return ("""),
("""        iterations  = history,""", """        iterations  = history,
        stop_reason = stopped ? "exhausted" : missing,"""),
("""Key figures of a FaO run: number of iterations, share of subproblems ending with
TIME_LIMIT, medians of n_free_y / sub_time / setup_time, share of improving and
accepted iterations, and time of the last improvement (`missing` if none).
\"\"\"
function fao_diagnostics(iterations)
    n = length(iterations)""", """Key figures of a FaO run: number of iterations, share of subproblems ending with
TIME_LIMIT, medians of n_free_y / sub_time / setup_time, share of improving and
accepted iterations, and time of the last improvement (`missing` if none).
Only real Gurobi calls are counted; skipped duplicate iterations (Policy C v2) are
reported separately as `n_skipped`.
\"\"\"
function fao_diagnostics(all_iterations)
    iterations = [r for r in all_iterations if r.sub_status != "SKIPPED_DUPLICATE"]
    n = length(iterations)"""),
("""        time_last_improvement = isempty(improvements) ? missing : last(improvements),
    )""", """        time_last_improvement = isempty(improvements) ? missing : last(improvements),
        n_skipped          = length(all_iterations) - n,
    )"""),
])
apply('src/structure_based.jl',[
('''"Number of distinct machine pairs with at least one operation in `R` (free y under rule \\"any\\")."''',
 '''"Machine pairs per operation (from `machine_pairs(inst)`), for counting free y."
function _pairs_of(inst::JSSPInstance)
    pairs_of = Dict(o => Tuple{Op,Op}[] for o in operations(inst))
    for (a, b) in machine_pairs(inst)
        push!(pairs_of[a], (a, b))
        push!(pairs_of[b], (a, b))
    end
    return pairs_of
end

"Number of distinct machine pairs with at least one operation in `R` (free y under rule \\"any\\")."'''),
('''    pairs_of = Dict(o => Tuple{Op,Op}[] for o in slack_order)
    if n_free_y !== nothing
        for (a, b) in machine_pairs(inst)
            push!(pairs_of[a], (a, b))
            push!(pairs_of[b], (a, b))
        end
    end''', '''    pairs_of = n_free_y === nothing ? Dict(o => Tuple{Op,Op}[] for o in slack_order) : _pairs_of(inst)'''),
])
print("ok")
EOF
````

<details><summary>Tool-Ausgabe</summary>

````
ok
````

</details>

Now `src/dynamic_v2.jl`:

**Tool: Write** `/Users/larshansmeier/Repos/OR Lab B/src/dynamic_v2.jl` (248 Zeilen)

<details><summary>Tool-Ausgabe</summary>

````
File created successfully at: /Users/larshansmeier/Repos/OR Lab B/src/dynamic_v2.jl (file state is current in your context — no need to Read it back)
````

</details>

Now the registration and the benchmark changes:

**Tool: Bash** (Register Policy C v2 and extend benchmark outputs)
````sh
cd "/Users/larshansmeier/Repos/OR Lab B" && python3 - <<'EOF'
def apply(p, rep):
    s=open(p).read()
    for a,b in rep:
        assert s.count(a)==1, (p, a[:70]); s=s.replace(a,b)
    open(p,'w').write(s)
apply('src/JSSPLab.jl',[
('include("dynamic.jl")          # Policy C: adaptive deterministic control (policyC_selector)\n',
 'include("dynamic.jl")          # Policy C: adaptive deterministic control (policyC_selector)\ninclude("dynamic_v2.jl")       # Policy C v2: revised control (policyC_v2_selector)\n'),
("policyC_selector, policyC_log,", "policyC_selector, policyC_log, policyC_v2_selector, policyC_v2_log,\n       SKIP_ITERATION, STOP_SEARCH,"),
])
apply('scripts/benchmark_window.jl',[
('''                 "PolicyB_StructureBased_v3", "PolicyC_Dynamic"]
const FAO_METHODS''', '''                 "PolicyB_StructureBased_v3", "PolicyC_Dynamic", "PolicyC_Dynamic_v2"]
const FAO_METHODS'''),
('''                     "PolicyC_Dynamic"]''', '''                     "PolicyC_Dynamic", "PolicyC_Dynamic_v2"]'''),
('''                   "PolicyC_Dynamic" => (:brown, :solid))''', '''                   "PolicyC_Dynamic" => (:brown, :solid),
                   "PolicyC_Dynamic_v2" => (:magenta, :solid))'''),
('''    if method == "PolicyC_Dynamic"                              # fresh Policy C state per run''',
 '''    if method == "PolicyC_Dynamic_v2"                           # fresh Policy C v2 state per run
        st = policyC_v2_selector(; n_free_min, n_free_max)
        res = random_fao(inst; time_limit = time_limit, n_free_min = n_free_min,
                         n_free_max = n_free_max, ub = ub, wall_start = t0, select_free = st)
        return merge(res, (policy_log = policyC_v2_log(st, res.iterations), log_name = "policyC_log.csv"))
    end
    if method == "PolicyC_Dynamic"                              # fresh Policy C state per run'''),
('''                     median_n_free_y = d === nothing ? missing : d.median_n_free_y);''',
 '''                     median_n_free_y = d === nothing ? missing : d.median_n_free_y,
                     n_skipped = d === nothing ? missing : d.n_skipped,
                     stop_reason = d === nothing ? missing : res.stop_reason);'''),
('''            foreach(row -> push!(policy_log, merge((instance = name, method = method), row);
                                 promote = true), res.policy_log)''',
 '''            foreach(row -> push!(policy_log, merge((instance = name, method = method), row);
                                 promote = true, cols = :union), res.policy_log)'''),
('''#   policyC_log.csv     Policy C only: one row per iteration (type, k, |R|, status, gap, Z_inc, scores, restart)''',
 '''#   policyC_log.csv     Policy C only: one row per iteration (type, k / y_target, |R|, status, gap,
#                       Z_inc, scores, restart; v2 also skipped, fails_at_max, last_used_*, stop_reason)'''),
])
print("ok")
EOF
grep -n "push!(runs" -A3 scripts/benchmark_window.jl | head; grep -n "cols = :union\|vcat(old_runs" scripts/benchmark_window.jl
````

<details><summary>Tool-Ausgabe</summary>

````
ok
122:        push!(runs, (instance = name, method = method, source = "this run", reference = ref,
123-                     initial = res.trace[1].incumbent, incumbent = res.incumbent,
124-                     primal_gap = (res.incumbent - ref) / ref, bound = res.bound,
125-                     runtime = res.runtime, feasible = ok,
136:                                 promote = true, cols = :union), res.policy_log)
155:        runs = vcat(old_runs, runs; cols = :union)
````

</details>

**Tool: Bash** (Verify A/B/C v1 unchanged after v2 changes)
````sh
cd "/Users/larshansmeier/Repos/OR Lab B" && SP=/private/tmp/claude-501/-Users-larshansmeier-Repos-OR-Lab-B/c95e0280-db5e-4c2e-8f4e-1aab41d4fc08/scratchpad && for f in score_based.jl dynamic.jl reference_neighborhoods.jl model.jl checker.jl initial.jl; do cmp -s src/$f $SP/src_before_C2/$f && echo "$f unchanged" || echo "$f CHANGED"; done; caffeinate -i julia --project=. -e "
include(\"src/JSSPLab.jl\"); using .JSSPLab
module OB; using ..JSSPLab; import ..JSSPLab: policyA_k; include(\"$SP/src_before_C2/structure_based.jl\"); end
for name in (\"ft10\", \"la21\"), (label, mk_new, mk_old) in (
        (\"B default\", () -> policyB_selector(), () -> OB.policyB_selector()),
        (\"B fill\", () -> policyB_selector(fill_budget = true), () -> OB.policyB_selector(fill_budget = true)),
        (\"B v2\", policyB_v2_selector, OB.policyB_v2_selector),
        (\"B v3\", policyB_v3_selector, OB.policyB_v3_selector))
    inst = load_jsplib(name); new, old = mk_new(), mk_old(); same = Ref(true)
    f = (i, c, h, r, n) -> (a = Set(new(i, c, h, r, n)); same[] &= a == Set(old(i, c, h, r, n)); collect(a))
    res = random_fao(inst; time_limit = 4, select_free = f, ub = makespan(inst, initial_schedule(inst)))
    println(rpad(name, 6), rpad(label, 11), \"identical in all \", length(res.iterations), \" iterations: \", same[],
            \", n_skipped = \", res.diagnostics.n_skipped)
end
" 2>&1 | grep -v "^Set\|^Academic"
````

<details><summary>Tool-Ausgabe</summary>

````
score_based.jl unchanged
dynamic.jl unchanged
reference_neighborhoods.jl unchanged
model.jl unchanged
checker.jl unchanged
initial.jl unchanged
ft10  B default  identical in all 147 iterations: true, n_skipped = 0
ft10  B fill     identical in all 86 iterations: true, n_skipped = 0
ft10  B v2       identical in all 60 iterations: true, n_skipped = 0
ft10  B v3       identical in all 67 iterations: true, n_skipped = 0
la21  B default  identical in all 119 iterations: true, n_skipped = 0
la21  B fill     identical in all 16 iterations: true, n_skipped = 0
la21  B v2       identical in all 31 iterations: true, n_skipped = 0
la21  B v3       identical in all 31 iterations: true, n_skipped = 0
````

</details>

Everything is unchanged. Now the v2 checks on ft10: determinism (2 × 20 s), feasibility, assertions, skip share, restarts, scores and the `n_free_y` range:

**Tool: Bash** (Run Policy C v2 checks on ft10)
````sh
cd "/Users/larshansmeier/Repos/OR Lab B" && caffeinate -i julia --project=. -e '
include("src/JSSPLab.jl"); using .JSSPLab, Statistics
function run(inst, tl)
    st = policyC_v2_selector(); feas = Ref(true); solved_by_inc = Dict{Any,Set{Any}}(); dup_solved = Ref(0)
    f = function (i, c, h, r, n)
        feas[] &= check_schedule(i, c; verbose = false)[1]
        out = st(i, c, h, r, n)
        if out !== SKIP_ITERATION && out !== STOP_SEARCH       # independent duplicate check
            key = c.start; s = get!(solved_by_inc, key, Set{Any}())
            R = st.log[end].released
            R in s && (dup_solved[] += 1); push!(s, R)
        end
        out
    end
    res = random_fao(inst; time_limit = tl, select_free = f, ub = makespan(inst, initial_schedule(inst)))
    return res, policyC_v2_log(st, res.iterations), feas[], dup_solved[]
end
inst = load_jsplib("ft10")
run(inst, 1)
(r1, l1, f1, d1), (r2, l2, _, _) = run(inst, 20), run(inst, 20)
m = min(length(l1), length(l2))
key(l) = [(x.type, x.y_target, x.released) for x in l[1:m]]
solved = [x for x in l1 if !x.skipped && x.stop_reason === missing]
nf = [x.n_free_y for x in solved]
println("ft10 (20 s): rows ", length(l1), ", Gurobi calls ", r1.diagnostics.iterations, ", skipped ", r1.diagnostics.n_skipped,
        " (", round(100 * r1.diagnostics.n_skipped / length(r1.iterations), digits = 1), " %)",
        "\n  deterministic (type, y_target, released) on first ", m, ": ", key(l1) == key(l2),
        "\n  incumbents feasible: ", f1, ", final feasible: ", check_schedule(inst, r1.schedule; claimed_makespan = r1.incumbent, verbose = false)[1],
        "\n  solved sets with free y in [y_min, y_max] = [", l1[1].y_min, ", ", l1[1].y_max, "]: ", all(x -> x.y_min <= x.n_free_y <= x.y_max, solved),
        ", duplicates solved for the same incumbent (independent check): ", d1,
        "\n  n_free_y of solved: min ", minimum(nf), ", median ", median(nf), ", max ", maximum(nf),
        "\n  types (all rows): ", Dict(t => count(x -> x.type == t, l1) for t in ("CB", "TW", "MA")),
        ", improvements by type: ", Dict(t => count(x -> x.type == t && x.improved === true, l1) for t in ("CB", "TW", "MA")),
        "\n  restarts ", count(x -> x.restart, l1), ", all restarts preceded by fails_at_max ≥ F at y_max: ",
        all(i -> !l1[i].restart || (l1[i-1].y_target == l1[i].y_max), 2:length(l1)),
        "\n  scores never reset (no drop from > 0 to 0): ",
        all(i -> all(s -> !(getfield(l1[i-1], s) > 0 && getfield(l1[i], s) == 0), (:s_CB, :s_TW, :s_MA)), 2:length(l1)),
        "\n  incumbent ", r1.incumbent, ", last improvement at t = ", maximum((x.t for x in l1 if x.improved === true); init = 0),
        ", stop_reason ", r1.stop_reason)
' 2>&1 | grep -v "^Set\|^Academic"
````

<details><summary>Tool-Ausgabe</summary>

````
ft10 (20 s): rows 2198, Gurobi calls 764, skipped 1433 (65.2 %)
  deterministic (type, y_target, released) on first 2198: true
  incumbents feasible: true, final feasible: true
  solved sets with free y in [y_min, y_max] = [200, 337]: true, duplicates solved for the same incumbent (independent check): 124
  n_free_y of solved: min 200, median 284.0, max 337
  types (all rows): Dict("MA" => 745, "TW" => 673, "CB" => 780), improvements by type: Dict("MA" => 4, "TW" => 0, "CB" => 8)
  restarts 181, all restarts preceded by fails_at_max ≥ F at y_max: true
  scores never reset (no drop from > 0 to 0): true
  incumbent 965, last improvement at t = 24, stop_reason exhausted
````

</details>

**Tool: Edit** `/Users/larshansmeier/Repos/OR Lab B/src/dynamic_v2.jl`
````diff
-         h.accepted && empty!(st.solved_sets)            # new incumbent: nothing solved for it yet
+         improved && empty!(st.solved_sets)              # improved incumbent: nothing solved for it yet
````

**Tool: Edit** `/Users/larshansmeier/Repos/OR Lab B/src/dynamic_v2.jl`
````diff
- # 2. Duplicate subproblems are skipped: released sets already solved for the current
- #    incumbent (cleared whenever the incumbent changes) are not solved again – the
+ # 2. Duplicate subproblems are skipped: released sets already solved for the current
+ #    incumbent (cleared whenever the incumbent improves) are not solved again – the
````

<details><summary>Tool-Ausgabe</summary>

````
The file /Users/larshansmeier/Repos/OR Lab B/src/dynamic_v2.jl has been updated successfully. (file state is current in your context — no need to Read it back)
````

</details>

<details><summary>Tool-Ausgabe</summary>

````
The file /Users/larshansmeier/Repos/OR Lab B/src/dynamic_v2.jl has been updated successfully. (file state is current in your context — no need to Read it back)
````

</details>

I'll rerun the checks. The independent duplicate check now uses the spec's notion of "same incumbent", i.e. the same makespan since the last improvement:

**Tool: Bash** (Rerun Policy C v2 checks on ft10)
````sh
cd "/Users/larshansmeier/Repos/OR Lab B" && caffeinate -i julia --project=. -e '
include("src/JSSPLab.jl"); using .JSSPLab, Statistics
function run(inst, tl)
    st = policyC_v2_selector(); feas = Ref(true); solved_by_Z = Dict{Int,Set{String}}(); dup = Ref(0)
    f = function (i, c, h, r, n)
        feas[] &= check_schedule(i, c; verbose = false)[1]
        out = st(i, c, h, r, n)
        if out !== SKIP_ITERATION && out !== STOP_SEARCH
            s = get!(solved_by_Z, makespan(i, c), Set{String}())
            R = st.log[end].released
            R in s && (dup[] += 1); push!(s, R)
        end
        out
    end
    res = random_fao(inst; time_limit = tl, select_free = f, ub = makespan(inst, initial_schedule(inst)))
    return res, policyC_v2_log(st, res.iterations), feas[], dup[]
end
inst = load_jsplib("ft10")
run(inst, 1)
(r1, l1, f1, d1), (r2, l2, _, _) = run(inst, 20), run(inst, 20)
m = min(length(l1), length(l2))
key(l) = [(x.type, x.y_target, x.released) for x in l[1:m]]
solved = [x for x in l1 if !x.skipped && x.stop_reason === missing]
nf = [x.n_free_y for x in solved]
println("ft10 (20 s): rows ", length(l1), ", Gurobi calls ", r1.diagnostics.iterations, ", skipped ", r1.diagnostics.n_skipped,
        " (", round(100 * r1.diagnostics.n_skipped / length(r1.iterations), digits = 1), " %), stop_reason ", r1.stop_reason,
        " at ", round(r1.runtime, digits = 1), " s (trace ends at ", r1.trace[end].time, " s)",
        "\n  deterministic (type, y_target, released) on first ", m, ": ", key(l1) == key(l2),
        "\n  incumbents feasible: ", f1, ", final feasible: ", check_schedule(inst, r1.schedule; claimed_makespan = r1.incumbent, verbose = false)[1],
        "\n  solved free y in [", l1[1].y_min, ", ", l1[1].y_max, "]: ", all(x -> x.y_min <= x.n_free_y <= x.y_max, solved),
        ", duplicate Gurobi calls for the same incumbent: ", d1,
        "\n  n_free_y of solved: min ", minimum(nf), ", median ", median(nf), ", max ", maximum(nf),
        "\n  types: ", Dict(t => count(x -> x.type == t, l1) for t in ("CB", "TW", "MA")),
        ", improvements: ", Dict(t => count(x -> x.type == t && x.improved === true, l1) for t in ("CB", "TW", "MA")),
        "\n  restarts ", count(x -> x.restart, l1), ", scores never reset: ",
        all(i -> all(s -> !(getfield(l1[i-1], s) > 0 && getfield(l1[i], s) == 0), (:s_CB, :s_TW, :s_MA)), 2:length(l1)),
        "\n  incumbent ", r1.incumbent, ", last improvement t = ", maximum((x.t for x in l1 if x.improved === true); init = 0))
' 2>&1 | grep -v "^Set\|^Academic"
````

<details><summary>Tool-Ausgabe</summary>

````
ft10 (20 s): rows 1145, Gurobi calls 99, skipped 1045 (91.3 %), stop_reason exhausted at 3.0 s (trace ends at 20.0 s)
  deterministic (type, y_target, released) on first 1145: true
  incumbents feasible: true, final feasible: true
  solved free y in [200, 337]: true, duplicate Gurobi calls for the same incumbent: 0
  n_free_y of solved: min 204, median 270.0, max 337
  types: Dict("MA" => 571, "TW" => 1, "CB" => 573), improvements: Dict("MA" => 4, "TW" => 0, "CB" => 8)
  restarts 94, scores never reset: true
  incumbent 965, last improvement t = 24
````

</details>

**Tool: Edit** `/Users/larshansmeier/Repos/OR Lab B/test/runtests.jl`
````diff
-     @testset "Lower bounds" begin
+     @testset "Policy C v2" begin
+         ft10 = load_jsplib("ft10")
+         s0 = initial_schedule(ft10)
+         runs = map(1:2) do _
+             st = policyC_v2_selector()
+             feasible = Ref(true)
+             f = (i, c, h, r, n) -> (feasible[] &= check_schedule(i, c; verbose = false)[1];
+                                     st(i, c, h, r, n))
+             res = random_fao(ft10; time_limit = 4, ub = makespan(ft10, s0), select_free = f)
+             res, policyC_v2_log(st, res.iterations), feasible[]
+         end
+         (res, log, feas), (_, log2, _) = runs
+         @test feas
+         @test check_schedule(ft10, res.schedule; claimed_makespan = res.incumbent, verbose = false)[1]
+         @test [r.type for r in log[1:3]] == ["CB", "TW", "MA"] && all(r -> r.y_target == 200, log[1:3])
+         @test (log[1].y_min, log[1].y_max) == (200, 337)
+         solved = [r for r in log if !r.skipped && r.stop_reason === missing]
+         @test all(r -> r.y_min <= r.n_free_y <= r.y_max, solved)
+         # no set solved twice for the same incumbent makespan
+         seen = Set{Tuple{Int,String}}()
+         for r in solved
+             @test !((r.Z_inc, r.released) in seen)
+             push!(seen, (r.Z_inc, r.released))
+         end
+         # skipped iterations: logged as such, no Gurobi call, excluded from the diagnostics
+         @test count(r -> r.sub_status == "SKIPPED_DUPLICATE", log) == res.diagnostics.n_skipped
+         @test res.diagnostics.iterations == count(it -> it.sub_status != "SKIPPED_DUPLICATE", res.iterations)
+         # restarts only after F failures at y_max; scores never reset to 0
+         @test all(i -> !log[i].restart || log[i-1].y_target == log[i].y_max, 2:length(log))
[… gekürzt, vollständig im Rohlog]
````

**Tool: Bash** (Run full test suite)
````sh
cd "/Users/larshansmeier/Repos/OR Lab B" && caffeinate -i julia --project=. test/runtests.jl 2>&1 | grep -v "^Set\|^Academic" | tail -4
````

<details><summary>Tool-Ausgabe</summary>

````
The file /Users/larshansmeier/Repos/OR Lab B/test/runtests.jl has been updated successfully.
````

</details>

<details><summary>Tool-Ausgabe</summary>

````
  Schedule from sequences                   |    2             2     0.0s
RNG of the outermost testset: Random.Xoshiro(0xe254e4c322eb32eb, 0xa59bd29cb51ccce8, 0xf24f920b86cc9de8, 0x3b1e873cfd96f6c5, 0x2c8be97dd3616e8e)
ERROR: LoadError: Some tests did not pass: 1515 passed, 0 failed, 1 errored, 0 broken.
in expression starting at /Users/larshansmeier/Repos/OR Lab B/test/runtests.jl:12
````

</details>

**Tool: Bash** (Show the erroring test)
````sh
cd "/Users/larshansmeier/Repos/OR Lab B" && caffeinate -i julia --project=. test/runtests.jl 2>&1 | grep -v "^Set\|^Academic" | grep -B2 -A12 "Error During Test" | head -40
````

<details><summary>Tool-Ausgabe</summary>

````
Policy C v2: Error During Test at /Users/larshansmeier/Repos/OR Lab B/test/runtests.jl:426
  Test threw exception
  Expression: count((r->begin
                #= /Users/larshansmeier/Repos/OR Lab B/test/runtests.jl:426 =#
                r.sub_status == "SKIPPED_DUPLICATE"
            end), log) == res.diagnostics.n_skipped
  TypeError: non-boolean (Missing) used in boolean context
  Stacktrace:
    [1] (::Base.var"#_bool##0#_bool##1"{Main.JSSPLabTests.var"#183#184"})(x::@NamedTuple{t::Int64, type::String, y_target::Int64, n_released::Int64, n_free_y::Int64, Z_inc::Int64, s_CB::Float64, s_TW::Float64, s_MA::Float64, restart::Bool, fail_streak::Int64, u::Int64, cursor::Int64, n_blocks::Int64, y_min::Int64, y_max::Int64, skipped::Bool, fails_at_max::Int64, last_used_CB::Int64, last_used_TW::Int64, last_used_MA::Int64, stop_reason::String, released::String, time::Missing, sub_status::Missing, sub_gap::Missing, sub_makespan::Missing, improved::Missing})
      @ Base ./reduce.jl:1056
    [2] _mapreduce_dim(f::Base.var"#_bool##0#_bool##1"{Main.JSSPLabTests.var"#183#184"}, op::typeof(Base.add_sum), nt::Int64, A::Vector{NamedTuple{(:t, :type, :y_target, :n_released, :n_free_y, :Z_inc, :s_CB, :s_TW, :s_MA, :restart, :fail_streak, :u, :cursor, :n_blocks, :y_min, :y_max, :skipped, :fails_at_max, :last_used_CB, :last_used_TW, :last_used_MA, :stop_reason, :released, :time, :sub_status, :sub_gap, :sub_makespan, :improved)}}, ::Colon)
      @ Base ./reducedim.jl:342
    [3] mapreduce(f::Function, op::Function, A::Vector{NamedTuple{(:t, :type, :y_target, :n_released, :n_free_y, :Z_inc, :s_CB, :s_TW, :s_MA, :restart, :fail_streak, :u, :cursor, :n_blocks, :y_min, :y_max, :skipped, :fails_at_max, :last_used_CB, :last_used_TW, :last_used_MA, :stop_reason, :released, :time, :sub_status, :sub_gap, :sub_makespan, :improved)}}; dims::Colon, init::Int64)
````

</details>

A bug in the test itself: the stop row has no `sub_status` (`missing`). The fix is to compare with `isequal`:

**Tool: Edit** `/Users/larshansmeier/Repos/OR Lab B/test/runtests.jl`
````diff
-         @test count(r -> r.sub_status == "SKIPPED_DUPLICATE", log) == res.diagnostics.n_skipped
+         @test count(r -> isequal(r.sub_status, "SKIPPED_DUPLICATE"), log) == res.diagnostics.n_skipped
````

**Tool: Bash** (Rerun test suite)
````sh
cd "/Users/larshansmeier/Repos/OR Lab B" && caffeinate -i julia --project=. test/runtests.jl 2>&1 | grep -v "^Set\|^Academic" | tail -2
````

<details><summary>Tool-Ausgabe</summary>

````
The file /Users/larshansmeier/Repos/OR Lab B/test/runtests.jl has been updated successfully.
````

</details>

<details><summary>Tool-Ausgabe</summary>

````
Test Summary: | Pass  Total     Time
JSSPLab       | 1526   1526  1m28.5s
````

</details>

**Tool: Bash** (Run benchmark with Policy C v2)
````sh
cd "/Users/larshansmeier/Repos/OR Lab B" && ls results | grep -c "benchmark_policyC_v2"; julia --project=. scripts/benchmark_window.jl --methods=PolicyC_Dynamic_v2 --out=benchmark_policyC_v2 --reuse=benchmark_policyC_v1 2>&1 | grep -v "^Set\|^Academic"
````

<details><summary>Tool-Ausgabe</summary>

````
Command running in background with ID: b13qfaom6. Output is being written to: /private/tmp/claude-501/-Users-larshansmeier-Repos-OR-Lab-B/c95e0280-db5e-4c2e-8f4e-1aab41d4fc08/tasks/b13qfaom6.output. You will be notified when it completes — do not poll that file or sleep while waiting. Read the file only if the user asks for progress, or if you need a line it prints before you can go on, such as a server's ready line or port.
Session cwd remains /Users/larshansmeier/Repos/OR Lab B; directory changes made by the backgrounded command do not apply to subsequent commands.
````

</details>

The Policy C v2 benchmark is running in the background on ft10, la21, ta01 and swv12. It takes up to about 4 minutes; if v2 stops early (`exhausted`), it takes less. Once it's done, I'll send the full report with the v1 vs. v2 comparison per instance.

*2026-11-23 14:08 – Hintergrundaufgabe gemeldet: Background command "Run benchmark with Policy C v2" completed (exit code 0)*

**Tool: Bash** (Evaluate Policy C v1 vs v2 benchmark)
````sh
cd "/Users/larshansmeier/Repos/OR Lab B" && grep -E "✓|✗|Warn|Error" /private/tmp/claude-501/-Users-larshansmeier-Repos-OR-Lab-B/c95e0280-db5e-4c2e-8f4e-1aab41d4fc08/tasks/b13qfaom6.output; ls results/benchmark_policyC_v2; python3 - <<'EOF'
import csv, collections, statistics as st
runs = {(r['instance'], r['method']): r for r in csv.DictReader(open('results/benchmark_policyC_v2/runs.csv'))}
logs = {'PolicyC_Dynamic': list(csv.DictReader(open('results/benchmark_policyC_v1/policyC_log.csv'))),
        'PolicyC_Dynamic_v2': list(csv.DictReader(open('results/benchmark_policyC_v2/policyC_log.csv')))}
for inst in ('ft10','la21','ta01','swv12'):
    for m in ('PolicyC_Dynamic', 'PolicyC_Dynamic_v2'):
        r = runs[(inst, m)]
        L = [x for x in logs[m] if x['instance']==inst]
        imp = [x for x in L if x['improved']=='true']
        last_t = max((int(x['t']) for x in imp), default='-'); last_s = max((float(x['time']) for x in imp), default=None)
        solved = [x for x in L if x.get('skipped','false') != 'true' and x.get('stop_reason','') in ('', None)]
        nf = [int(x['n_free_y']) for x in solved]
        cnt = collections.Counter(x['type'] for x in L)
        print(inst, m[-2:] if m.endswith('v2') else 'v1', 'PG', round(100*float(r['primal_gap']),2), 'inc', r['incumbent'],
              'last impr it', last_t, 'at', None if last_s is None else round(last_s,1), 's',
              'gurobi calls', r['iterations'], 'skipped', r.get('n_skipped') or '0', 'stop', r.get('stop_reason') or '-',
              'restarts', sum(x['restart']=='true' for x in L), 'types', dict(cnt),
              'nfree min/med/max', min(nf), st.median(nf), max(nf), 'TL share', r['share_time_limit'][:5], 'feasible', r['feasible'])
EOF
````

<details><summary>Tool-Ausgabe</summary>

````
ft10   PolicyC_Dynamic_v2Inc=  965  PG=3.76 %  It=99  TL-Anteil=0.0  sub(med)=0.009 s  ✓
la21   PolicyC_Dynamic_v2Inc= 1069  PG=2.2 %  It=284  TL-Anteil=0.028  sub(med)=0.016 s  ✓
ta01   PolicyC_Dynamic_v2Inc= 1260  PG=2.36 %  It=1905  TL-Anteil=0.0  sub(med)=0.013 s  ✓
swv12  PolicyC_Dynamic_v2Inc= 4191  PG=39.56 %  It=168  TL-Anteil=0.274  sub(med)=0.08 s  ✓
anytime.png
comparison.csv
median_sub_time.png
policyC_log.csv
runs.csv
traces.csv
ft10 v1 PG 3.87 inc 966 last impr it 53 at 1.1 s gurobi calls 12112 skipped 0 stop - restarts 1207 types {'CB': 6048, 'TW': 6062, 'MA': 2} nfree min/med/max 107 222.0 281 TL share 0.0 feasible true
ft10 v2 PG 3.76 inc 965 last impr it 24 at 1.2 s gurobi calls 99 skipped 1045 stop exhausted restarts 94 types {'CB': 573, 'TW': 1, 'MA': 571} nfree min/med/max 204 270 337 TL share 0.0 feasible true
la21 v1 PG 4.78 inc 1096 last impr it 34 at 5.6 s gurobi calls 3164 skipped 0 stop - restarts 312 types {'CB': 1573, 'TW': 1589, 'MA': 2} nfree min/med/max 105 386.0 649 TL share 0.000 feasible true
la21 v2 PG 2.2 inc 1069 last impr it 33 at 3.3 s gurobi calls 284 skipped 1170 stop exhausted restarts 118 types {'CB': 527, 'TW': 498, 'MA': 430} nfree min/med/max 200 560.0 787 TL share 0.028 feasible true
ta01 v1 PG 3.17 inc 1270 last impr it 472 at 6.2 s gurobi calls 5109 skipped 0 stop - restarts 500 types {'CB': 2553, 'TW': 2542, 'MA': 14} nfree min/med/max 105 393 712 TL share 0.0 feasible true
ta01 v2 PG 2.36 inc 1260 last impr it 94 at 3.0 s gurobi calls 1905 skipped 6035 stop exhausted restarts 658 types {'CB': 2839, 'TW': 2555, 'MA': 2547} nfree min/med/max 200 564 800 TL share 0.0 feasible true
swv12 v1 PG 40.56 inc 4221 last impr it 128 at 32.6 s gurobi calls 308 skipped 0 stop - restarts 26 types {'CB': 157, 'TW': 149, 'MA': 2} nfree min/med/max 190 436.0 772 TL share 0.094 feasible true
swv12 v2 PG 39.56 inc 4191 last impr it 231 at 59.8 s gurobi calls 168 skipped 64 stop - restarts 11 types {'CB': 118, 'TW': 28, 'MA': 86} nfree min/med/max 235 588.0 798 TL share 0.273 feasible true
````

</details>

I'll also check when each v2 run stopped:

**Tool: Bash** (Show v2 runtimes and trace end)
````sh
cd "/Users/larshansmeier/Repos/OR Lab B" && python3 -c "
import csv
for r in csv.DictReader(open('results/benchmark_policyC_v2/runs.csv')):
    if r['method']=='PolicyC_Dynamic_v2': print(r['instance'], 'runtime', round(float(r['runtime']),1), 's')
"; tail -c 300 results/benchmark_policyC_v2/traces.csv
````

<details><summary>Tool-Ausgabe</summary>

````
ft10 runtime 3.0 s
la21 runtime 27.1 s
ta01 runtime 29.6 s
swv12 runtime 60.0 s
0679,4237
swv12,PolicyC_Dynamic_v2,20.993158102035522,4235
swv12,PolicyC_Dynamic_v2,21.061577081680298,4233
swv12,PolicyC_Dynamic_v2,58.33598017692566,4222
swv12,PolicyC_Dynamic_v2,59.72258114814758,4211
swv12,PolicyC_Dynamic_v2,59.81713008880615,4191
swv12,PolicyC_Dynamic_v2,60.00114703178406,4191
````

</details>

Policy C v2 beats v1 on all four instances, but on three of them it stops searching long before the 60 s limit. All solutions passed the feasibility checker, and all 1526 tests pass.

**Final primal gap after 60 s**

| Instance | Gurobi | Random | Window | Policy B v2 | C v1 | **C v2** |
|---|---|---|---|---|---|---|
| ft10 | **0.00 %** | 3.98 % | 0.86 % | 0.65 % | 3.87 % | 3.76 % (965) |
| la21 | 1.53 % | 1.72 % | 1.15 % | **0.67 %** | 4.78 % | 2.20 % (1069) |
| ta01 | **1.14 %** | 5.52 % | 1.38 % | 1.79 % | 3.17 % | 2.36 % (1260) |
| swv12 | 41.82 % | 32.20 % | 35.46 % | **31.14 %** | 40.56 % | 39.56 % (4191) |

Policy B v2 is from its earlier run, for context.

**C v1 vs. C v2 per instance**

| | ft10 v1 / v2 | la21 v1 / v2 | ta01 v1 / v2 | swv12 v1 / v2 |
|---|---|---|---|---|
| Last improvement | it. 53, 1.1 s / it. 24, 1.2 s | it. 34, 5.6 s / it. 33, 3.3 s | it. 472, 6.2 s / it. 94, 3.0 s | it. 128, 32.6 s / it. 231, 59.8 s |
| Gurobi calls | 12,112 / 99 | 3,164 / 284 | 5,109 / 1,905 | 308 / 168 |
| Skipped iterations (share of all iterations) | – / 1,045 (91 %) | – / 1,170 (80 %) | – / 6,035 (76 %) | – / 64 (28 %) |
| Search ended | 60 s / **exhausted after 3.0 s** | 60 s / **exhausted after 27.1 s** | 60 s / **exhausted after 29.6 s** | 60 s / 60 s |
| Restarts | 1207 / 94 | 312 / 118 | 500 / 658 | 26 / 11 |
| Iterations CB / TW / MA | 6048/6062/2 / 573/**1**/571 | 1573/1589/2 / 527/498/430 | 2553/2542/14 / 2839/2555/2547 | 157/149/2 / 118/28/86 |
| n_free_y min / median / max (solved) | 107/222/281 / 204/270/337 | 105/386/649 / 200/560/787 | 105/393/712 / 200/564/800 | 190/436/772 / 235/588/798 |

**What the four changes achieved**
- **Change 1 (size in free y):** works. Every solved subproblem has free y within [y_min, y_max], and the maximum is reached (337 on ft10, 787–800 on the others).
- **Change 4 (least-recently-used tie-break):** MA is now selected regularly.
- **Changes 2 and 3 (duplicate skipping, restart at max size):** they cause the early stop. After the last improvement, the state (type, cursor, y_target) runs through a short cycle, so the same sets keep coming back. They are all skipped until the safety guard ends the search after 1000 skips in a row. The incumbent is kept and the trace is drawn to 60 s, as specified.
- **TW is starved on ft10:** it was used only once outside warm-up. Its score stays 0 after warm-up, so the switch only alternates between CB and MA, which have scores above 0. The tie-break only applies when scores are equal.
- **On swv12, the time limit now matters more:** 27 % of subproblems hit the limit, compared with 9 % in v1, because the larger sets make the subproblems harder.

To use the rest of the time limit, the policy would need a way out of these cycles instead of stopping. Two options:
- Advance the cursors further when a set is skipped (e.g. +1 per skip, regardless of type).
- When exhausted, restart with a different TW start position.

I haven't implemented either, since the spec defines the stop.

**Checks**
1. **Free y range:** an assertion enforces y_min ≤ free y ≤ y_max for every solved set; never violated.
2. **No duplicate solves:** an assertion prevents solving a set already in `solved_sets`. An independent check found 0 sets solved twice for the same incumbent. Skip shares are in the table.
3. **Scores and restarts:** scores are never reset, and restarts happen only after F failures at y_max (both checked over whole runs and in the tests).
4. **Determinism:** two ft10 runs made identical (type, y_target, released set) decisions over all 1145 iterations.
5. **Feasibility:** every incumbent the policy saw, and every final solution, passed `check_schedule`.
6. **ft10 range:** `n_free_y` of solved sets is 204 / 270 / 337 (min / median / max), with y_max = 337. On ft10, MA was used regularly, but TW was not (see above).
7. **Other policies unchanged:**
   - `score_based.jl` and `dynamic.jl` are byte-identical to before.
   - All four Policy B variants produce exactly the same release sets as the saved version.
   - Policy A, Policy B and C v1 report `n_skipped = 0`.

**One deviation from the spec, then corrected:** at first I cleared `solved_sets` on every accepted incumbent change, including moves with equal makespan. That let the search move back and forth between equivalent schedules and solve 124 sets twice. Now `solved_sets` is cleared only on improvement, as specified.

**Files**
- **`src/dynamic_v2.jl` (new):**
  - `PolicyCv2State` holds the per-run state; `policyC_v2_selector` creates it.
  - `policyC2_cb_order`, `policyC2_tw_order` and `policyC2_ma_order` build each type's ordered operation list.
  - `policyC2_fill` adds operations until free y ≥ y_target and skips operations that would exceed y_max.
  - `_policyC2_switch` implements the least-recently-used tie-break.
  - `policyC_v2_log` joins the policy log with the loop's iteration log.
  - It reuses `policyC_blocks` and the constants α, F, warm-up and priority from v1.
- **`src/matheuristic.jl`:**
  - A selector may now return `SKIP_ITERATION` (no Gurobi call) or `STOP_SEARCH` (end the search; the trace is drawn to the time limit).
  - The result has `stop_reason`.
  - `fao_diagnostics` counts only real Gurobi calls and adds `n_skipped`.
- **`src/structure_based.jl`:** `_pairs_of(inst)` is extracted as a helper, unchanged in behaviour.
- **`src/JSSPLab.jl`:** include line and exports.
- **`scripts/benchmark_window.jl`:** registers `PolicyC_Dynamic_v2`; `runs.csv` gets `n_skipped` and `stop_reason`; policy logs are written with `cols = :union`, so v1 and v2 share `policyC_log.csv`.
- **`test/runtests.jl`:** Policy C v2 tests.

**Where the fill logic lives**
- Free y are counted with `_pairs_of` / `_n_free_y` from `src/structure_based.jl`.
- Policy B's `_fill` (`_release_set`) stays there unchanged.
- C v2 uses its own `policyC2_fill`. Policy B's rule stops at the first operation that would overshoot, which could leave a set below y_min. C v2 therefore uses Policy A's rule: skip that operation and continue.

**Command**
```bash
julia --project=. scripts/benchmark_window.jl --methods=PolicyC_Dynamic_v2 --out=benchmark_policyC_v2 --reuse=benchmark_policyC_v1
```
From Julia: `random_fao(inst; select_free = policyC_v2_selector())`.

Results are in `results/benchmark_policyC_v2/`: `runs.csv`, `traces.csv`, `comparison.csv`, `anytime.png`, `median_sub_time.png` and `policyC_log.csv` (v2 rows; v1's log remains in `benchmark_policyC_v1`). `comparison.csv` and the anytime plot also include C v1, Gurobi, random and window. `results/benchmark_policyC_v1/` was not changed.

Each method was run once with seed 42, so small differences are not meaningful.

## Prompt 4 (2026-11-23 14:16 UTC)

````text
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

### Agent

Step 0 first: what the loop accepts and what the selector sees.

**Tool: Bash** (Back up src, inspect acceptance rule and v2 helpers)
````sh
cd "/Users/larshansmeier/Repos/OR Lab B" && SP=/private/tmp/claude-501/-Users-larshansmeier-Repos-OR-Lab-B/c95e0280-db5e-4c2e-8f4e-1aab41d4fc08/scratchpad && rm -rf $SP/src_before_C3 && cp -R src $SP/src_before_C3 && cp scripts/benchmark_window.jl $SP/benchmark_before_C3.jl && grep -n "accept_equal\|cand_y != cur_y\|cur, cur_ms, accepted\|select_free(inst, cur" src/matheuristic.jl; grep -n "accept_equal" scripts/benchmark_window.jl || echo "benchmark: accept_equal not passed -> default"; grep -n "^function\|^const\|^mutable\|^policyC\|^_rotate" src/dynamic_v2.jl
````

<details><summary>Tool-Ausgabe</summary>

````
20:# accept_equal = true and changed machine sequences) becomes the new current
98:               n_free_max = 800, seed = 42, threads = 4, accept_equal = true,
120:                    accept_equal::Bool = true, select_free = random_free,
161:        sel = select_free(inst, cur, history, rng, n)
228:            if sub_ms < cur_ms || (accept_equal && sub_ms == cur_ms && cand_y != cur_y)
231:                    cur, cur_ms, accepted = cand, sub_ms, true
270:                       threads = threads, accept_equal = accept_equal, ub = ub,
benchmark: accept_equal not passed -> default
32:const POLICY_C2_MAX_SKIPS = 1000          # consecutive skips before STOP_SEARCH
41:mutable struct PolicyCv2State
67:policyC_v2_selector(; n_free_min::Int = 200, n_free_max::Int = 800) =
70:_rotate(v, i) = isempty(v) ? v : vcat(v[mod1(i, length(v)):end], v[1:mod1(i, length(v))-1])
74:function policyC2_cb_order(inst::JSSPInstance, S::Matrix{Int}, F::StructuralFeatures, cursor::Int)
99:policyC2_tw_order(inst::JSSPInstance, S::Matrix{Int}, cursor::Int) =
104:function policyC2_ma_order(inst::JSSPInstance, S::Matrix{Int}, cursor::Int)
117:function policyC2_fill(order::Vector{Op}, pairs_of, y_target::Int, y_max::Int)
131:function _policyC2_switch(tau::Symbol, scores, last_used)
138:function (st::PolicyCv2State)(inst::JSSPInstance, incumbent::Schedule, history, rng,
238:function policyC_v2_log(st::PolicyCv2State, iterations)
````

</details>

**Tool: Write** `/Users/larshansmeier/Repos/OR Lab B/src/dynamic_v3.jl` (199 Zeilen)

<details><summary>Tool-Ausgabe</summary>

````
File created successfully at: /Users/larshansmeier/Repos/OR Lab B/src/dynamic_v3.jl (file state is current in your context — no need to Read it back)
````

</details>

**Tool: Edit** `/Users/larshansmeier/Repos/OR Lab B/src/dynamic_v3.jl`
````diff
- "Policy C v3 log joined with the loop's iteration log (as `policyC_v2_log`)."
- function policyC_v3_log(st::PolicyCv3State, iterations)
-     it = Dict(r.iteration => r for r in iterations)
-     return map(st.log) do row
-         r = get(it, row.t, nothing)
-         merge(row, (time = r === nothing ? missing : r.time,
+ """
+     policyC_v3_log(st, iterations) -> Vector of NamedTuples
+ 
+ Policy C v3 log joined with the loop's iteration log (as `policyC_v2_log`). `sideways`
+ refers to the iteration of the row: true if its result moved the incumbent to another
+ schedule with equal makespan (detected at the next call, hence shifted by one row).
+ """
+ function policyC_v3_log(st::PolicyCv3State, iterations)
+     it = Dict(r.iteration => r for r in iterations)
+     arrived_sideways = Dict(row.t => row.sideways for row in st.log)
+     return map(st.log) do row
+         r = get(it, row.t, nothing)
+         merge(row, (sideways = get(arrived_sideways, row.t + 1, missing),
+                     time = r === nothing ? missing : r.time,
````

**Tool: Bash** (Register Policy C v3 in module and benchmark)
````sh
cd "/Users/larshansmeier/Repos/OR Lab B" && python3 - <<'EOF'
def apply(p, rep):
    s=open(p).read()
    for a,b in rep:
        assert s.count(a)==1, (p, a[:70]); s=s.replace(a,b)
    open(p,'w').write(s)
apply('src/JSSPLab.jl',[
('include("dynamic_v2.jl")       # Policy C v2: revised control (policyC_v2_selector)\n',
 'include("dynamic_v2.jl")       # Policy C v2: revised control (policyC_v2_selector)\ninclude("dynamic_v3.jl")       # Policy C v3 (final): per-schedule duplicates (policyC_v3_selector)\n'),
("policyC_v2_selector, policyC_v2_log,", "policyC_v2_selector, policyC_v2_log,\n       policyC_v3_selector, policyC_v3_log, schedule_fingerprint,"),
])
apply('scripts/benchmark_window.jl',[
('''"PolicyC_Dynamic", "PolicyC_Dynamic_v2"]
const FAO_METHODS''', '''"PolicyC_Dynamic", "PolicyC_Dynamic_v2",
                 "PolicyC_Dynamic_v3"]
const FAO_METHODS'''),
('''                     "PolicyC_Dynamic", "PolicyC_Dynamic_v2"]''', '''                     "PolicyC_Dynamic", "PolicyC_Dynamic_v2", "PolicyC_Dynamic_v3"]'''),
('''                   "PolicyC_Dynamic_v2" => (:magenta, :solid))''', '''                   "PolicyC_Dynamic_v2" => (:magenta, :solid),
                   "PolicyC_Dynamic_v3" => (:darkgreen, :solid))'''),
('''    if method == "PolicyC_Dynamic_v2"                           # fresh Policy C v2 state per run''',
 '''    if method == "PolicyC_Dynamic_v3"                           # fresh Policy C v3 state per run
        st = policyC_v3_selector(; n_free_min, n_free_max)
        res = random_fao(inst; time_limit = time_limit, n_free_min = n_free_min,
                         n_free_max = n_free_max, ub = ub, wall_start = t0, select_free = st)
        return merge(res, (policy_log = policyC_v3_log(st, res.iterations), log_name = "policyC_log.csv",
                           n_schedules = length(st.schedule_ids), n_sideways = st.n_sideways))
    end
    if method == "PolicyC_Dynamic_v2"                           # fresh Policy C v2 state per run'''),
('''                     stop_reason = d === nothing ? missing : res.stop_reason);''',
 '''                     stop_reason = d === nothing ? missing : res.stop_reason,
                     n_schedules = get(res, :n_schedules, missing),
                     n_sideways = get(res, :n_sideways, missing));'''),
])
print("ok")
EOF
````

<details><summary>Tool-Ausgabe</summary>

````
The file /Users/larshansmeier/Repos/OR Lab B/src/dynamic_v3.jl has been updated successfully. (file state is current in your context — no need to Read it back)
````

</details>

<details><summary>Tool-Ausgabe</summary>

````
ok
````

</details>

**Tool: Bash** (Verify unchanged files and run v3 checks on ft10)
````sh
cd "/Users/larshansmeier/Repos/OR Lab B" && SP=/private/tmp/claude-501/-Users-larshansmeier-Repos-OR-Lab-B/c95e0280-db5e-4c2e-8f4e-1aab41d4fc08/scratchpad && for f in $(ls $SP/src_before_C3); do cmp -s src/$f $SP/src_before_C3/$f && echo "$f unchanged" || echo "$f CHANGED"; done; caffeinate -i julia --project=. -e '
include("src/JSSPLab.jl"); using .JSSPLab, Statistics
function run(inst, tl)
    st = policyC_v3_selector(); feas = Ref(true); seen = Set{Any}(); dup = Ref(0)
    f = function (i, c, h, r, n)
        feas[] &= check_schedule(i, c; verbose = false)[1]
        out = st(i, c, h, r, n)
        if out !== SKIP_ITERATION && out !== STOP_SEARCH         # independent: (sequences, set) sent to Gurobi
            key = ([[o for o in seq] for seq in machine_sequences(i, c)], st.log[end].released)
            key in seen && (dup[] += 1); push!(seen, key)
        end
        out
    end
    res = random_fao(inst; time_limit = tl, select_free = f, ub = makespan(inst, initial_schedule(inst)))
    return res, policyC_v3_log(st, res.iterations), feas[], dup[], st
end
inst = load_jsplib("ft10")
run(inst, 1)
(r1, l1, f1, d1, s1), (r2, l2, _, _, _) = run(inst, 20), run(inst, 20)
m = min(length(l1), length(l2))
key(l) = [(x.type, x.y_target, x.released, x.schedule_id) for x in l[1:m]]
solved = [x for x in l1 if !x.skipped && x.stop_reason === missing]
nf = [x.n_free_y for x in solved]
post = l1[4:end]
println("ft10 (20 s): rows ", length(l1), ", Gurobi calls ", r1.diagnostics.iterations, ", skipped ", r1.diagnostics.n_skipped,
        ", stop ", r1.stop_reason, ", runtime ", round(r1.runtime, digits = 1), " s, incumbent ", r1.incumbent,
        "\n  deterministic (type, y_target, released, schedule_id) on first ", m, ": ", key(l1) == key(l2),
        "\n  duplicate (schedule, set) Gurobi calls – independent: ", d1, ", from log: ",
        length(solved) - length(unique((x.schedule_id, x.released) for x in solved)),
        "\n  incumbents feasible: ", f1, ", final feasible: ", check_schedule(inst, r1.schedule; claimed_makespan = r1.incumbent, verbose = false)[1],
        ", solved free y in [", l1[1].y_min, ",", l1[1].y_max, "]: ", all(x -> x.y_min <= x.n_free_y <= x.y_max, solved),
        " (min/median/max ", minimum(nf), "/", median(nf), "/", maximum(nf), ")",
        "\n  types after warm-up: ", Dict(t => count(x -> x.type == t, post) for t in ("CB", "TW", "MA")),
        ", improvements: ", Dict(t => count(x -> x.type == t && x.improved === true, l1) for t in ("CB", "TW", "MA")),
        "\n  switch modes: ", Dict(mo => count(x -> isequal(x.switch_mode, mo), l1) for mo in ("score", "lru", "priority")),
        ", schedules ", length(s1.schedule_ids), ", sideways ", s1.n_sideways, " (log: ", count(x -> x.sideways === true, l1), ")",
        ", restarts ", count(x -> x.restart, l1),
        "\n  last improvement t = ", maximum((x.t for x in l1 if x.improved === true); init = 0))
' 2>&1 | grep -v "^Set\|^Academic"
````

<details><summary>Tool-Ausgabe</summary>

````
JSSPLab.jl CHANGED
bounds.jl unchanged
checker.jl unchanged
dynamic.jl unchanged
dynamic_v2.jl unchanged
initial.jl unchanged
instance.jl unchanged
jsplib.jl unchanged
matheuristic.jl unchanged
model.jl unchanged
reference_neighborhoods.jl unchanged
schedule.jl unchanged
score_based.jl unchanged
structure_based.jl unchanged
ft10 (20 s): rows 1370, Gurobi calls 212, skipped 1157, stop exhausted, runtime 5.2 s, incumbent 965
  deterministic (type, y_target, released, schedule_id) on first 1370: true
  duplicate (schedule, set) Gurobi calls – independent: 0, from log: 0
  incumbents feasible: true, final feasible: true, solved free y in [200,337]: true (min/median/max 200/284.0/337)
  types after warm-up: Dict("MA" => 460, "TW" => 440, "CB" => 467), improvements: Dict("MA" => 4, "TW" => 0, "CB" => 8)
  switch modes: Dict("lru" => 658, "score" => 17, "priority" => 0), schedules 16, sideways 4 (log: 4), restarts 112
  last improvement t = 24
````

</details>

**Tool: Edit** `/Users/larshansmeier/Repos/OR Lab B/test/runtests.jl`
````diff
-     @testset "Lower bounds" begin
+     @testset "Policy C v3" begin
+         # Change A: switch by score only above ε = 1e-4, else least recently used, else priority
+         lu = Dict(:CB => 9, :TW => 5, :MA => 3)
+         sw(s, l = lu) = JSSPLab._policyC3_switch(:CB, Dict(:CB => 0.0, :TW => s[1], :MA => s[2]), l)
+         @test sw((3e-4, 1e-4)) == (:TW, "score")
+         @test sw((1e-5, 1e-3)) == (:MA, "score")
+         @test sw((1.26e-12, 0.0)) == (:MA, "lru")          # v2 case: tiny scores carry no information
+         @test sw((5e-5, 9e-5)) == (:MA, "lru")
+         @test sw((2e-4, 2e-4)) == (:MA, "lru")             # tie above ε → LRU
+         @test sw((0.0, 0.0), Dict(:CB => 9, :TW => 3, :MA => 3)) == (:TW, "priority")
+ 
+         # Change B: fingerprint = exact machine sequences
+         ft06 = read_instance(joinpath(datadir, "ft06.txt"))
+         s6 = initial_schedule(ft06)
+         fp = schedule_fingerprint(ft06, s6)
+         @test length(fp) == ft06.m && sort(reduce(vcat, fp)) == collect(1:ft06.n * ft06.m)
+         @test fp == schedule_fingerprint(ft06, schedule_from_sequences(ft06, machine_sequences(ft06, s6)))
+ 
+         # in the loop: no (schedule, set) solved twice, deterministic, feasible, sizes
+         ft10 = load_jsplib("ft10")
+         s0 = initial_schedule(ft10)
+         runs = map(1:2) do _
+             st = policyC_v3_selector()
+             sent = Any[]
+             f = function (i, c, h, r, n)
+                 @test check_schedule(i, c; verbose = false)[1]
+                 out = st(i, c, h, r, n)
+                 out isa Vector && push!(sent, (machine_sequences(i, c), st.log[end].released))
+                 out
[… gekürzt, vollständig im Rohlog]
````

**Tool: Bash** (Run full test suite)
````sh
cd "/Users/larshansmeier/Repos/OR Lab B" && caffeinate -i julia --project=. test/runtests.jl 2>&1 | grep -v "^Set\|^Academic" | tail -3
````

<details><summary>Tool-Ausgabe</summary>

````
The file /Users/larshansmeier/Repos/OR Lab B/test/runtests.jl has been updated successfully.
````

</details>

<details><summary>Tool-Ausgabe</summary>

````
Test Summary: | Pass  Total     Time
JSSPLab       | 1833   1833  1m37.1s
````

</details>

**Tool: Bash** (Run benchmark with Policy C v3)
````sh
cd "/Users/larshansmeier/Repos/OR Lab B" && ls results | grep -c "benchmark_policyC_v3"; cut -d, -f2 results/benchmark_policyC_v2/runs.csv | sort | uniq -c; julia --project=. scripts/benchmark_window.jl --methods=PolicyC_Dynamic_v3 --out=benchmark_policyC_v3 --reuse=benchmark_policyC_v2 2>&1 | grep -v "^Set\|^Academic"
````

<details><summary>Tool-Ausgabe</summary>

````
Command running in background with ID: bh3swgv8l. Output is being written to: /private/tmp/claude-501/-Users-larshansmeier-Repos-OR-Lab-B/c95e0280-db5e-4c2e-8f4e-1aab41d4fc08/tasks/bh3swgv8l.output. You will be notified when it completes — do not poll that file or sleep while waiting. Read the file only if the user asks for progress, or if you need a line it prints before you can go on, such as a server's ready line or port.
Session cwd remains /Users/larshansmeier/Repos/OR Lab B; directory changes made by the backgrounded command do not apply to subsequent commands.
````

</details>

The Policy C v3 benchmark is running in the background on ft10, la21, ta01 and swv12 (60 s each, at most about 4 minutes). Once it's done, I'll send the full report with the v3 vs. v2 table.

*2026-11-23 14:23 – Hintergrundaufgabe gemeldet: Background command "Run benchmark with Policy C v3" completed (exit code 0)*

**Tool: Bash** (Evaluate Policy C v3 vs v2 benchmark)
````sh
cd "/Users/larshansmeier/Repos/OR Lab B" && cat /private/tmp/claude-501/-Users-larshansmeier-Repos-OR-Lab-B/c95e0280-db5e-4c2e-8f4e-1aab41d4fc08/tasks/bh3swgv8l.output | grep -vE "^\s+[│┼─]|DataFrame|Row" | head -12; ls results/benchmark_policyC_v3; python3 - <<'EOF'
import csv, collections, statistics as st
runs = {(r['instance'], r['method']): r for r in csv.DictReader(open('results/benchmark_policyC_v3/runs.csv'))}
print(sorted(set(m for _, m in runs)))
logs = {'v2': [x for x in csv.DictReader(open('results/benchmark_policyC_v2/policyC_log.csv')) if x['method']=='PolicyC_Dynamic_v2'],
        'v3': [x for x in csv.DictReader(open('results/benchmark_policyC_v3/policyC_log.csv')) if x['method']=='PolicyC_Dynamic_v3']}
for inst in ('ft10','la21','ta01','swv12'):
    for v, m in (('v2','PolicyC_Dynamic_v2'), ('v3','PolicyC_Dynamic_v3')):
        r = runs[(inst, m)]
        L = [x for x in logs[v] if x['instance']==inst]
        imp = [x for x in L if x['improved']=='true']
        last_t = max((int(x['t']) for x in imp), default='-'); last_s = max((float(x['time']) for x in imp), default=None)
        post = L[3:]
        types = {t: sum(x['type']==t for x in post) for t in ('CB','TW','MA')}
        impr = {t: sum(x['type']==t and x['improved']=='true' for x in L) for t in ('CB','TW','MA')}
        modes = collections.Counter(x.get('switch_mode') for x in L if x.get('switch_mode'))
        solved = [x for x in L if x['skipped']!='true' and not x.get('stop_reason')]
        dup = len(solved) - len(set((x.get('schedule_id'), x['released']) for x in solved)) if v=='v3' else '-'
        print(inst, v, 'PG', round(100*float(r['primal_gap']),2), 'inc', r['incumbent'], 'last', last_t, None if last_s is None else round(last_s,1),
              'calls', r['iterations'], 'skipped', r['n_skipped'], 'sched', r.get('n_schedules') or '-', 'side', r.get('n_sideways') or '-',
              'types(post-warmup)', types, 'impr', impr, 'restarts', sum(x['restart']=='true' for x in L),
              'stop', r['stop_reason'] or '-', 'runtime', round(float(r['runtime']),1), 'modes', dict(modes), 'dupsolved', dup,
              'TL', r['share_time_limit'][:5], 'feas', r['feasible'],
              'nfree', min(int(x['n_free_y']) for x in solved), max(int(x['n_free_y']) for x in solved))
EOF
````

<details><summary>Tool-Ausgabe</summary>

````
0
   4 PolicyC_Dynamic
   4 PolicyC_Dynamic_v2
   4 gurobi
   1 method
   4 random
   4 window
Benchmark: ft10, la21, ta01, swv12 × PolicyC_Dynamic_v3, 60.0 s je Lauf (≈ 4.0 min), übrige Methoden aus results/benchmark_policyC_v2/
ft10   PolicyC_Dynamic_v3Inc=  965  PG=3.76 %  It=212  TL-Anteil=0.0  sub(med)=0.007 s  ✓
la21   PolicyC_Dynamic_v3Inc= 1069  PG=2.2 %  It=528  TL-Anteil=0.021  sub(med)=0.014 s  ✓
ta01   PolicyC_Dynamic_v3Inc= 1260  PG=2.36 %  It=2251  TL-Anteil=0.0  sub(med)=0.012 s  ✓
swv12  PolicyC_Dynamic_v3Inc= 4045  PG=34.7 %  It=231  TL-Anteil=0.16  sub(med)=0.076 s  ✓
anytime.png
comparison.csv
median_sub_time.png
policyC_log.csv
runs.csv
traces.csv
['PolicyC_Dynamic', 'PolicyC_Dynamic_v2', 'PolicyC_Dynamic_v3', 'gurobi', 'random', 'window']
ft10 v2 PG 3.76 inc 965 last 24 1.2 calls 99 skipped 1045 sched - side - types(post-warmup) {'CB': 572, 'TW': 0, 'MA': 570} impr {'CB': 8, 'TW': 0, 'MA': 4} restarts 94 stop exhausted runtime 3.0 modes {} dupsolved - TL 0.0 feas true nfree 204 337
ft10 v3 PG 3.76 inc 965 last 24 1.2 calls 212 skipped 1157 sched 16 side 4 types(post-warmup) {'CB': 467, 'TW': 440, 'MA': 460} impr {'CB': 8, 'TW': 0, 'MA': 4} restarts 112 stop exhausted runtime 5.1 modes {'score': 17, 'lru': 658} dupsolved 0 TL 0.0 feas true nfree 200 337
la21 v2 PG 2.2 inc 1069 last 33 3.3 calls 284 skipped 1170 sched - side - types(post-warmup) {'CB': 526, 'TW': 497, 'MA': 429} impr {'CB': 11, 'TW': 4, 'MA': 0} restarts 118 stop exhausted runtime 27.1 modes {} dupsolved - TL 0.028 feas true nfree 200 787
la21 v3 PG 2.2 inc 1069 last 33 3.3 calls 528 skipped 1564 sched 20 side 4 types(post-warmup) {'CB': 708, 'TW': 699, 'MA': 683} impr {'CB': 11, 'TW': 4, 'MA': 0} restarts 171 stop exhausted runtime 40.8 modes {'score': 14, 'lru': 1022} dupsolved 0 TL 0.020 feas true nfree 200 787
ta01 v2 PG 2.36 inc 1260 last 94 3.0 calls 1905 skipped 6035 sched - side - types(post-warmup) {'CB': 2838, 'TW': 2554, 'MA': 2546} impr {'CB': 28, 'TW': 4, 'MA': 2} restarts 658 stop exhausted runtime 29.6 modes {} dupsolved - TL 0.0 feas true nfree 200 800
ta01 v3 PG 2.36 inc 1260 last 141 3.4 calls 2251 skipped 2830 sched 70 side 54 types(post-warmup) {'CB': 1713, 'TW': 1694, 'MA': 1672} impr {'CB': 24, 'TW': 8, 'MA': 2} restarts 420 stop exhausted runtime 34.2 modes {'score': 26, 'lru': 2494} dupsolved 0 TL 0.0 feas true nfree 200 800
[… gekürzt, vollständig im Rohlog]
````

</details>

Policy C v3 is done and benchmarked. It is clearly better than v2 only on swv12; on ft10, la21 and ta01 it ends at exactly the same makespan, and on all three it still stops searching well before 60 s. All solutions passed the feasibility checker, and all 1833 tests pass.

**Acceptance rule (section 0).** The loop in `random_fao` (`src/matheuristic.jl`, line 228) accepts a solution if `sub_ms < cur_ms || (accept_equal && sub_ms == cur_ms && cand_y != cur_y)`. `accept_equal` defaults to `true`, and the benchmark doesn't change it. So equal-makespan schedules with different machine sequences are accepted (sideways moves); `improved` is set only for a strictly smaller makespan. The selector receives the current schedule as `incumbent`. So Change B really has an effect here: it is not equivalent to v2's rule.

**Final primal gap after 60 s:**

| Instance | Gurobi | Random | Window | C v1 | C v2 | **C v3** |
|---|---|---|---|---|---|---|
| ft10 | **0.00 %** | 3.98 % | 0.86 % | 3.87 % | 3.76 % | 3.76 % (965) |
| la21 | 1.53 % | 1.72 % | **1.15 %** | 4.78 % | 2.20 % | 2.20 % (1069) |
| ta01 | **1.14 %** | 5.52 % | 1.38 % | 3.17 % | 2.36 % | 2.36 % (1260) |
| swv12 | 41.82 % | **32.20 %** | 35.46 % | 40.56 % | 39.56 % | 34.70 % (4045) |

**v2 vs. v3 per instance:**

| | ft10 v2 / v3 | la21 v2 / v3 | ta01 v2 / v3 | swv12 v2 / v3 |
|---|---|---|---|---|
| Last improvement | it. 24, 1.2 s / same | it. 33, 3.3 s / same | it. 94, 3.0 s / it. 141, 3.4 s | it. 231, 59.8 s / it. 199, 57.1 s |
| Gurobi calls | 99 / 212 | 284 / 528 | 1905 / 2251 | 168 / 231 |
| Skipped | 1045 / 1157 | 1170 / 1564 | 6035 / 2830 | 64 / 4 |
| Distinct schedules / sideways moves (v3 only) | 16 / 4 | 20 / 4 | 70 / 54 | 47 / 7 |
| Iterations CB/TW/MA after warm-up | 572/**0**/570 / 467/440/460 | 526/497/429 / 708/699/683 | 2838/2554/2546 / 1713/1694/1672 | 117/27/85 / 107/70/55 |
| Improvements CB/TW/MA | 8/0/4 / 8/0/4 | 11/4/0 / 11/4/0 | 28/4/2 / 24/8/2 | 12/1/1 / 31/7/1 |
| Type switches by score / LRU / priority (v3) | 17 / 658 / 0 | 14 / 1022 / 0 | 26 / 2494 / 0 | 28 / 62 / 0 |
| Restarts | 94 / 112 | 118 / 171 | 658 / 420 | 11 / 10 |
| End of search | exhausted 3.0 s / exhausted 5.1 s | exhausted 27.1 s / exhausted 40.8 s | exhausted 29.6 s / exhausted 34.2 s | 60 s / 60 s |

**Checks**
1. **No (schedule, set) pair solved twice:** enforced by an assertion. Two independent checks agree, with 0 duplicates in every run:
   - the test harness records every pair actually sent to Gurobi;
   - the log is checked by `(schedule_id, released)`.
2. **Free y range:** an assertion enforces y_min ≤ free y ≤ y_max for every solved set; never violated (ft10: 200…337, the others up to 787–800).
3. **TW on ft10:** TW is now selected regularly (440 iterations after warm-up, compared with 0 in v2). It still produced no improvement there.
4. **Determinism:** two ft10 runs made identical (type, y_target, released set, schedule_id) decisions over all 1370 iterations.
5. **Feasibility:** every incumbent the policy saw, and every final solution, passed `check_schedule`.
6. **Other policies unchanged:**
   - `dynamic.jl`, `dynamic_v2.jl` and all other `src` files except `JSSPLab.jl` (include and exports) are byte-identical to before this task. So A, B, C v1 and C v2 make exactly the same decisions.
   - The full suite passes, including new tests for Change A (all three switch modes, including v2's 1.26·10⁻¹² case) and Change B (fingerprint, no duplicates, sideways counting, TW after warm-up).

**Remaining weaknesses (findings, not fixed, as agreed)**
- **The search still stops early on three instances:** ft10 after 5.1 s, la21 after 40.8 s, ta01 after 34.2 s. Sideways moves do happen, but rarely (4 on ft10 and la21). So few new schedules appear, and every (schedule, set) pair is eventually used up.
- **Change A in practice:** after the first improvements, most switches use least-recently-used order (between 69 % of switches on swv12 and 99 % on ta01). The scores fall below ε quickly, so in effect the policy rotates through the three types.
- **Same final result as v2 on ft10, la21 and ta01:** the extra sets mostly come after the last improvement. Only on swv12, which never stopped early, did v3's better use of TW and the sideways moves pay off: 34.70 % vs. 39.56 %.
- **Behind Policy B v2 on all four instances:** B v2 reached 0.65 / 0.67 / 1.79 / 31.14 %.
- **Harder subproblems on swv12:** 16 % hit the 1-s time limit (v2: 27 %).

**Files**
- **`src/dynamic_v3.jl` (new):**
  - `PolicyCv3State` holds the per-run state; `policyC_v3_selector` creates it.
  - `schedule_fingerprint` gives the exact machine sequences as operation IDs.
  - `_policyC3_switch` implements Change A, with ε = 1e-4.
  - `policyC_v3_log` joins the policy log with the loop's iteration log.
  - It reuses `policyC2_*_order`, `policyC2_fill`, `policyC_blocks`, `_pairs_of` and the constants from v1 and v2.
- **`src/JSSPLab.jl`:** include line and exports.
- **`scripts/benchmark_window.jl`:** registers `PolicyC_Dynamic_v3`; `runs.csv` gets `n_schedules` and `n_sideways`.
- **`test/runtests.jl`:** Policy C v3 tests.
- The policy log has the new columns `schedule_id`, `sideways` (shifted to the iteration whose result moved sideways) and `switch_mode`.

**Command**
```bash
julia --project=. scripts/benchmark_window.jl --methods=PolicyC_Dynamic_v3 --out=benchmark_policyC_v3 --reuse=benchmark_policyC_v2
```
From Julia: `random_fao(inst; select_free = policyC_v3_selector())`.

Results are in `results/benchmark_policyC_v3/`: `runs.csv`, `traces.csv`, `comparison.csv`, `anytime.png`, `median_sub_time.png` and `policyC_log.csv`. The comparison and both plots include Gurobi, random, window and C v1–v3. No existing results folder was changed. Each method was run once with seed 42, so small differences are not meaningful.

