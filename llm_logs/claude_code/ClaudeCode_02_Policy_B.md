# Claude-Code-Log: Policy B (structural neighborhoods): Implementierung und Varianten v1–v3

- **Tool:** Claude Code (VS Code), Modell `claude-opus-5-5`
- **Zeitraum (UTC):** 2026-11-23 10:44 bis 2026-11-23 13:14
- **Rohlog:** `c95e0280…jsonl`
- **Hinweis:** Automatisch aus dem Rohlog erzeugte Lesefassung. Nutzer-Prompts und Antworten des Agents sind vollständig; Tool-Aufrufe sind kurz dargestellt, Tool-Ausgaben gekürzt. Nicht enthalten: interne Denkschritte (im Rohlog leer), Editor-Hinweise, Systemnachrichten. Maßgeblich ist das Rohlog.

---

## Prompt 1 (2026-11-23 10:44 UTC)

````text
# Task: Implement "Policy B — Structural neighborhoods" for the JSSP fix-and-optimize matheuristic

## Context
This repo already contains a Julia/JuMP/Gurobi project for the Job Shop Scheduling Problem (JSSP), including:
- an exact JSSP model,
- a fix-and-optimize matheuristic loop,
- a release-budget mechanism (shared range for all policies),
- at least one existing neighborhood policy (e.g. random fix-and-optimize and/or Policy A),
- a feasibility checker / validator,
- a benchmarking pipeline.

Your job is to add **Policy B** as a new neighborhood-selection policy in a new file `src/structure_based.jl`, reusing existing infrastructure wherever possible, and register it in the benchmark.

## Step 0 — Explore before writing code (mandatory)
Before implementing anything, read the codebase and identify:
1. How instances, incumbents/schedules, start times, machine sequences, and job routes are represented (structs, field names, indexing of operations).
2. How the fix-and-optimize loop calls a policy: the exact function signature a policy must have, what it receives (incumbent, iteration counter, history, budget, RNG, …) and what it must return (vector of released operation IDs? set of released disjunctive pairs?).
3. How the release budget is defined and passed (constant, config, range `[k_min, k_max]`, function). **Do not define a new budget.** Use the existing one.
4. How the subproblem fixes/frees variables (which decisions are fixed for non-released operations). **Do not change this logic.** Policy B only chooses the released set.
5. How existing policies are registered and selected in the benchmark (dispatch on a symbol/string, a Dict of policies, a type hierarchy, CLI args, config file…).
6. Any existing helpers for: left-shifting / computing earliest start times from machine sequences, makespan, critical path, the disjunctive graph. Reuse them if they exist.

Briefly summarize what you found (file names + function names) before you start coding. Follow the existing code style, naming conventions and module structure.

## Step 1 — Create `src/structure_based.jl`
Implement Policy B with the **same interface as the existing policies**. It must be fully deterministic (no randomness; ties always broken by the lowest index) so runs are reproducible.

### 1.1 Release size
- Let `k` be the release size obtained from the existing release-budget mechanism. Use a fixed value within the shared range, the same way the other policies choose it (if the existing code uses the midpoint or a fixed config value, do the same).
- The policy must always return **exactly k** distinct operations (or fewer only if the instance has fewer than k operations).

### 1.2 Features computed from the incumbent (each iteration)
1. Left-shift the incumbent: recompute earliest start times `r_o` from the incumbent's job routes and machine sequences (reuse the existing helper if available).
2. Tails `q_o`: longest path from the end of `o` to the sink, computed in reverse topological order of the disjunctive graph induced by the incumbent:
   `q_o = max over successors s ∈ {job successor, machine successor} of (p_s + q_s)`, with `q_o = 0` if `o` has no successor.
3. `C_max = max_o (r_o + p_o)`.
4. Slack: `slack_o = C_max − (r_o + p_o + q_o)`. Operation `o` is **critical** iff `slack_o == 0` (use integer arithmetic if processing times are integers, otherwise a tolerance of `1e-6`).
5. Critical blocks: maximal sequences of **consecutive** critical operations on the same machine (consecutive in the machine sequence). Keep only blocks with **≥ 2** operations.

Put this in a function like `compute_structural_features(instance, incumbent)` returning a small struct (`r`, `q`, `slack`, `is_critical`, `blocks`, `Cmax`, machine sequences, job routes).

### 1.3 Four neighborhood types
The types are used in a fixed round-robin order indexed by the iteration counter: `:CB → :M → :J → :TW → :CB → …` (type index = `mod(iter, 4) + 1`).

For each type, compute a score per candidate, sort candidates by score descending (ties: lowest index), and build the released set:

**CB — critical block**
- Candidate: each critical block `b`.
- Score: `Σ_{o∈b} p_o`.
- Released set: all operations of `b`, then expand along the same machine sequence alternately: one before the block, one after, two before, two after, … until `k` operations or the machine sequence is exhausted.

**M — machine**
- Candidate: each machine `m`.
- Score: `Σ_{o on m, critical} p_o + 0.01 · Σ_{o on m} p_o`.
- Released set: among all windows of `k` consecutive operations in `m`'s sequence, take the one with minimal total slack (ties: earliest window). If `m` has ≤ k operations, release all of them and continue with the next-ranked machine (applying the same window rule to the remaining capacity).

**J — job**
- Candidate: each job `j`.
- Score: waiting time `W_j = C_j − r_{first op of j} − Σ_{o∈j} p_o`, where `C_j` is the completion time of `j`'s last operation.
- Released set: all operations of the top-ranked job, then the next-ranked job, etc. The last job is truncated to its **latest** operations so that exactly `k` are released.

**TW — time window**
- Sort all operations by `r_o` (ties: lowest operation index).
- Candidate: each window of `k` consecutive operations in that sorted list.
- Score: `Σ_{o∈window, critical} p_o`.
- Released set: the operations in that window.

### 1.4 Fill / trim to exactly k
After a type's rule:
- If fewer than `k`: add operations not yet in the set by ascending `slack_o` (ties: lowest index).
- If more than `k`: keep the `k` with the smallest `slack_o` (ties: lowest index).
Return the released set **sorted** (canonical form, needed for tabu).

### 1.5 Tabu list (deterministic diversification)
- Maintain a tabu list of released sets (sorted ID vectors, or their hashes) that produced **no improvement** since the last improvement.
- When selecting: iterate over the ranked candidates of the current type; return the first released set not in the tabu list.
- If all candidates of the current type are tabu, try the next type in round-robin order (at most 4 types).
- If everything is tabu, fallback: the `k` operations with smallest slack.
- Update rule after each subproblem solve: if the incumbent improved → empty the tabu list; else → push the released set.
- Store the tabu state in whatever state/history object the loop already passes to policies. If none exists, create a minimal mutable `StructuralPolicyState` inside `structure_based.jl` and plug it in with minimal changes to the loop, without breaking the other policies.

### 1.6 Logging
Per iteration, record (using the existing logging/history mechanism if there is one): neighborhood type used, chosen candidate (block/machine/job/window id), `|R|`, number of critical ops in `R`, whether it improved. This is needed to analyze the policy later.

## Step 2 — Integrate into the project
- `include("structure_based.jl")` wherever the other policies are included, and export what is needed.
- Register the policy under a clear name (e.g. `:policy_B` / `"structure_based"`) in the same place and in the same way as the existing policies.
- Make sure it runs under the **identical controlled conditions** as all other methods: same initial solution, same instances, same time limits, same Gurobi configuration, same release-budget range. Do not change any of these.
- Every solution produced must pass the existing independent feasibility checker.

## Step 3 — Integrate into benchmarking
- Add Policy B to the benchmark method list so it runs next to: full Gurobi model, random fix-and-optimize, Policy A (and Policy C if present).
- Make sure its anytime trace (objective over runtime) is recorded in the same format as the other methods, so the existing plots/tables include it automatically.
- No LLM calls are allowed at runtime; the policy is pure Julia.

## Step 4 — Test
1. Unit-level checks on a tiny instance (e.g. ft06 or the smallest instance available):
   - slack ≥ 0 for all operations, and at least one critical path with slack 0 whose length equals `C_max`;
   - every neighborhood type returns exactly `k` distinct, valid operation IDs;
   - two calls with identical inputs return identical sets (determinism);
   - a set in the tabu list is never returned while non-tabu alternatives exist.
2. Run a short benchmark (one or two small instances, short time limit) with all methods, and confirm Policy B produces valid solutions and appears in the output files/plots.

## Constraints
- Don't modify the behavior of existing policies, the subproblem model or the validator.
- Keep changes outside `src/structure_based.jl` minimal and explain each one.
- Add docstrings explaining each score function in one or two sentences (they will be cited in the report).

## Deliverable
When done, report: files created/changed, how to run Policy B alone and in the benchmark (exact command), and the results of the tests from Step 4.
````

### Agent

I know most of the codebase from the earlier tasks, but I'll quickly confirm the helpers Policy B can reuse:

**Tool: Bash** (Look up reusable helpers and module structure)
````sh
cd "/Users/larshansmeier/Repos/OR Lab B" && grep -n "^function\|^[a-z_]*(.*) =\|^const\|^struct" src/schedule.jl src/score_based.jl src/JSSPLab.jl src/bounds.jl; grep -n "critical\|disjunct\|tail" -ri src | head; sed -n 1,30p src/JSSPLab.jl; ls "prompts" "prompts/Policy A"
````

<details><summary>Tool-Ausgabe</summary>

````
src/bounds.jl:16:function jackson_preemptive(r::Vector{Int}, p::Vector{Int}, q::Vector{Int})
src/bounds.jl:37:function one_machine_lower_bound(inst::JSSPInstance)
src/bounds.jl:51:lower_bound(inst::JSSPInstance) = max(trivial_lower_bound(inst), one_machine_lower_bound(inst))
src/score_based.jl:46:function policyA_scores(inst::JSSPInstance, incumbent::Schedule,
src/score_based.jl:76:function policyA_release(inst::JSSPInstance, incumbent::Schedule,
src/score_based.jl:91:function policyA_release_fill(inst::JSSPInstance, incumbent::Schedule,
src/score_based.jl:123:function policyA_selector(; fill_budget::Bool = false)
src/schedule.jl:17:struct Schedule
src/schedule.jl:21:completion(inst::JSSPInstance, s::Schedule, j::Int, k::Int) = s.start[j, k] + inst.ptime[j, k]
src/schedule.jl:24:makespan(inst::JSSPInstance, s::Schedule) =
src/schedule.jl:33:function machine_sequences(inst::JSSPInstance, s::Schedule)
src/schedule.jl:46:function schedule_from_sequences(inst::JSSPInstance, seqs::Vector{Vector{Tuple{Int,Int}}})
src/schedule.jl:75:function print_schedule(inst::JSSPInstance, s::Schedule)
src/JSSPLab.jl:20:export JSSPInstance, read_instance, read_standard, read_taillard, print_instance,
src/bounds.jl:8:#   tail q = sum of processing times of its job successors   (remaining work)
src/bounds.jl:10:# Jackson schedule (always process the available operation with the largest tail).
src/instance.jl:19:# 2) "taillard" (Taillard instances ta01 ...):
src/instance.jl:103:"Reads an instance in Taillard format (times matrix first, then machine matrix, 1-based)."
src/instance.jl:104:function read_taillard(path::AbstractString; name = splitext(basename(path))[1])
src/instance.jl:107:    length(lines) >= 1 + 2n || error("$path: too few lines for Taillard format")
src/instance.jl:120:Reads a JSSP instance. `format` is `:standard` or `:taillard`.
src/instance.jl:124:    format == :taillard && return read_taillard(path)
src/model.jl:2:# model.jl — Exact MIP model (Manne, disjunctive with big-M)
# =============================================================================
# JSSPLab.jl — Main module: includes all parts
[… gekürzt, vollständig im Rohlog]
````

</details>

**Tool: Write** `/Users/larshansmeier/Repos/OR Lab B/src/structure_based.jl` (310 Zeilen)

<details><summary>Tool-Ausgabe</summary>

````
File created successfully at: /Users/larshansmeier/Repos/OR Lab B/src/structure_based.jl (file state is current in your context — no need to Read it back)
````

</details>

Now the integration: include and exports in `JSSPLab.jl`, and in the benchmark the method, its plot style, the selector, and writing out the Policy B log:

**Tool: Bash** (Register Policy B in module and benchmark)
````sh
cd "/Users/larshansmeier/Repos/OR Lab B" && python3 - <<'EOF'
def apply(p, rep):
    s=open(p).read()
    for a,b in rep:
        assert s.count(a)==1, (p, a[:60]); s=s.replace(a,b)
    open(p,'w').write(s)
apply('src/JSSPLab.jl',[
('include("score_based.jl")      # Policy A: score-based release (policyA_selector)\n',
 'include("score_based.jl")      # Policy A: score-based release (policyA_selector)\ninclude("structure_based.jl")  # Policy B: structural neighbourhoods (policyB_selector)\n'),
("window_free, policyA_selector, fao_diagnostics",
 "window_free, policyA_selector, policyB_selector, policyB_log,\n       compute_structural_features, fao_diagnostics"),
])
apply('scripts/benchmark_window.jl',[
('const METHODS = ["gurobi", "random", "window", "PolicyA_ScoreBased", "PolicyA_ScoreBased_fill"]\nconst FAO_METHODS = ["random", "window", "PolicyA_ScoreBased", "PolicyA_ScoreBased_fill"]',
 'const METHODS = ["gurobi", "random", "window", "PolicyA_ScoreBased", "PolicyA_ScoreBased_fill",\n                 "PolicyB_StructureBased"]\nconst FAO_METHODS = ["random", "window", "PolicyA_ScoreBased", "PolicyA_ScoreBased_fill",\n                     "PolicyB_StructureBased"]'),
('''                   "PolicyA_ScoreBased_fill" => (:purple, :dash))''',
 '''                   "PolicyA_ScoreBased_fill" => (:purple, :dash),
                   "PolicyB_StructureBased" => (:black, :solid))'''),
('''    return random_fao(inst; time_limit = time_limit, n_free_min = n_free_min,
                      n_free_max = n_free_max, ub = ub, wall_start = t0,
                      select_free = method == "random" ? random_free :
                                    method == "window" ? window_free :
                                    policyA_selector(fill_budget = method == "PolicyA_ScoreBased_fill"))
                                    # fresh Policy A state per run''',
 '''    if method == "PolicyB_StructureBased"                       # fresh Policy B state per run
        st = policyB_selector()
        res = random_fao(inst; time_limit = time_limit, n_free_min = n_free_min,
                         n_free_max = n_free_max, ub = ub, wall_start = t0, select_free = st)
        return merge(res, (policy_log = policyB_log(st, res.iterations),))
    end
    return random_fao(inst; time_limit = time_limit, n_free_min = n_free_min,
                      n_free_max = n_free_max, ub = ub, wall_start = t0,
                      select_free = method == "random" ? random_free :
                                    method == "window" ? window_free :
                                    policyA_selector(fill_budget = method == "PolicyA_ScoreBased_fill"))
                                    # fresh Policy A state per run'''),
('''    runs, traces = DataFrame(), DataFrame()
    for name in names, method in methods''',
 '''    runs, traces, policy_log = DataFrame(), DataFrame(), DataFrame()
    for name in names, method in methods'''),
('''        for tp in res.trace
            ismissing(tp.incumbent)''',
 '''        if haskey(res, :policy_log)               # Policy B: per-iteration log
            foreach(row -> push!(policy_log, merge((instance = name, method = method), row);
                                 promote = true), res.policy_log)
            CSV.write(joinpath(OUT, "policyB_log.csv"), policy_log)
        end
        for tp in res.trace
            ismissing(tp.incumbent)'''),
('''#   median_sub_time.png median subproblem time per instance (random vs. window)''',
 '''#   median_sub_time.png median subproblem time per instance (random vs. window)
#   policyB_log.csv     Policy B only: one row per iteration (type, candidate, |R|, critical ops, improved)'''),
]
EOF
grep -n "RNG\|rng" src/structure_based.jl | head -3
````

<details><summary>Tool-Ausgabe</summary>

````
  File "<stdin>", line 12
    apply('scripts/benchmark_window.jl',[
         ^
SyntaxError: '(' was never closed
270:size). Callable with the `select_free` signature of `random_fao`; ignores `rng`.
282:function (st::StructuralPolicyState)(inst::JSSPInstance, incumbent::Schedule, history, rng,
````

</details>

The Python snippet was missing its closing bracket, so it didn't run at all and nothing was changed. Again with the fix:

**Tool: Bash** (Register Policy B in module and benchmark)
````sh
cd "/Users/larshansmeier/Repos/OR Lab B" && python3 - <<'EOF'
def apply(p, rep):
    s=open(p).read()
    for a,b in rep:
        assert s.count(a)==1, (p, a[:60]); s=s.replace(a,b)
    open(p,'w').write(s)
apply('src/JSSPLab.jl',[
('include("score_based.jl")      # Policy A: score-based release (policyA_selector)\n',
 'include("score_based.jl")      # Policy A: score-based release (policyA_selector)\ninclude("structure_based.jl")  # Policy B: structural neighbourhoods (policyB_selector)\n'),
("window_free, policyA_selector, fao_diagnostics",
 "window_free, policyA_selector, policyB_selector, policyB_log,\n       compute_structural_features, fao_diagnostics"),
])
apply('scripts/benchmark_window.jl',[
('const METHODS = ["gurobi", "random", "window", "PolicyA_ScoreBased", "PolicyA_ScoreBased_fill"]\nconst FAO_METHODS = ["random", "window", "PolicyA_ScoreBased", "PolicyA_ScoreBased_fill"]',
 'const METHODS = ["gurobi", "random", "window", "PolicyA_ScoreBased", "PolicyA_ScoreBased_fill",\n                 "PolicyB_StructureBased"]\nconst FAO_METHODS = ["random", "window", "PolicyA_ScoreBased", "PolicyA_ScoreBased_fill",\n                     "PolicyB_StructureBased"]'),
('''                   "PolicyA_ScoreBased_fill" => (:purple, :dash))''',
 '''                   "PolicyA_ScoreBased_fill" => (:purple, :dash),
                   "PolicyB_StructureBased" => (:black, :solid))'''),
('''    return random_fao(inst; time_limit = time_limit, n_free_min = n_free_min,
                      n_free_max = n_free_max, ub = ub, wall_start = t0,
                      select_free = method == "random" ? random_free :''',
 '''    if method == "PolicyB_StructureBased"                       # fresh Policy B state per run
        st = policyB_selector()
        res = random_fao(inst; time_limit = time_limit, n_free_min = n_free_min,
                         n_free_max = n_free_max, ub = ub, wall_start = t0, select_free = st)
        return merge(res, (policy_log = policyB_log(st, res.iterations),))
    end
    return random_fao(inst; time_limit = time_limit, n_free_min = n_free_min,
                      n_free_max = n_free_max, ub = ub, wall_start = t0,
                      select_free = method == "random" ? random_free :'''),
('''    runs, traces = DataFrame(), DataFrame()
    for name in names, method in methods''',
 '''    runs, traces, policy_log = DataFrame(), DataFrame(), DataFrame()
    for name in names, method in methods'''),
('''        for tp in res.trace
            ismissing(tp.incumbent)''',
 '''        if haskey(res, :policy_log)               # Policy B: per-iteration log
            foreach(row -> push!(policy_log, merge((instance = name, method = method), row);
                                 promote = true), res.policy_log)
            CSV.write(joinpath(OUT, "policyB_log.csv"), policy_log)
        end
        for tp in res.trace
            ismissing(tp.incumbent)'''),
('''#   median_sub_time.png median subproblem time per instance (random vs. window)''',
 '''#   median_sub_time.png median subproblem time per instance (random vs. window)
#   policyB_log.csv     Policy B only: one row per iteration (type, candidate, |R|, critical ops, improved)'''),
])
print("ok")
EOF
````

<details><summary>Tool-Ausgabe</summary>

````
ok
[This command modified 1 file you've previously read: scripts/benchmark_window.jl. Call Read before editing.]
````

</details>

Now the Step 4 tests in `test/runtests.jl`. First, a quick look at how many critical blocks ft06 and ft10 have, so the tests don't depend on a type that has no candidates:

**Tool: Bash** (Inspect structural features on ft06 and ft10)
````sh
cd "/Users/larshansmeier/Repos/OR Lab B" && julia --project=. -e '
include("src/JSSPLab.jl"); using .JSSPLab
for name in ("ft06", "ft10")
    inst = load_jsplib(name); s = initial_schedule(inst); F = compute_structural_features(inst, s)
    println(name, ": Cmax=", F.Cmax, " (incumbent ", makespan(inst, s), "), critical ops=", count(F.critical), ", blocks=", length.(F.blocks), ", min slack=", minimum(F.slack))
    for ti in 1:4
        typ, id, R = JSSPLab.policyB_select(inst, F, 13, ti, Set{Vector{Tuple{Int,Int}}}())
        println("   ", typ, "  ", id, "  |R|=", length(R), "  critical in R=", count(o -> F.critical[o...], R))
    end
end' 2>&1 | grep -v "^Set\|^Academic"
````

<details><summary>Tool-Ausgabe</summary>

````
ft06: Cmax=61 (incumbent 61), critical ops=11, blocks=[4, 6], min slack=0
   CB  block 2 (M5, 6 ops)  |R|=13  critical in R=11
   M  machine 5  |R|=13  critical in R=11
   J  job 5  |R|=13  critical in R=5
   TW  window 24 (r = 30)  |R|=13  critical in R=6
ft10: Cmax=1108 (incumbent 1108), critical ops=19, blocks=[4, 10, 3], min slack=0
   CB  block 2 (M8, 10 ops)  |R|=13  critical in R=13
   M  machine 8  |R|=13  critical in R=13
   J  job 6  |R|=13  critical in R=2
   TW  window 1 (r = 0)  |R|=13  critical in R=5
````

</details>

All four types produce plausible sets of 13 on ft06 and ft10. Now the tests:

**Tool: Edit** `/Users/larshansmeier/Repos/OR Lab B/test/runtests.jl`
````diff
-     @testset "Lower bounds" begin
+     @testset "Policy B (structural neighbourhoods)" begin
+         Op = Tuple{Int,Int}
+         for inst in (read_instance(joinpath(datadir, "ft06.txt")), load_jsplib("ft10"))
+             s = initial_schedule(inst)
+             F = compute_structural_features(inst, s)
+             p = inst.ptime
+             ops = Set(operations(inst))
+ 
+             # slack ≥ 0; a critical path from time 0 whose length equals Cmax
+             @test all(F.slack .>= 0)
+             @test F.Cmax <= makespan(inst, s)
+             msucc = Dict(seq[t] => seq[t+1] for seq in F.seqs for t in 1:length(seq)-1)
+             succ(o) = [x for x in ((o[2] < inst.m ? (o[1], o[2] + 1) : nothing), get(msucc, o, nothing))
+                        if x !== nothing]
+             o = first(o for o in sort(collect(ops)) if F.critical[o...] && F.r[o...] == 0)
+             len = p[o...]
+             while !isempty(succ(o)) && F.q[o...] > 0
+                 nxt = first(x for x in succ(o) if p[x...] + F.q[x...] == F.q[o...])
+                 @test F.critical[nxt...] && F.r[nxt...] == F.r[o...] + p[o...]
+                 o = nxt
+                 len += p[o...]
+             end
+             @test len == F.Cmax
+             @test all(b -> length(b) >= 2 && all(x -> F.critical[x...], b), F.blocks)
+ 
+             # every type returns exactly k distinct valid operations, sorted, deterministic
+             no_tabu = Set{Vector{Op}}()
+             for k in (1, 13, length(ops)), ti in 1:4
+                 typ, _, R = JSSPLab.policyB_select(inst, F, k, ti, no_tabu)
[… gekürzt, vollständig im Rohlog]
````

**Tool: Bash** (Run test suite with Policy B tests)
````sh
cd "/Users/larshansmeier/Repos/OR Lab B" && julia --project=. test/runtests.jl 2>&1 | grep -v "^Set\|^Academic" | tail -25
````

<details><summary>Tool-Ausgabe</summary>

````
The file /Users/larshansmeier/Repos/OR Lab B/test/runtests.jl has been updated successfully.
````

</details>

<details><summary>Tool-Ausgabe</summary>

````
Test Summary: | Pass  Total   Time
JSSPLab       |  754    754  56.6s
````

</details>

All 754 tests pass, including the new Policy B tests. Next, the short benchmark with all six methods on ft06 and ft10 (10 s each), run on a scratchpad copy so that nothing is written to `results/`:

**Tool: Bash** (Short benchmark with all methods incl. Policy B)
````sh
cd "/Users/larshansmeier/Repos/OR Lab B" && S=/private/tmp/claude-501/-Users-larshansmeier-Repos-OR-Lab-B/c95e0280-db5e-4c2e-8f4e-1aab41d4fc08/scratchpad/bB && rm -rf $S && mkdir -p $S && cp -R src scripts data Project.toml Manifest.toml $S/ && cd $S && julia --project=. scripts/benchmark_window.jl 10 ft06 ft10 2>&1 | grep -E "✓|✗|Error|Warn"; ls results/benchmark; head -1 results/benchmark/policyB_log.csv; python3 -c "
import csv, collections
rows = list(csv.DictReader(open('results/benchmark/policyB_log.csv')))
for inst in ('ft06','ft10'):
    rs = [r for r in rows if r['instance']==inst]
    c = collections.Counter(r['type'] for r in rs); imp = collections.Counter(r['type'] for r in rs if r['improved']=='true')
    print(inst, 'iterations', len(rs), 'types', dict(c), 'improvements by type', dict(imp), 'max tabu', max(int(r['n_tabu']) for r in rs))
"
````

<details><summary>Tool-Ausgabe</summary>

````
ft06   gurobi  Inc=   55  PG=0.0 %  ✓
ft06   random  Inc=   55  PG=0.0 %  It=4231  TL-Anteil=0.0  sub(med)=0.002 s  ✓
ft06   window  Inc=   55  PG=0.0 %  It=3285  TL-Anteil=0.0  sub(med)=0.003 s  ✓
ft06   PolicyA_ScoreBasedInc=   55  PG=0.0 %  It=7270  TL-Anteil=0.0  sub(med)=0.001 s  ✓
ft06   PolicyA_ScoreBased_fillInc=   55  PG=0.0 %  It=4621  TL-Anteil=0.0  sub(med)=0.002 s  ✓
ft06   PolicyB_StructureBasedInc=   55  PG=0.0 %  It=3640  TL-Anteil=0.0  sub(med)=0.003 s  ✓
ft10   gurobi  Inc=  930  PG=0.0 %  ✓
ft10   random  Inc=  967  PG=3.98 %  It=712  TL-Anteil=0.0  sub(med)=0.011 s  ✓
ft10   window  Inc=  930  PG=0.0 %  It=23  TL-Anteil=0.261  sub(med)=0.275 s  ✓
ft10   PolicyA_ScoreBasedInc=  983  PG=5.7 %  It=1011  TL-Anteil=0.0  sub(med)=0.009 s  ✓
ft10   PolicyA_ScoreBased_fillInc=  967  PG=3.98 %  It=369  TL-Anteil=0.0  sub(med)=0.016 s  ✓
ft10   PolicyB_StructureBasedInc=  966  PG=3.87 %  It=1030  TL-Anteil=0.0  sub(med)=0.01 s  ✓
anytime.png
comparison.csv
median_sub_time.png
policyB_log.csv
runs.csv
traces.csv
instance,method,iteration,type,candidate,k,n_released,n_critical,n_blocks,n_free_y,n_tabu,improved
ft06 iterations 3640 types {'CB': 4, 'M': 7, 'J': 7, 'TW': 24, 'fallback': 3598} improvements by type {'CB': 1, 'M': 1, 'J': 1} max tabu 40
ft10 iterations 1031 types {'CB': 48, 'M': 90, 'J': 80, 'TW': 138, 'fallback': 675} improvements by type {'CB': 2, 'M': 1, 'J': 4, 'TW': 3} max tabu 329
Shell cwd was reset to /Users/larshansmeier/Repos/OR Lab B
````

</details>

I added Policy B in `src/structure_based.jl` and registered it in the benchmark as `PolicyB_StructureBased`. All 754 tests pass, and in a short benchmark (ft06 and ft10, 10 s each) every method produced feasible solutions. The main finding: in most iterations Policy B falls back to the same set of low-slack operations, because all its candidates are tabu.

**Fallback dominates, exactly as the spec defines it.** The candidate pools are small: a few blocks, m machines, n jobs, and N−k+1 windows. Since the tabu list is only cleared on an improvement, all of them become tabu within a few dozen non-improving iterations. After that, Policy B returns "the k operations with the smallest slack" every time. While the incumbent doesn't change, that is the same set over and over, so the search stalls.
- **ft06:** 3,598 of 3,640 iterations were fallback (the optimum 55 was reached anyway).
- **ft10:** 675 of 1,031 iterations were fallback, and the last improvement came from TW.

Two possible fixes, if you want either (I haven't changed this):
- a fallback that also avoids tabu sets, for example the next window by slack;
- a tabu list with a maximum length instead of one cleared only on improvement.

**Short benchmark result (10 s per run):**

| Method | ft06 | ft10 |
|---|---|---|
| Gurobi | 55 (optimal) | 930 (optimal) |
| Random | 55 | 967 (3.98 %) |
| Window | 55 | 930 |
| Policy A | 55 | 983 (5.70 %) |
| Policy A fill | 55 | 967 (3.98 %) |
| Policy B | 55 | 966 (3.87 %) |

Policy B also appears in `comparison.csv`, `anytime.png` and `median_sub_time.png`. It writes one log row per iteration to `policyB_log.csv`: type, candidate, k, |R|, critical operations in R, number of blocks, free y, tabu size, and whether it improved. The improvements on ft10 came from CB (2), M (1), J (4) and TW (3).

**Assumptions about the codebase**
- **Release size:** the loop draws a budget of n free y per iteration (200:800, capped at 75 % of all pairs). Like Policy A, Policy B converts it to k = max(1, floor(n/(n_jobs−1))) operations, so k is not one fixed value. On ft10 it is always 37.
- **Release rule:** a y variable is free if at least one of its two operations is in R, the same rule as Policy A.
- **Round-robin start:** iterations are counted from 0, so the first iteration is CB, as the spec's order implies.
- **Tabu update:** the policy is called before each subproblem solve, so it updates the tabu list at the next call using `history[end].improved` (a new best solution). An accepted move with equal makespan does not count as an improvement, so the tabu list is not cleared then.
- **Logging:** the loop's `IterationRecord` has a fixed format, so the log lives in the policy state (`StructuralPolicyState.log`). `policyB_log` adds `improved` from the iteration log afterwards.
- **Critical blocks:** I took the spec literally: consecutive critical operations on a machine. Their critical paths are not checked to be connected.

**Files**
- `src/structure_based.jl` (new):
  - `compute_structural_features` computes the left-shifted start times via `schedule_from_sequences`, tails in reverse topological order, slack and critical blocks.
  - `cb_candidates`, `m_candidates`, `j_candidates` and `tw_candidates` each have a docstring explaining their score.
  - Also: fill/trim to exactly k, `policyB_select` (tabu, round-robin, fallback), `StructuralPolicyState`, `policyB_selector`, `policyB_log`.
  - The policy uses no randomness, and all ties go to the lowest index.
- `src/JSSPLab.jl`: one include line, and the new functions added to the export list.
- `scripts/benchmark_window.jl`: Policy B added to the method list and plot style; a fresh Policy B state is created for each run; its log is written to `policyB_log.csv`.
- `test/runtests.jl`: new Policy B test block.

The model, feasibility checker, initial solution, loop, Gurobi settings, budget and the other policies are unchanged.

**Tests (Step 4), on ft06 and ft10:**
- Slack is ≥ 0 everywhere. A critical path starting at time 0, followed through the tails, has length exactly C_max.
- For each of the four types and k = 1, 13 and N, the result has exactly k distinct, valid operations, sorted, and is the same on a second call.
- A tabu set is never returned while non-tabu alternatives exist (checked over 60 consecutive selections).
- In the real loop on ft06, the solution is feasible and no worse than the start solution, the order is CB → M → J → TW, |R| = k in every iteration, and two runs make identical choices.

**How to run**
- Policy B alone, from Julia:
  ```julia
  res = random_fao(inst; select_free = policyB_selector())
  ```
- In the benchmark, Policy B only, reusing the other methods from an earlier run:
  ```bash
  julia --project=. scripts/benchmark_window.jl --methods=PolicyB_StructureBased --out=benchmark_policyB --reuse=benchmark_policyA_v1
  ```
- All six methods fresh: about 24 min.
  ```bash
  julia --project=. scripts/benchmark_window.jl --out=benchmark_final
  ```

## Prompt 2 (2026-11-23 10:52 UTC)

Run the benchmark with Policy B only

### Agent

I'll check which existing folder contains only the three baselines, so that no old Policy A version gets mixed in under the same name:

**Tool: Bash** (List benchmark folders and their methods)
````sh
cd "/Users/larshansmeier/Repos/OR Lab B" && ls results; for d in results/benchmark*; do echo "$d: $(cut -d, -f2 $d/runs.csv | sort -u | grep -v method | tr '\n' ' ')"; done; cut -d, -f1,2,5 results/benchmark_prev/runs.csv
````

<details><summary>Tool-Ausgabe</summary>

````
benchmark_policyA_v1
benchmark_policyA_v2
benchmark_policyA_v3
benchmark_prev
comparison
gurobi
random_fao
tuning
tuning_window
results/benchmark_policyA_v1: PolicyA_ScoreBased gurobi random window 
results/benchmark_policyA_v2: PolicyA_ScoreBased gurobi random window 
results/benchmark_policyA_v3: PolicyA_ScoreBased gurobi random window 
results/benchmark_prev: gurobi random window 
instance,method,incumbent
ft10,gurobi,930
ft10,random,967
ft10,window,938
la21,gurobi,1062
la21,random,1064
la21,window,1058
ta01,gurobi,1245
ta01,random,1299
ta01,window,1248
swv12,gurobi,4259
swv12,random,3970
[… gekürzt, vollständig im Rohlog]
````

</details>

**Tool: Bash** (Run benchmark with Policy B only)
````sh
cd "/Users/larshansmeier/Repos/OR Lab B" && julia --project=. scripts/benchmark_window.jl --methods=PolicyB_StructureBased --out=benchmark_policyB --reuse=benchmark_prev 2>&1 | grep -v "^Set\|^Academic"
````

<details><summary>Tool-Ausgabe</summary>

````
Command running in background with ID: b431us3of. Output is being written to: /private/tmp/claude-501/-Users-larshansmeier-Repos-OR-Lab-B/c95e0280-db5e-4c2e-8f4e-1aab41d4fc08/tasks/b431us3of.output. You will be notified when it completes — do not poll that file or sleep while waiting. Read the file only if the user asks for progress, or if you need a line it prints before you can go on, such as a server's ready line or port.
Session cwd remains /Users/larshansmeier/Repos/OR Lab B; directory changes made by the backgrounded command do not apply to subsequent commands.
````

</details>

The Policy B benchmark is running in the background on ft10, la21, ta01 and swv12 (60 s each, about 4 minutes). Results go to the new folder `results/benchmark_policyB/`.

For the comparison I'm reusing Gurobi, random and window from `results/benchmark_prev/`. That folder contains only these three methods. The `benchmark_policyA_v*` folders would have also brought in an older Policy A version under the same name.

I'll report back when it's done.

*2026-11-23 10:57 – Hintergrundaufgabe gemeldet: Background command "Run benchmark with Policy B only" completed (exit code 0)*

**Tool: Bash** (Show Policy B benchmark results and log stats)
````sh
cd "/Users/larshansmeier/Repos/OR Lab B" && grep -E "✓|✗|Error|Warn" /private/tmp/claude-501/-Users-larshansmeier-Repos-OR-Lab-B/c95e0280-db5e-4c2e-8f4e-1aab41d4fc08/tasks/b431us3of.output; ls results/benchmark_policyB; python3 -c "
import csv, collections
for r in csv.DictReader(open('results/benchmark_policyB/runs.csv')):
    print(r['instance'], r['method'], r['source'], r['incumbent'], round(float(r['primal_gap'])*100,2), r['iterations'], r['median_n_free_y'], r['feasible'])
rows = list(csv.DictReader(open('results/benchmark_policyB/policyB_log.csv')))
for inst in ('ft10','la21','ta01','swv12'):
    rs = [r for r in rows if r['instance']==inst]
    c = collections.Counter(r['type'] for r in rs); imp = collections.Counter(r['type'] for r in rs if r['improved']=='true')
    fb = next((int(r['iteration']) for r in rs if r['type']=='fallback'), None)
    print(inst, len(rs), dict(c), 'impr:', dict(imp), 'first fallback at it', fb, 'k', rs[0]['k'], 'max tabu', max(int(r['n_tabu']) for r in rs))
"
````

<details><summary>Tool-Ausgabe</summary>

````
ft10   PolicyB_StructureBasedInc=  966  PG=3.87 %  It=6411  TL-Anteil=0.0  sub(med)=0.01 s  ✓
la21   PolicyB_StructureBasedInc= 1083  PG=3.54 %  It=1925  TL-Anteil=0.001  sub(med)=0.013 s  ✓
ta01   PolicyB_StructureBasedInc= 1262  PG=2.52 %  It=4020  TL-Anteil=0.0  sub(med)=0.011 s  ✓
swv12  PolicyB_StructureBasedInc= 4025  PG=34.03 %  It=165  TL-Anteil=0.224  sub(med)=0.159 s  ✓
anytime.png
comparison.csv
median_sub_time.png
policyB_log.csv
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
ft10 PolicyB_StructureBased this run 966 3.87 6411 270.0 true
la21 PolicyB_StructureBased this run 1083 3.54 1925 378.0 true
ta01 PolicyB_StructureBased this run 1262 2.52 4020 386.5 true
[… gekürzt, vollständig im Rohlog]
````

</details>

Policy B is the best FaO policy so far on ta01, but on swv12 it only managed 165 iterations in 60 s. I'll check right away whether the policy itself costs the time there:

**Tool: Bash** (Time Policy B call overhead on ft10 and swv12)
````sh
cd "/Users/larshansmeier/Repos/OR Lab B" && julia --project=. -e '
include("src/JSSPLab.jl"); using .JSSPLab
for name in ("ft10", "swv12")
    inst = load_jsplib(name); s = initial_schedule(inst)
    st = policyB_selector(); st(inst, s, [], nothing, 400)          # compile
    t = @elapsed for _ in 1:5; JSSPLab.compute_structural_features(inst, s); end
    st = policyB_selector()
    t2 = @elapsed for _ in 1:5; st(inst, s, [], nothing, 400); end
    println(name, ": features ", round(1000t/5, digits=1), " ms, full policy call ", round(1000t2/5, digits=1), " ms")
end' 2>&1 | grep -v "^Set\|^Academic"
````

<details><summary>Tool-Ausgabe</summary>

````
ft10: features 0.0 ms, full policy call 0.0 ms
swv12: features 0.1 ms, full policy call 0.2 ms
````

</details>

Policy B beats random on ta01 and comes close to it on swv12, but on ft10 and la21 random is better. On ft10 it was stuck on the fallback for three quarters of the run. All four solutions passed the feasibility checker.

**Final primal gap after 60 s** (Gurobi, random and window come from `benchmark_prev`; Policy A from the v2 and v3 runs, for context only):

| Instance | Gurobi | Random | Window | Policy A | Policy A fill | **Policy B** |
|---|---|---|---|---|---|---|
| ft10 | **0.00 %** | 3.98 % | 0.86 % | 3.87 % | 3.98 % | 3.87 % |
| la21 | 1.53 % | 1.72 % | **1.15 %** | 7.84 % | 5.16 % | 3.54 % |
| ta01 | **1.14 %** | 5.52 % | 1.38 % | 5.93 % | 7.15 % | 2.52 % |
| swv12 | 41.82 % | **32.20 %** | 35.46 % | 35.00 % | 37.73 % | 34.03 % |

**Compared with the other methods**
- **Against Policy A:** Policy B is clearly better on la21, ta01 and swv12, and equal on ft10.
- **Against the baselines:** Policy B beats random on ta01 (2.5 % vs. 5.5 %), but window and Gurobi are still better there. On swv12 it comes second, after random. On la21 it is behind random and window.

**From the Policy B log (`policyB_log.csv`)**
- **Fallback happened only on ft10.** From iteration 155 onwards, 4,834 of 6,411 iterations were fallback, so the incumbent stayed at 966. On ft10 every iteration gets the same k (36): the y budget is always capped at 337 there, and that fixes k. With a fixed k the few candidates are exhausted quickly. On the other instances k varies, so the sets keep changing and the fallback was never reached.
- **Every type contributes improvements.** For example, on ta01: CB 5, M 3, J 5, TW 5. On swv12, CB (13) and J (12) are the most productive.
- **Policy B frees fewer y than random.** For example, 378 vs. 495 on la21 and 270 vs. 337 on ft10. Policy A had the same issue: the conversion from n to k ignores that operations on the same machine share pairs.
- **The slow pace on swv12 is not caused by the policy itself.** A Policy B call takes 0.2 ms. The subproblems are harder: 22 % of them run into the 1-s time limit, compared with 1.5 % for random.

Files in `results/benchmark_policyB/`:
- `comparison.csv`
- `anytime.png`
- `median_sub_time.png`
- `runs.csv` (column `source` shows which rows were reused)
- `traces.csv`
- `policyB_log.csv`

Each method was run once with seed 42, so small differences are not meaningful.

## Prompt 3 (2026-11-23 11:13 UTC)

Fix the problem where the released variables undershoot the budget.

### Agent

Two choices I'm making up front:
- **The fixed version becomes its own variant, `PolicyB_StructureBased_fill`.** The current version keeps its name and stays the default. That is the same convention as Policy A (`PolicyA_ScoreBased` vs. `_fill`), and the existing `benchmark_policyB` results keep their meaning.
- **How it fixes the undershoot:** the four neighborhood types, tabu list and fallback stay unchanged; only k is chosen differently. k = floor(n/(n_jobs−1)) is a lower bound that always fits, because each operation has n_jobs−1 pairs. For each candidate, k is then increased as long as its release set frees at most n y.

**Tool: Bash** (Add budget-filling variant of Policy B)
````sh
cd "/Users/larshansmeier/Repos/OR Lab B" && cp src/structure_based.jl /private/tmp/claude-501/-Users-larshansmeier-Repos-OR-Lab-B/c95e0280-db5e-4c2e-8f4e-1aab41d4fc08/scratchpad/structure_based_v1.jl && python3 - <<'EOF'
p='src/structure_based.jl'
s=open(p).read()
rep=[
# header
("""# Policy B releases exactly k distinct operations (all if the instance has fewer).
# Released y (rule "any", as Policy A): y[(a,b)] is free if a ∈ R or b ∈ R.""",
"""# Policy B releases exactly k distinct operations (all if the instance has fewer).
# Released y (rule "any", as Policy A): y[(a,b)] is free if a ∈ R or b ∈ R.
# Variant policyB_selector(fill_budget = true) ("PolicyB_StructureBased_fill"): k is
# chosen per candidate – starting from policyA_k (which always fits, since every
# operation has n_jobs - 1 pairs) it is increased as long as the candidate's release
# set (same rules, fill/trim) frees at most n y; stops at the first k that exceeds n."""),
# CB
("""function cb_candidates(inst::JSSPInstance, F::StructuralFeatures, k::Int)
    p = inst.ptime""", """function cb_candidates(inst::JSSPInstance, F::StructuralFeatures, k0::Int)
    p = inst.ptime"""),
("""        build = function ()
            seq = F.seqs[m]""", """        build = function (k)
            seq = F.seqs[m]"""),
# M
("""function m_candidates(inst::JSSPInstance, F::StructuralFeatures, k::Int)
    p = inst.ptime""", """function m_candidates(inst::JSSPInstance, F::StructuralFeatures, k0::Int)
    p = inst.ptime"""),
("""        build = function ()
            R = Op[]
            for m in ranking[c:end]""", """        build = function (k)
            R = Op[]
            for m in ranking[c:end]"""),
# J
("""function j_candidates(inst::JSSPInstance, F::StructuralFeatures, k::Int)
    p = inst.ptime""", """function j_candidates(inst::JSSPInstance, F::StructuralFeatures, k0::Int)
    p = inst.ptime"""),
("""        build = function ()
            R = Op[]
            for j in ranking[c:end]""", """        build = function (k)
            R = Op[]
            for j in ranking[c:end]"""),
# TW
("""function tw_candidates(inst::JSSPInstance, F::StructuralFeatures, k::Int)
    p = inst.ptime
    by_r = sort(operations(inst); by = o -> (F.r[o...], o))
    nwin = max(1, length(by_r) - k + 1)
    win(w) = by_r[w:min(w + k - 1, length(by_r))]
    score(w) = sum((p[o...] for o in win(w) if F.critical[o...]); init = 0)
    ranking = sort(1:nwin; by = w -> (-score(w), w))
    return [("window $w (r = $(F.r[by_r[w]...]))", () -> win(w)) for w in ranking]""",
"""function tw_candidates(inst::JSSPInstance, F::StructuralFeatures, k0::Int)
    p = inst.ptime
    by_r = sort(operations(inst); by = o -> (F.r[o...], o))
    nwin = max(1, length(by_r) - k0 + 1)
    win(w, k) = by_r[w:min(w + k - 1, length(by_r))]
    score(w) = sum((p[o...] for o in win(w, k0) if F.critical[o...]); init = 0)
    ranking = sort(1:nwin; by = w -> (-score(w), w))      # windows ranked at length k0
    return [("window $w (r = $(F.r[by_r[w]...]))", k -> win(w, k)) for w in ranking]"""),
("""candidate is each window of k consecutive operations in that order, scored by Σ p of its
critical operations (time windows containing much of the critical path first).
\"\"\"""",
"""candidate is each window of k consecutive operations in that order, scored by Σ p of its
critical operations (time windows containing much of the critical path first).
Candidates are `(id, build)`, `build(k)` returning the window from the same start with length k.
\"\"\""""),
# select
('''"""
    policyB_select(inst, F, k, type_index, tabu) -> (type, candidate_id, R)

Tries the types in round-robin order starting at `POLICY_B_TYPES[type_index]` and returns
the first release set (exactly k, sorted) that is not in `tabu`; if all are tabu, the k
operations with the smallest slack (type `:fallback`).
"""
function policyB_select(inst::JSSPInstance, F::StructuralFeatures, k::Int,
                        type_index::Int, tabu::Set{Vector{Op}})
    slack_order = sort(operations(inst); by = o -> (F.slack[o...], o))
    for d in 0:3
        typ = POLICY_B_TYPES[mod(type_index - 1 + d, 4) + 1]
        for (id, build) in _CANDIDATES[typ](inst, F, k)
            R = _fill_trim(build(), k, F, slack_order)
            R in tabu || return (typ, id, R)
        end
    end
    return (:fallback, "smallest slack", sort(slack_order[1:k]))
end''',
'''"Number of distinct machine pairs with at least one operation in `R` (free y under rule \\"any\\")."
_n_free_y(R, pairs_of) = length(union(Set{Tuple{Op,Op}}(), (pairs_of[o] for o in R)...))

"""
Release set of a candidate: exactly `k` operations, or – if `n_free_y` is given – the
largest k ≥ `k` (increased one at a time, stopping at the first k that exceeds the budget)
whose release set frees at most `n_free_y` y.
"""
function _release_set(build, k::Int, F::StructuralFeatures, slack_order::Vector{Op},
                      n_free_y::Union{Nothing,Int}, pairs_of)
    R = _fill_trim(build(k), k, F, slack_order)
    n_free_y === nothing && return R
    while k < length(slack_order)
        R2 = _fill_trim(build(k + 1), k + 1, F, slack_order)
        _n_free_y(R2, pairs_of) <= n_free_y || break
        R, k = R2, k + 1
    end
    return R
end

"""
    policyB_select(inst, F, k, type_index, tabu; n_free_y = nothing) -> (type, candidate_id, R)

Tries the types in round-robin order starting at `POLICY_B_TYPES[type_index]` and returns
the first release set (exactly k, sorted) that is not in `tabu`; if all are tabu, the k
operations with the smallest slack (type `:fallback`). With `n_free_y`, k is the lower
bound and every set is enlarged up to the y budget (see `_release_set`).
"""
function policyB_select(inst::JSSPInstance, F::StructuralFeatures, k::Int,
                        type_index::Int, tabu::Set{Vector{Op}};
                        n_free_y::Union{Nothing,Int} = nothing)
    slack_order = sort(operations(inst); by = o -> (F.slack[o...], o))
    pairs_of = Dict(o => Tuple{Op,Op}[] for o in slack_order)
    if n_free_y !== nothing
        for (a, b) in machine_pairs(inst)
            push!(pairs_of[a], (a, b))
            push!(pairs_of[b], (a, b))
        end
    end
    for d in 0:3
        typ = POLICY_B_TYPES[mod(type_index - 1 + d, 4) + 1]
        for (id, build) in _CANDIDATES[typ](inst, F, k)
            R = _release_set(build, k, F, slack_order, n_free_y, pairs_of)
            R in tabu || return (typ, id, R)
        end
    end
    R = _release_set(kk -> slack_order[1:kk], k, F, slack_order, n_free_y, pairs_of)
    return (:fallback, "smallest slack", R)
end'''),
# state
('''mutable struct StructuralPolicyState
    tabu::Set{Vector{Op}}
    last_R::Union{Nothing,Vector{Op}}
    log::Vector{NamedTuple}
end
StructuralPolicyState() = StructuralPolicyState(Set{Vector{Op}}(), nothing, NamedTuple[])

"Policy B for `random_fao(...; select_free = policyB_selector())` – a fresh state per run."
policyB_selector() = StructuralPolicyState()''',
'''mutable struct StructuralPolicyState
    tabu::Set{Vector{Op}}
    last_R::Union{Nothing,Vector{Op}}
    log::Vector{NamedTuple}
    fill_budget::Bool              # false: exactly k = policyA_k; true: enlarge up to n free y
end
StructuralPolicyState(; fill_budget::Bool = false) =
    StructuralPolicyState(Set{Vector{Op}}(), nothing, NamedTuple[], fill_budget)

"""
    policyB_selector(; fill_budget = false)

Policy B for `random_fao(...; select_free = policyB_selector())` – a fresh state per run.
`fill_budget = true`: each release set is enlarged until it frees (almost) the full y
budget n instead of exactly k = policyA_k operations.
"""
policyB_selector(; fill_budget::Bool = false) = StructuralPolicyState(; fill_budget)'''),
('''    typ, id, R = policyB_select(inst, F, k, mod(iter, 4) + 1, st.tabu)''',
 '''    typ, id, R = policyB_select(inst, F, k, mod(iter, 4) + 1, st.tabu;
                                n_free_y = st.fill_budget ? n_free_y : nothing)'''),
('''    push!(st.log, (iteration = iter + 1, type = string(typ), candidate = id, k = k,''',
 '''    push!(st.log, (iteration = iter + 1, type = string(typ), candidate = id, k = k,
                   budget = n_free_y,'''),
]
for a,b in rep:
    assert s.count(a)==1, a[:70]; s=s.replace(a,b)
open(p,'w').write(s)

p='scripts/benchmark_window.jl'
s=open(p).read()
rep=[
('''                 "PolicyB_StructureBased"]
const FAO_METHODS''', '''                 "PolicyB_StructureBased", "PolicyB_StructureBased_fill"]
const FAO_METHODS'''),
('''                     "PolicyB_StructureBased"]''', '''                     "PolicyB_StructureBased", "PolicyB_StructureBased_fill"]'''),
('''                   "PolicyB_StructureBased" => (:black, :solid))''',
 '''                   "PolicyB_StructureBased" => (:black, :solid),
                   "PolicyB_StructureBased_fill" => (:gray, :dash))'''),
('''    if method == "PolicyB_StructureBased"                       # fresh Policy B state per run
        st = policyB_selector()''', '''    if startswith(method, "PolicyB")                            # fresh Policy B state per run
        st = policyB_selector(fill_budget = method == "PolicyB_StructureBased_fill")'''),
]
for a,b in rep:
    assert s.count(a)==1, a[:70]; s=s.replace(a,b)
open(p,'w').write(s)
print("ok")
EOF
````

<details><summary>Tool-Ausgabe</summary>

````
ok
[This command modified 2 files you've previously read: scripts/benchmark_window.jl, src/structure_based.jl. Call Read before editing.]
````

</details>

Next, three checks:
1. The default variant must behave exactly as before (compared side by side with the saved file).
2. The fill variant must never exceed n.
3. How close the fill variant gets to n.

**Tool: Bash** (Verify default unchanged and fill variant budget use)
````sh
cd "/Users/larshansmeier/Repos/OR Lab B" && SP=/private/tmp/claude-501/-Users-larshansmeier-Repos-OR-Lab-B/c95e0280-db5e-4c2e-8f4e-1aab41d4fc08/scratchpad && julia --project=. -e "
include(\"src/JSSPLab.jl\"); using .JSSPLab, Statistics
module B1; using ..JSSPLab; import ..JSSPLab: policyA_k; include(\"$SP/structure_based_v1.jl\"); end
for name in (\"ft10\", \"la21\", \"ta01\", \"swv12\")
    inst = load_jsplib(name); ub = makespan(inst, initial_schedule(inst))
    # 1. default variant identical to the saved version
    new, old = policyB_selector(), B1.policyB_selector()
    same = Ref(true)
    f = (i, c, h, r, n) -> (a = Set(new(i, c, h, r, n)); same[] &= a == Set(old(i, c, h, r, n)); collect(a))
    r1 = random_fao(inst; time_limit = 8, select_free = f, ub = ub)
    # 2./3. fill variant: free y vs. budget
    st = policyB_selector(fill_budget = true); t0 = time(); calls = Ref(0)
    g = (i, c, h, r, n) -> (calls[] += 1; st(i, c, h, r, n))
    r2 = random_fao(inst; time_limit = 8, select_free = g, ub = ub)
    log = policyB_log(st, r2.iterations)
    ratio = [l.n_free_y / l.budget for l in log]
    println(rpad(name, 6), \" default == saved version: \", same[], \" (\", length(r1.iterations), \" it.)\",
            \" | fill: never above budget: \", all(l -> l.n_free_y <= l.budget, log),
            \", free y / budget median \", round(median(ratio), digits = 3), \", min \", round(minimum(ratio), digits = 3),
            \", median |R| \", median(l.n_released for l in log), \" vs k0 \", median(l.k for l in log),
            \", median free y \", median(r2.iterations[i].n_free_y for i in eachindex(r2.iterations)),
            \" (default \", median(it.n_free_y for it in r1.iterations), \")\",
            \", feasible \", check_schedule(inst, r2.schedule; claimed_makespan = r2.incumbent, verbose = false)[1])
end
" 2>&1 | grep -v "^Set\|^Academic"
````

<details><summary>Tool-Ausgabe</summary>

````
ft10   default == saved version: true (651 it.) | fill: never above budget: true, free y / budget median 0.992, min 0.97, median |R| 51.0 vs k0 37.0, median free y 334.0 (default 270.0), feasible true
la21   default == saved version: true (173 it.) | fill: never above budget: true, free y / budget median 0.994, min 0.963, median |R| 50.0 vs k0 41.0, median free y 576.0 (default 322.0), feasible true
ta01   default == saved version: true (459 it.) | fill: never above budget: true, free y / budget median 0.99, min 0.944, median |R| 45.0 vs k0 33.0, median free y 470.0 (default 357.0), feasible true
swv12  default == saved version: true (16 it.) | fill: never above budget: true, free y / budget median 0.963, min 0.87, median |R| 12.5 vs k0 11.5, median free y 569.0 (default 503.0), feasible true
````

</details>

**Tool: Edit** `/Users/larshansmeier/Repos/OR Lab B/test/runtests.jl`
````diff
-             @test first_R in tabu && length(tabu) > 1
-         end
+             @test first_R in tabu && length(tabu) > 1
+ 
+             # fill_budget: k grows from policyA_k until the y budget n is (almost) used,
+             # never above n, never fewer operations than the fixed-k variant
+             pairs = machine_pairs(inst)
+             nfree(R) = count(((a, b),) -> a in R || b in R, pairs)
+             for n in (60, 200, 337), ti in 1:4
+                 k0 = JSSPLab.policyA_k(inst, n)
+                 _, _, R0 = JSSPLab.policyB_select(inst, F, k0, ti, no_tabu)
+                 _, _, R = JSSPLab.policyB_select(inst, F, k0, ti, no_tabu; n_free_y = n)
+                 @test nfree(Set(R)) <= n && length(R) >= length(R0) && allunique(R) && issorted(R)
+                 @test nfree(Set(R)) >= nfree(Set(R0))
+             end
+         end
````

**Tool: Bash** (Run test suite)
````sh
cd "/Users/larshansmeier/Repos/OR Lab B" && julia --project=. test/runtests.jl 2>&1 | grep -v "^Set\|^Academic" | tail -15
````

<details><summary>Tool-Ausgabe</summary>

````
The file /Users/larshansmeier/Repos/OR Lab B/test/runtests.jl has been updated successfully.
````

</details>

<details><summary>Tool-Ausgabe</summary>

````
Command did not complete within its 600s timeout and was moved to the background (ID: bldswyqge). Output is being written to: /private/tmp/claude-501/-Users-larshansmeier-Repos-OR-Lab-B/c95e0280-db5e-4c2e-8f4e-1aab41d4fc08/tasks/bldswyqge.output. You will be notified when it completes. It is running now: do not start a second copy while it runs. If it is no longer needed, stop it with TaskStop. No output had been read from it when it was moved. A program that buffers its output, or a pipe into one such as tail, can keep the output file empty until the command finishes. To check interim output, use Read on that file path.
Session cwd remains /Users/larshansmeier/Repos/OR Lab B; directory changes made by the backgrounded command do not apply to subsequent commands.
````

</details>

The suite normally takes about 1 minute, so something is hanging. I'll look at the interim output:

**Tool: Bash** (Check stuck test run output and process)
````sh
cat /private/tmp/claude-501/-Users-larshansmeier-Repos-OR-Lab-B/c95e0280-db5e-4c2e-8f4e-1aab41d4fc08/tasks/bldswyqge.output | tail -20; ps aux | grep "[r]untests" | head -3
````

<details><summary>Tool-Ausgabe</summary>

````
┌ Warning: ft06, iteration 3787: subproblem ran 473.2 s with limit 0.42 s – machine asleep/paused?
└ @ Main.JSSPLabTests.JSSPLab ~/Repos/OR Lab B/src/matheuristic.jl:198
┌ Warning: ft06, iteration 3903: subproblem ran 224.3 s with limit 0.29 s – machine asleep/paused?
└ @ Main.JSSPLabTests.JSSPLab ~/Repos/OR Lab B/src/matheuristic.jl:198
Test Summary: | Pass  Total      Time
JSSPLab       |  802    802  12m34.1s

[exited with code 0]
````

</details>

I added a variant of Policy B, `PolicyB_StructureBased_fill`, that uses almost the full y budget. All 802 tests pass. The suite took 12½ minutes only because the Mac went to sleep twice for several minutes; the tests don't call `keep_awake()`.

The original `PolicyB_StructureBased` is unchanged and stays the default, so the existing `results/benchmark_policyB/` keeps its meaning. This is the same convention as Policy A.

**How the fix works**
- **Same building rules:** the variant uses the same four neighbourhood types, scores, tabu list and fallback. Only k is chosen per candidate.
- **Choosing k:**
  - It starts from k = floor(n/(n_jobs−1)), as before. That always fits, because each operation has at most n_jobs−1 pairs.
  - It then increases k by one at a time, as long as the candidate's release set (built with the same rules plus fill/trim) frees at most n y.
  - It stops at the first k that would go above n, so it never exceeds the budget.

**Checks (8-s runs per instance)**

| Instance | Free y / budget (median, min) | Median free y: fill vs. default | Released operations: fill vs. starting k |
|---|---|---|---|
| ft10 | 0.992, 0.970 | 334 vs. 270 | 51 vs. 37 |
| la21 | 0.994, 0.963 | 576 vs. 322 | 50 vs. 41 |
| ta01 | 0.990, 0.944 | 470 vs. 357 | 45 vs. 33 |
| swv12 | 0.963, 0.870 | 569 vs. 503 | 12.5 vs. 11.5 |

- The budget was never exceeded, and all solutions are feasible.
- On swv12 some undershoot is unavoidable: each additional operation brings up to 49 pairs at once. Freeing an operation only partly would break the release rule.
- The default variant produced exactly the same release sets as the saved previous version in every call, on all four instances.

**Changes**
- **`src/structure_based.jl`:** each candidate's set can now be built for any k. New helper `_release_set` and the keyword `policyB_selector(; fill_budget)`. The log has a new column `budget`.
- **`scripts/benchmark_window.jl`:** `PolicyB_StructureBased_fill` is registered.
- **`test/runtests.jl`:** a new test checks that the variant stays at or below n, releases at least as many operations as the fixed-k variant, and frees at least as many y.

I haven't run a benchmark with the new variant yet. To run it alone on the four instances (about 4 min):
```bash
julia --project=. scripts/benchmark_window.jl --methods=PolicyB_StructureBased_fill --out=benchmark_policyB_fill --reuse=benchmark_prev
```

## Prompt 4 (2026-11-23 12:21 UTC)

Run the benchmark with the Policy B fill variant only

### Agent

**Tool: Bash** (Run benchmark with Policy B fill variant only)
````sh
cd "/Users/larshansmeier/Repos/OR Lab B" && ls results | grep benchmark; julia --project=. scripts/benchmark_window.jl --methods=PolicyB_StructureBased_fill --out=benchmark_policyB_fill --reuse=benchmark_prev 2>&1 | grep -v "^Set\|^Academic"
````

<details><summary>Tool-Ausgabe</summary>

````
Command running in background with ID: bqj025ixj. Output is being written to: /private/tmp/claude-501/-Users-larshansmeier-Repos-OR-Lab-B/c95e0280-db5e-4c2e-8f4e-1aab41d4fc08/tasks/bqj025ixj.output. You will be notified when it completes — do not poll that file or sleep while waiting. Read the file only if the user asks for progress, or if you need a line it prints before you can go on, such as a server's ready line or port.
Session cwd remains /Users/larshansmeier/Repos/OR Lab B; directory changes made by the backgrounded command do not apply to subsequent commands.
````

</details>

The benchmark for the Policy B fill variant is running in the background: ft10, la21, ta01 and swv12, 60 s each, about 4 minutes. The new results go to `results/benchmark_policyB_fill/`.

For comparison it reuses the Gurobi, random and window results from `results/benchmark_prev/`. The benchmark script keeps the Mac awake while it runs. I'll report back with the comparison when it's done.

*2026-11-23 12:26 – Hintergrundaufgabe gemeldet: Background command "Run benchmark with Policy B fill variant only" completed (exit code 0)*

**Tool: Bash** (Show Policy B fill benchmark results)
````sh
cd "/Users/larshansmeier/Repos/OR Lab B" && cat /private/tmp/claude-501/-Users-larshansmeier-Repos-OR-Lab-B/c95e0280-db5e-4c2e-8f4e-1aab41d4fc08/tasks/bqj025ixj.output | grep -E "^results|✓|✗|Warn|Error|benchmark"; ls results/benchmark_policyB_fill; python3 -c "
import csv, collections
for r in csv.DictReader(open('results/benchmark_policyB_fill/runs.csv')):
    if r['method'].startswith('PolicyB'): print(r['instance'], r['incumbent'], round(float(r['primal_gap'])*100,2), r['iterations'], r['median_n_free_y'], r['median_sub_time'][:6], r['share_time_limit'][:5], r['feasible'])
rows = list(csv.DictReader(open('results/benchmark_policyB_fill/policyB_log.csv')))
for inst in ('ft10','la21','ta01','swv12'):
    rs = [r for r in rows if r['instance']==inst]
    c = collections.Counter(r['type'] for r in rs); imp = collections.Counter(r['type'] for r in rs if r['improved']=='true')
    print(inst, len(rs), dict(c), 'impr:', dict(imp))
"; grep PolicyB results/benchmark_policyB/runs.csv | cut -d, -f1,6,7,11,14,13
````

<details><summary>Tool-Ausgabe</summary>

````
benchmark_policyA_v1
benchmark_policyA_v2
benchmark_policyA_v3
benchmark_policyB
benchmark_prev
Benchmark: ft10, la21, ta01, swv12 × PolicyB_StructureBased_fill, 60.0 s je Lauf (≈ 4.0 min), übrige Methoden aus results/benchmark_prev/
ft10   PolicyB_StructureBased_fillInc=  940  PG=1.08 %  It=1700  TL-Anteil=0.0  sub(med)=0.016 s  ✓
la21   PolicyB_StructureBased_fillInc= 1061  PG=1.43 %  It=467  TL-Anteil=0.047  sub(med)=0.018 s  ✓
ta01   PolicyB_StructureBased_fillInc= 1252  PG=1.71 %  It=3229  TL-Anteil=0.0  sub(med)=0.015 s  ✓
swv12  PolicyB_StructureBased_fillInc= 4146  PG=38.06 %  It=267  TL-Anteil=0.105  sub(med)=0.077 s  ✓
Ergebnisse: /Users/larshansmeier/Repos/OR Lab B/results/benchmark_policyB_fill
anytime.png
comparison.csv
median_sub_time.png
policyB_log.csv
runs.csv
traces.csv
ft10 940 1.08 1700 334.0 0.0164 0.0 true
la21 1061 1.43 467 478.0 0.0178 0.047 true
ta01 1252 1.71 3229 489.0 0.0145 0.0 true
swv12 4146 38.06 267 441.0 0.0766 0.104 true
ft10 1701 {'CB': 53, 'M': 163, 'J': 123, 'TW': 173, 'fallback': 1189} impr: {'CB': 3, 'M': 2, 'J': 2, 'TW': 2}
la21 467 {'CB': 117, 'M': 117, 'J': 117, 'TW': 116} impr: {'CB': 7, 'M': 5, 'J': 2, 'TW': 5}
ta01 3229 {'CB': 688, 'M': 926, 'J': 808, 'TW': 807} impr: {'CB': 8, 'M': 4, 'J': 6, 'TW': 3}
swv12 267 {'CB': 67, 'M': 67, 'J': 67, 'TW': 66} impr: {'CB': 9, 'J': 6, 'TW': 3, 'M': 5}
[… gekürzt, vollständig im Rohlog]
````

</details>

The fill variant clearly improves Policy B on three of the four instances. On ft10 and la21 it is now close to the best method, but on swv12 it got worse. All four solutions passed the feasibility checker.

**Final primal gap after 60 s**

| Instance | Gurobi | Random | Window | Policy B (fixed k) | **Policy B fill** |
|---|---|---|---|---|---|
| ft10 | **0.00 %** | 3.98 % | 0.86 % | 3.87 % | 1.08 % |
| la21 | 1.53 % | 1.72 % | **1.15 %** | 3.54 % | 1.43 % |
| ta01 | **1.14 %** | 5.52 % | 1.38 % | 2.52 % | 1.71 % |
| swv12 | 41.82 % | **32.20 %** | 35.46 % | 34.03 % | 38.06 % |

**Fill variant vs. fixed k**
- **Better on ft10, la21 and ta01:** ft10 3.87 → 1.08 %, la21 3.54 → 1.43 %, ta01 2.52 → 1.71 %. It now beats random on all three. On la21 it also beats Gurobi and is second only to window. On ft10 and ta01, Gurobi and window are still slightly better.
- **Worse on swv12:** 34.03 → 38.06 %. More subproblems hit the 1-s limit there (10 % vs. 1.5 % for random). And although Policy B now fills the budget, it still frees fewer y in the median than random (441 vs. 504). With 49 pairs per operation, the steps on swv12 are too coarse to match the budget exactly.

**From `policyB_log.csv`**
- **Every type keeps contributing.** On la21: CB 7, M 5, TW 5, J 2 improvements. On ta01: CB 8, J 6, M 4, TW 3.
- **ft10 is still stuck in the fallback.** From some point on, 1,189 of 1,701 iterations were fallback. It still reached 940 because the larger sets give more room before it gets stuck. If you want to tackle this, the open question from before still applies: a fallback that avoids tabu sets, or a tabu list with a length limit.

Each method was run once with seed 42, so small differences (e.g. la21: 1058 vs. 1061 vs. 1062) are not meaningful.

Files in `results/benchmark_policyB_fill/`:
- `comparison.csv`
- `anytime.png`
- `median_sub_time.png`
- `runs.csv`
- `traces.csv`
- `policyB_log.csv`

## Prompt 5 (2026-11-23 12:43 UTC)

````text
# Task: Implement `PolicyB_v2` (block-border neighborhood + weighted rotation) as a new variant of Policy B

## Context
The repo already contains Policy B in `src/structure_based.jl`. Its current benchmarked version is `PolicyB_StructureBased_fill`, which has:
- four neighborhood types: CB (critical block), M (machine), J (job), TW (time window),
- a plain round-robin CB → M → J → TW,
- slack-based fill so that the number of free order variables `n_free_y` meets the release budget,
- a tabu list of non-improving released sets, and a fallback.

Build a **new variant `PolicyB_v2`** with exactly two changes:
1. a new **block-border neighborhood (BB)** that replaces CB,
2. a **fixed weighted rotation** that uses BB more often.

Everything else must stay identical to `PolicyB_StructureBased_fill`, so the benchmark isolates the effect of these two changes. Keep `PolicyB_StructureBased_fill` unchanged and still runnable.

## Step 0: Read first (mandatory)
Before writing code, read `src/structure_based.jl` and identify:
- the feature computation (heads, tails, slack, critical flags, critical blocks),
- the M, J and TW candidate and released-set functions,
- the fill logic that tops up a released set to the release budget, measured in `n_free_y`, and how the budget/target is obtained each iteration,
- the tabu handling, the fallback, and the per-iteration logging,
- how the policy is registered and how the benchmark selects methods.

Summarize the relevant function names briefly. **Reuse all of them.** Do not duplicate the budget, fill, tabu, fallback or feature logic. If something needs a parameter to support both variants, add a keyword argument with a default that keeps the `_fill` behavior unchanged.

## Change 1: Block-border neighborhood (BB)

**Background (put this in the docstring):** by the classic N5 result for JSSP (Nowicki & Smutnicki, 1996), swapping two adjacent operations inside a critical block can only reduce the makespan if the swap involves the first two or the last two operations of the block. Interior swaps cannot improve C_max. BB therefore releases block borders, and it does so across all critical blocks at once instead of one whole block.

**Definitions** (use the existing critical-block computation: maximal runs of ≥ 2 consecutive critical operations on the same machine):
- Border operations of a block `b` with length `L`:
  - `L ≤ 3`: all operations of `b`,
  - `L ≥ 4`: the first two and the last two operations of `b` in machine-sequence order.
- Block ranking: sort blocks by `score(b) = Σ_{o∈b} p_o` descending; ties go to the lowest machine index, then the earliest position in the machine sequence. This is the same score CB used.

**Candidates** (needed so the tabu list has alternatives):
- If there are `B` blocks in ranked order `b_1, …, b_B`, there are `B` candidates.
- **Candidate i** starts at block `b_i` and walks cyclically: `b_i, b_{i+1}, …, b_B, b_1, …, b_{i-1}`.
- Candidates are tried in order i = 1, 2, …, B.

**Released set for candidate i:**
1. Go through the blocks in candidate i's cyclic order and add each block's border operations.
2. Before adding a block's borders, check whether doing so would push `n_free_y` above the budget's upper bound. If it would, skip that block and continue with the next.
3. Then apply the **existing fill logic** of `_fill`, i.e. add operations by ascending slack (ties: lowest index) until `n_free_y` reaches the iteration's budget target. Use the same target as `_fill`.
4. Return the set sorted (canonical form for tabu), exactly like the other types.

**If there are no blocks of length ≥ 2:** BB has no candidates and behaves like a type whose candidates are all tabu, so selection moves on to the next type in the rotation.

**Logging:** for BB, record type `BB` and candidate `"borders from block i (of B)"`, plus the number of border operations before fill, in a new column `n_border_ops`. Leave it empty or `missing` for the other types.

## Change 2: Fixed weighted rotation
Replace the round-robin `CB → M → J → TW` with this fixed 6-step cycle:

```
BB → M → BB → TW → BB → J
```

- The type for iteration `iter` is `cycle[mod(iter - 1, 6) + 1]`. Match the iteration indexing the existing code uses (0- or 1-based), so that iteration 1 is BB.
- If all candidates of the selected type are tabu, or it has none, continue with the next entries of the cycle (cyclically, at most 6 steps). If all of them are exhausted, use the **existing fallback, unchanged**.
- This is a static schedule. It must not depend on the search history; only the tabu list does, as before.
- M, J and TW are unchanged: same scores, same released-set rules, same fill.

## Integration
- Implement the variant in `src/structure_based.jl`, reusing its helpers, e.g. via a variant keyword or a small separate policy function `policy_B_v2(...)` in the same file.
- Register it in the benchmark under the method name **`PolicyB_StructureBased_v2`**, using the same mechanism as `PolicyB_StructureBased_fill`.
- Benchmark it under the identical controlled conditions as all other methods: same instances, initial solution, time limits, Gurobi configuration and release-budget range.
- Output must use the same files and formats (runs, traces, comparison, policy log), so the existing plots and tables include `PolicyB_StructureBased_v2` automatically.
- For comparison, include `PolicyB_StructureBased_fill` as well in the method list.
- No LLM calls at runtime.

## Tests
1. **Border logic** on a hand-made block list: lengths 2, 3, 4 and 7 must give 2, 3, 4 and 4 border operations respectively, and the right ones (first two and last two by machine sequence).
2. **Candidates:** with B blocks there are exactly B distinct BB candidates, and candidate i starts with block i's borders.
3. **Rotation:** for iterations 1..12 with no tabu entries, the type sequence is BB, M, BB, TW, BB, J, BB, M, BB, TW, BB, J.
4. **Budget:** on every instance, report the share of iterations with `n_free_y` below the budget minimum and above the maximum, per type. The values must be no worse than for `_fill`.
5. **Determinism:** two runs with identical inputs give identical released sets.
6. **Feasibility:** every final solution passes the existing independent validator.
7. **Short benchmark:** run all methods on ft10, la21, ta01 and swv12 with the standard time limit.

## Deliverable
Report:
- files and functions changed, with one sentence each on why,
- the command to run `PolicyB_StructureBased_v2` alone and in the benchmark,
- test results,
- a table per instance comparing `_fill` and `_v2`:
  - final primal gap,
  - number of iterations,
  - median subproblem time,
  - share of subproblems that hit the time limit,
  - improvement rate per neighborhood type,
  - number of fallback iterations.
````

### Agent

I'll start with step 0 and read the current state of `structure_based.jl`:

**Tool: Read** `/Users/larshansmeier/Repos/OR Lab B/src/structure_based.jl`

<details><summary>Tool-Ausgabe</summary>

````
120	Fills `R` to exactly `k` operations by ascending slack (ties: lowest index) or trims it
121	to the `k` with the smallest slack; returns the set sorted (canonical form).
122	"""
123	function _fill_trim(R::Vector{Op}, k::Int, F::StructuralFeatures, slack_order::Vector{Op})
124	    R = unique(R)
125	    if length(R) < k
126	        inR = Set(R)
127	        for o in slack_order
128	            length(R) >= k && break
129	            o in inR || push!(R, o)
130	        end
131	    elseif length(R) > k
132	        R = sort(R; by = o -> (F.slack[o...], o))[1:k]
133	    end
134	    return sort(R)
135	end
136	
137	"Contiguous window of length `len` in `seq` with minimal total slack (ties: earliest)."
138	function _min_slack_window(seq::Vector{Op}, len::Int, F::StructuralFeatures)
139	    tot(w) = sum(F.slack[o...] for o in seq[w:w+len-1])
140	    w = argmin(w -> (tot(w), w), 1:length(seq)-len+1)
141	    return seq[w:w+len-1]
142	end
143	
144	"""
[… gekürzt, vollständig im Rohlog]
````

</details>

**Tool: Bash** (Implement PolicyB_v2 (BB + weighted rotation) and register it)
````sh
cd "/Users/larshansmeier/Repos/OR Lab B" && cp src/structure_based.jl /private/tmp/claude-501/-Users-larshansmeier-Repos-OR-Lab-B/c95e0280-db5e-4c2e-8f4e-1aab41d4fc08/scratchpad/structure_based_fill.jl && python3 - <<'EOF'
p='src/structure_based.jl'
s=open(p).read()
rep=[
("""const POLICY_B_TYPES = (:CB, :M, :J, :TW)
""", """const POLICY_B_TYPES = (:CB, :M, :J, :TW)
# PolicyB_v2: fixed weighted rotation, block borders (BB) instead of CB, every second step BB
const POLICY_B_V2_CYCLE = (:BB, :M, :BB, :TW, :BB, :J)
"""),
("""# Tabu: released sets that gave no improvement""",
"""# Variant PolicyB_v2 (policyB_v2_selector, "PolicyB_StructureBased_v2"): as the fill
# variant, but CB is replaced by BB (block borders of all critical blocks, see
# bb_candidates) and the round-robin by the fixed cycle BB → M → BB → TW → BB → J.
#
# Tabu: released sets that gave no improvement"""),
("""const _CANDIDATES = Dict(""", '''"Border operations of a critical block: all if length ≤ 3, else the first two and last two."
_border_ops(b::Vector{Op}) = length(b) <= 3 ? copy(b) : [b[1], b[2], b[end-1], b[end]]

"""
Border operations of the blocks in cyclic order starting at `ranked[i]`; a block whose
borders would push the free y above `n_free_y` is skipped (no check if `nothing`).
"""
function _bb_border_list(ranked::Vector{Vector{Op}}, i::Int, n_free_y::Union{Nothing,Int},
                         pairs_of)
    R = Op[]
    free = Set{Tuple{Op,Op}}()
    B = length(ranked)
    for t in 0:B-1
        borders = _border_ops(ranked[mod(i - 1 + t, B) + 1])
        if n_free_y !== nothing
            new_free = union(free, (pairs_of[o] for o in borders)...)
            length(new_free) <= n_free_y || continue      # would exceed the budget: skip block
            free = new_free
        end
        append!(R, borders)
    end
    return R
end

"""
    bb_candidates(inst, F, k; n_free_y = nothing, pairs_of = nothing) -> ranked Vector of (id, build, n_border)

BB (block borders): by the N5 result for the JSSP (Nowicki & Smutnicki, 1996), swapping two
adjacent operations inside a critical block can only reduce the makespan if the swap involves
the first two or the last two operations of the block – interior swaps cannot improve Cmax.
BB therefore releases the borders (all operations if length ≤ 3, else first two and last
two) of all critical blocks at once. Blocks are ranked by Σ p (as CB; ties: lowest machine,
then earliest position); candidate i walks the blocks cyclically from the i-th ranked block,
skipping blocks whose borders would exceed the y budget, and is then filled by slack.
"""
function bb_candidates(inst::JSSPInstance, F::StructuralFeatures, k0::Int;
                       n_free_y::Union{Nothing,Int} = nothing, pairs_of = nothing)
    p = inst.ptime
    score = [sum(p[o...] for o in b) for b in F.blocks]
    ranked = F.blocks[sort(1:length(F.blocks); by = i -> (-score[i], i))]
    B = length(ranked)
    return map(1:B) do i
        borders = _bb_border_list(ranked, i, n_free_y, pairs_of)
        ("borders from block $i (of $B)", k -> copy(borders), length(borders))
    end
end

const _CANDIDATES = Dict('''),
('''"""
    policyB_select(inst, F, k, type_index, tabu; n_free_y = nothing) -> (type, candidate_id, R)

Tries the types in round-robin order starting at `POLICY_B_TYPES[type_index]` and returns
the first release set (exactly k, sorted) that is not in `tabu`; if all are tabu, the k
operations with the smallest slack (type `:fallback`). With `n_free_y`, k is the lower
bound and every set is enlarged up to the y budget (see `_release_set`).
"""
function policyB_select(inst::JSSPInstance, F::StructuralFeatures, k::Int,
                        type_index::Int, tabu::Set{Vector{Op}};
                        n_free_y::Union{Nothing,Int} = nothing)''',
'''"""
    policyB_select(inst, F, k, type_index, tabu; n_free_y = nothing, cycle = POLICY_B_TYPES)
        -> (type, candidate_id, R, n_border_ops)

Tries the types of `cycle` in order starting at `cycle[type_index]` (cyclically, at most
`length(cycle)` steps) and returns the first release set (exactly k, sorted) that is not in
`tabu`; if all are tabu, the k operations with the smallest slack (type `:fallback`). With
`n_free_y`, k is the lower bound and every set is enlarged up to the y budget (see
`_release_set`). `n_border_ops` = border operations before fill (BB only, else `missing`).
"""
function policyB_select(inst::JSSPInstance, F::StructuralFeatures, k::Int,
                        type_index::Int, tabu::Set{Vector{Op}};
                        n_free_y::Union{Nothing,Int} = nothing, cycle = POLICY_B_TYPES)'''),
('''    for d in 0:3
        typ = POLICY_B_TYPES[mod(type_index - 1 + d, 4) + 1]
        for (id, build) in _CANDIDATES[typ](inst, F, k)
            R = _release_set(build, k, F, slack_order, n_free_y, pairs_of)
            R in tabu || return (typ, id, R)
        end
    end
    R = _release_set(kk -> slack_order[1:kk], k, F, slack_order, n_free_y, pairs_of)
    return (:fallback, "smallest slack", R)''',
'''    L = length(cycle)
    for d in 0:L-1
        typ = cycle[mod(type_index - 1 + d, L) + 1]
        cands = typ == :BB ? bb_candidates(inst, F, k; n_free_y, pairs_of) :
                             _CANDIDATES[typ](inst, F, k)
        for c in cands
            R = _release_set(c[2], k, F, slack_order, n_free_y, pairs_of)
            R in tabu || return (typ, c[1], R, length(c) >= 3 ? c[3] : missing)
        end
    end
    R = _release_set(kk -> slack_order[1:kk], k, F, slack_order, n_free_y, pairs_of)
    return (:fallback, "smallest slack", R, missing)'''),
('''    fill_budget::Bool              # false: exactly k = policyA_k; true: enlarge up to n free y
end
StructuralPolicyState(; fill_budget::Bool = false) =
    StructuralPolicyState(Set{Vector{Op}}(), nothing, NamedTuple[], fill_budget)''',
'''    fill_budget::Bool              # false: exactly k = policyA_k; true: enlarge up to n free y
    cycle::Tuple                   # type rotation (POLICY_B_TYPES or POLICY_B_V2_CYCLE)
end
StructuralPolicyState(; fill_budget::Bool = false, cycle::Tuple = POLICY_B_TYPES) =
    StructuralPolicyState(Set{Vector{Op}}(), nothing, NamedTuple[], fill_budget, cycle)'''),
('''policyB_selector(; fill_budget::Bool = false) = StructuralPolicyState(; fill_budget)''',
'''policyB_selector(; fill_budget::Bool = false, cycle::Tuple = POLICY_B_TYPES) =
    StructuralPolicyState(; fill_budget, cycle)

"""
    policyB_v2_selector()

PolicyB_v2: the fill variant with block borders (BB) instead of CB and the fixed weighted
rotation BB → M → BB → TW → BB → J (static; only the tabu list depends on the history).
"""
policyB_v2_selector() = policyB_selector(fill_budget = true, cycle = POLICY_B_V2_CYCLE)'''),
('''    iter = length(history)                         # 0, 1, 2, … (first call: CB)''',
 '''    iter = length(history)                         # 0, 1, 2, … (first call: cycle[1])'''),
('''    typ, id, R = policyB_select(inst, F, k, mod(iter, 4) + 1, st.tabu;
                                n_free_y = st.fill_budget ? n_free_y : nothing)''',
'''    typ, id, R, n_border = policyB_select(inst, F, k, mod(iter, length(st.cycle)) + 1, st.tabu;
                                          n_free_y = st.fill_budget ? n_free_y : nothing,
                                          cycle = st.cycle)'''),
('''                   n_tabu = length(st.tabu)))''', '''                   n_tabu = length(st.tabu), n_border_ops = n_border))'''),
]
for a,b in rep:
    assert s.count(a)==1, a[:70]; s=s.replace(a,b)
open(p,'w').write(s)

p='src/JSSPLab.jl'; s=open(p).read()
a="policyB_selector, policyB_log,"; assert s.count(a)==1
s=s.replace(a,"policyB_selector, policyB_v2_selector, policyB_log,"); open(p,'w').write(s)

p='scripts/benchmark_window.jl'; s=open(p).read()
rep=[
('''                 "PolicyB_StructureBased", "PolicyB_StructureBased_fill"]
const FAO_METHODS''', '''                 "PolicyB_StructureBased", "PolicyB_StructureBased_fill", "PolicyB_StructureBased_v2"]
const FAO_METHODS'''),
('''                     "PolicyB_StructureBased", "PolicyB_StructureBased_fill"]''',
 '''                     "PolicyB_StructureBased", "PolicyB_StructureBased_fill",
                     "PolicyB_StructureBased_v2"]'''),
('''                   "PolicyB_StructureBased_fill" => (:gray, :dash))''',
 '''                   "PolicyB_StructureBased_fill" => (:gray, :dash),
                   "PolicyB_StructureBased_v2" => (:teal, :solid))'''),
('''        st = policyB_selector(fill_budget = method == "PolicyB_StructureBased_fill")''',
 '''        st = method == "PolicyB_StructureBased_v2" ? policyB_v2_selector() :
             policyB_selector(fill_budget = method == "PolicyB_StructureBased_fill")'''),
]
for a,b in rep:
    assert s.count(a)==1, a[:70]; s=s.replace(a,b)
open(p,'w').write(s)
print("ok")
EOF
````

<details><summary>Tool-Ausgabe</summary>

````
ok
````

</details>

I'll check first that `_fill` and the original variant are unchanged (side by side with the saved file), and get a first look at v2 on ft10:

**Tool: Bash** (Verify fill unchanged and inspect v2 types)
````sh
cd "/Users/larshansmeier/Repos/OR Lab B" && SP=/private/tmp/claude-501/-Users-larshansmeier-Repos-OR-Lab-B/c95e0280-db5e-4c2e-8f4e-1aab41d4fc08/scratchpad && julia --project=. -e "
include(\"src/JSSPLab.jl\"); using .JSSPLab
module BF; using ..JSSPLab; import ..JSSPLab: policyA_k; include(\"$SP/structure_based_fill.jl\"); end
for name in (\"ft10\", \"la21\"), fill in (false, true)
    inst = load_jsplib(name); ub = makespan(inst, initial_schedule(inst))
    new, old = policyB_selector(fill_budget = fill), BF.policyB_selector(fill_budget = fill)
    same = Ref(true)
    f = (i, c, h, r, n) -> (a = Set(new(i, c, h, r, n)); same[] &= a == Set(old(i, c, h, r, n)); collect(a))
    res = random_fao(inst; time_limit = 6, select_free = f, ub = ub)
    println(name, fill ? \" fill   \" : \" default\", \": identical to saved version in all \", length(res.iterations), \" iterations: \", same[])
end
inst = load_jsplib(\"ft10\"); st = policyB_v2_selector()
res = random_fao(inst; time_limit = 10, select_free = st, ub = makespan(inst, initial_schedule(inst)))
log = policyB_log(st, res.iterations)
println(\"v2 ft10 first 12 types: \", join([l.type for l in log[1:12]], \" \"))
println(\"v2 ft10 type counts: \", Dict(t => count(l -> l.type == t, log) for t in unique(l.type for l in log)), \", incumbent \", res.incumbent)
" 2>&1 | grep -v "^Set\|^Academic"
````

<details><summary>Tool-Ausgabe</summary>

````
ft10 default: identical to saved version in all 365 iterations: true
ft10 fill   : identical to saved version in all 143 iterations: true
la21 default: identical to saved version in all 207 iterations: true
la21 fill   : identical to saved version in all 24 iterations: true
v2 ft10 first 12 types: BB M BB TW BB J BB M BB TW BB J
v2 ft10 type counts: Dict("fallback" => 62, "BB" => 27, "J" => 32, "TW" => 85, "M" => 33), incumbent 936
````

</details>

**Tool: Edit** `/Users/larshansmeier/Repos/OR Lab B/test/runtests.jl`
````diff
-         # in the loop: feasible, ≤ start, round-robin CB → M → J → TW, deterministic
+         # PolicyB_v2: border logic on hand-made blocks (lengths 2, 3, 4, 7)
+         blk(L) = [(j, 1) for j in 1:L]
+         @test JSSPLab._border_ops(blk(2)) == blk(2)
+         @test JSSPLab._border_ops(blk(3)) == blk(3)
+         @test JSSPLab._border_ops(blk(4)) == blk(4)
+         @test JSSPLab._border_ops(blk(7)) == [(1, 1), (2, 1), (6, 1), (7, 1)]
+ 
+         for inst in (read_instance(joinpath(datadir, "ft06.txt")), load_jsplib("ft10"))
+             F = compute_structural_features(inst, initial_schedule(inst))
+             p = inst.ptime
+             B = length(F.blocks)
+             ranked = F.blocks[sort(1:B; by = i -> (-sum(p[o...] for o in F.blocks[i]), i))]
+             # candidates: exactly B distinct ones, candidate i starts with block i's borders
+             cands = JSSPLab.bb_candidates(inst, F, 10)
+             @test length(cands) == B && allunique(first.(cands))
+             for i in 1:B
+                 bi = JSSPLab._border_ops(ranked[i])
+                 @test cands[i][2](10)[1:length(bi)] == bi && cands[i][3] == length(cands[i][2](10))
+             end
+             # rotation for iterations 1..12 without tabu entries
+             types = [JSSPLab.policyB_select(inst, F, 10, mod(it - 1, 6) + 1, Set{Vector{Op}}();
+                                             n_free_y = 60, cycle = JSSPLab.POLICY_B_V2_CYCLE)[1]
+                      for it in 1:12]
+             @test types == repeat([:BB, :M, :BB, :TW, :BB, :J], 2)
+         end
+ 
+         # v2 in the loop: feasible, deterministic, never above the budget
+         ft06v = read_instance(joinpath(datadir, "ft06.txt"))
+         v2runs = map(1:2) do _
[… gekürzt, vollständig im Rohlog]
````

**Tool: Bash** (Run test suite with v2 tests (kept awake))
````sh
cd "/Users/larshansmeier/Repos/OR Lab B" && caffeinate -i julia --project=. test/runtests.jl 2>&1 | grep -v "^Set\|^Academic" | tail -15
````

<details><summary>Tool-Ausgabe</summary>

````
The file /Users/larshansmeier/Repos/OR Lab B/test/runtests.jl has been updated successfully.
````

</details>

<details><summary>Tool-Ausgabe</summary>

````
Test Summary: | Pass  Total     Time
JSSPLab       |  819    819  1m04.0s
````

</details>

All 819 tests pass. Next I'll check the BB hypothesis directly: how many distinct release sets do the B candidates produce?

**Tool: Bash** (Count distinct BB release sets per instance)
````sh
cd "/Users/larshansmeier/Repos/OR Lab B" && julia --project=. -e '
include("src/JSSPLab.jl"); using .JSSPLab
for name in ("ft10", "la21", "ta01", "swv12")
    inst = load_jsplib(name); F = compute_structural_features(inst, initial_schedule(inst))
    sets = Set{Any}(); tabu = Set{Vector{Tuple{Int,Int}}}()
    for n in (337, 500, 800)
        n = min(n, floor(Int, 0.75 * length(machine_pairs(inst))))
        k = JSSPLab.policyA_k(inst, n)
        tabu = Set{Vector{Tuple{Int,Int}}}(); nb = 0
        while true
            typ, id, R, _ = JSSPLab.policyB_select(inst, F, k, 1, tabu; n_free_y = n, cycle = (:BB,))
            typ == :BB || break
            nb += 1; push!(tabu, R)
        end
        print(name, " n=$n: blocks=", length(F.blocks), ", distinct BB release sets=", nb, "   ")
    end
    println()
end' 2>&1 | grep -v "^Set\|^Academic"
````

<details><summary>Tool-Ausgabe</summary>

````
ft10 n=337: blocks=3, distinct BB release sets=1   ft10 n=337: blocks=3, distinct BB release sets=1   ft10 n=337: blocks=3, distinct BB release sets=1   
la21 n=337: blocks=5, distinct BB release sets=1   la21 n=500: blocks=5, distinct BB release sets=1   la21 n=787: blocks=5, distinct BB release sets=1   
ta01 n=337: blocks=3, distinct BB release sets=1   ta01 n=500: blocks=3, distinct BB release sets=1   ta01 n=800: blocks=3, distinct BB release sets=1   
swv12 n=337: blocks=2, distinct BB release sets=2   swv12 n=500: blocks=2, distinct BB release sets=1   swv12 n=800: blocks=2, distinct BB release sets=1
````

</details>

**Tool: Bash** (Run full benchmark with all methods incl. PolicyB_v2)
````sh
cd "/Users/larshansmeier/Repos/OR Lab B" && julia --project=. scripts/benchmark_window.jl --out=benchmark_all_v2 2>&1 | grep -v "^Set\|^Academic"
````

<details><summary>Tool-Ausgabe</summary>

````
Command running in background with ID: b97apzz8j. Output is being written to: /private/tmp/claude-501/-Users-larshansmeier-Repos-OR-Lab-B/c95e0280-db5e-4c2e-8f4e-1aab41d4fc08/tasks/b97apzz8j.output. You will be notified when it completes — do not poll that file or sleep while waiting. Read the file only if the user asks for progress, or if you need a line it prints before you can go on, such as a server's ready line or port.
Session cwd remains /Users/larshansmeier/Repos/OR Lab B; directory changes made by the backgrounded command do not apply to subsequent commands.
````

</details>

`PolicyB_StructureBased_v2` is implemented, the tests pass, and the full benchmark with all eight methods is now running in the background (about 33 minutes, into `results/benchmark_all_v2/`). Once it finishes, I'll send the comparison table `_fill` vs. `_v2` with all the metrics you asked for.

**One finding up front:** BB is used much less often than the cycle intends.
- **Why:** the B candidates contain the same border operations; only the starting block differs. After sorting into the canonical form, they produce identical release sets. Only the block-skipping rule makes them differ, and on these instances that rarely kicks in. I checked on all four instances: ft10, la21 and ta01 have exactly 1 distinct BB set per incumbent, swv12 has 1–2.
- **Consequence:** after one non-improving BB iteration, BB is tabu until the next improvement. Its cycle slots then go to M, TW or J. In a 10-s test on ft10, only 27 of 239 iterations were BB.
- **What I did:** I implemented it exactly as specified, so the benchmark measures that version. If you want BB to actually get every second slot, the candidates would need to differ in content, for example by leaving out one block per candidate or by varying the slack fill. Tell me if you want one of those.

**Status of the checks:**
- `_fill` and the original variant produce exactly the same release sets as the saved versions, checked on ft10 and la21 (default and fill).
- All 819 tests pass. The new v2 tests cover:
  - border logic for block lengths 2, 3, 4 and 7;
  - exactly B candidates, each starting with the borders of its block;
  - the rotation BB M BB TW BB J ×2;
  - determinism;
  - the budget never being exceeded;
  - feasibility.

## Prompt 6 (2026-11-23 12:49 UTC)

Run the benchmarking only with Policy B2_v2

### Agent

The full benchmark is still running in the background. A second run in parallel would distort the timing of both, so I'll stop it first and then start only `PolicyB_StructureBased_v2`.

**Tool: ToolSearch** `{"query": "select:TaskStop", "max_results": 1}`

<details><summary>Tool-Ausgabe</summary>

````
[nicht-textuelles Ergebnis]
````

</details>

**Tool: TaskStop** `{"task_id": "b97apzz8j"}`

<details><summary>Tool-Ausgabe</summary>

````
{"message":"Successfully stopped task: b97apzz8j (cd \"/Users/larshansmeier/Repos/OR Lab B\" && julia --project=. scripts/benchmark_window.jl --out=benchmark_all_v2 2>&1 | grep -v \"^Set\\|^Academic\")","task_id":"b97apzz8j","task_type":"local_bash","command":"cd \"/Users/larshansmeier/Repos/OR Lab B\" && julia --project=. scripts/benchmark_window.jl --out=benchmark_all_v2 2>&1 | grep -v \"^Set\\|^Academic\""}
````

</details>

**Tool: Bash** (Confirm stopped run and check partial output)
````sh
cd "/Users/larshansmeier/Repos/OR Lab B" && sleep 2; pgrep -fl "benchmark_window" || echo "no benchmark process left"; ls results/benchmark_all_v2 2>/dev/null && cut -d, -f1,2 results/benchmark_all_v2/runs.csv
````

<details><summary>Tool-Ausgabe</summary>

````
no benchmark process left
runs.csv
instance,method
ft10,gurobi
ft10,random
````

</details>

**Tool: Bash** (Run benchmark with PolicyB_v2 only)
````sh
cd "/Users/larshansmeier/Repos/OR Lab B" && rm -r results/benchmark_all_v2 && julia --project=. scripts/benchmark_window.jl --methods=PolicyB_StructureBased_v2 --out=benchmark_policyB_v2 --reuse=benchmark_prev 2>&1 | grep -v "^Set\|^Academic"
````

<details><summary>Tool-Ausgabe</summary>

````
Command running in background with ID: b8u8d30xf. Output is being written to: /private/tmp/claude-501/-Users-larshansmeier-Repos-OR-Lab-B/c95e0280-db5e-4c2e-8f4e-1aab41d4fc08/tasks/b8u8d30xf.output. You will be notified when it completes — do not poll that file or sleep while waiting. Read the file only if the user asks for progress, or if you need a line it prints before you can go on, such as a server's ready line or port.
Session cwd remains /Users/larshansmeier/Repos/OR Lab B; directory changes made by the backgrounded command do not apply to subsequent commands.
````

</details>

I stopped the full benchmark and started `PolicyB_StructureBased_v2` alone. It runs in the background on ft10, la21, ta01 and swv12 at 60 s each, so it takes about 4 minutes.

- **Results** go to `results/benchmark_policyB_v2/`.
- **Comparison data:** Gurobi, random and window come from `results/benchmark_prev/`. For the `_fill` vs. `_v2` comparison I'm using the `_fill` results already in `results/benchmark_policyB_fill/`.
- **Deleted folder:** the stopped run had only finished ft10 with Gurobi and random, so I deleted its incomplete folder `results/benchmark_all_v2/`.

Once the run is done, I'll send the comparison table you asked for in the task (final primal gap, iterations, median subproblem time, time-limit share, improvement rate per neighborhood type, fallback iterations).

*2026-11-23 12:54 – Hintergrundaufgabe gemeldet: Background command "Run benchmark with PolicyB_v2 only" completed (exit code 0)*

**Tool: Bash** (Compare PolicyB fill vs v2 metrics)
````sh
cd "/Users/larshansmeier/Repos/OR Lab B" && grep -E "✓|✗|Warn|Error" /private/tmp/claude-501/-Users-larshansmeier-Repos-OR-Lab-B/c95e0280-db5e-4c2e-8f4e-1aab41d4fc08/tasks/b8u8d30xf.output; ls results/benchmark_policyB_v2; python3 - <<'EOF'
import csv, collections
def load(d, m):
    runs = {r['instance']: r for r in csv.DictReader(open(f'results/{d}/runs.csv')) if r['method']==m}
    log = [r for r in csv.DictReader(open(f'results/{d}/policyB_log.csv')) if r['method']==m]
    return runs, log
for d, m in (('benchmark_policyB_fill','PolicyB_StructureBased_fill'), ('benchmark_policyB_v2','PolicyB_StructureBased_v2')):
    runs, log = load(d, m)
    print('==', m)
    for inst in ('ft10','la21','ta01','swv12'):
        r = runs[inst]; rs = [x for x in log if x['instance']==inst]
        cnt = collections.Counter(x['type'] for x in rs); imp = collections.Counter(x['type'] for x in rs if x['improved']=='true')
        rate = {t: f"{imp[t]}/{cnt[t]}={100*imp[t]/cnt[t]:.1f}%" for t in sorted(cnt)}
        under = collections.Counter(x['type'] for x in rs if int(x['n_free_y']) < int(x['budget']))
        over = sum(int(x['n_free_y']) > int(x['budget']) for x in rs)
        ratio = sorted(int(x['n_free_y'])/int(x['budget']) for x in rs)
        bo = [int(x['n_border_ops']) for x in rs if x.get('n_border_ops') not in (None,'')]
        print(inst, 'PG', round(float(r['primal_gap'])*100,2), 'inc', r['incumbent'], 'it', r['iterations'], 'submed', r['median_sub_time'][:6], 'TL', r['share_time_limit'][:5],
              'fallback', cnt.get('fallback',0), '| rate', rate, '| under budget', {t: f"{100*under[t]/cnt[t]:.0f}%" for t in sorted(cnt)}, 'over', over,
              'ratio med', round(ratio[len(ratio)//2],3), '| border ops med', sorted(bo)[len(bo)//2] if bo else '-', 'feasible', r['feasible'])
EOF
````

<details><summary>Tool-Ausgabe</summary>

````
ft10   PolicyB_StructureBased_v2Inc=  936  PG=0.65 %  It=1593  TL-Anteil=0.0  sub(med)=0.017 s  ✓
la21   PolicyB_StructureBased_v2Inc= 1053  PG=0.67 %  It=427  TL-Anteil=0.056  sub(med)=0.02 s  ✓
ta01   PolicyB_StructureBased_v2Inc= 1253  PG=1.79 %  It=2974  TL-Anteil=0.0  sub(med)=0.014 s  ✓
swv12  PolicyB_StructureBased_v2Inc= 3938  PG=31.14 %  It=248  TL-Anteil=0.101  sub(med)=0.112 s  ✓
anytime.png
comparison.csv
median_sub_time.png
policyB_log.csv
runs.csv
traces.csv
== PolicyB_StructureBased_fill
ft10 PG 1.08 inc 940 it 1700 submed 0.0164 TL 0.0 fallback 1189 | rate {'CB': '3/53=5.7%', 'J': '2/123=1.6%', 'M': '2/163=1.2%', 'TW': '2/173=1.2%', 'fallback': '0/1189=0.0%'} | under budget {'CB': '83%', 'J': '85%', 'M': '82%', 'TW': '80%', 'fallback': '100%'} over 0 ratio med 0.991 | border ops med - feasible true
la21 PG 1.43 inc 1061 it 467 submed 0.0178 TL 0.047 fallback 0 | rate {'CB': '7/117=6.0%', 'J': '2/117=1.7%', 'M': '5/117=4.3%', 'TW': '5/116=4.3%'} | under budget {'CB': '85%', 'J': '89%', 'M': '80%', 'TW': '88%'} over 0 ratio med 0.992 | border ops med - feasible true
ta01 PG 1.71 inc 1252 it 3229 submed 0.0145 TL 0.0 fallback 0 | rate {'CB': '8/688=1.2%', 'J': '6/808=0.7%', 'M': '4/926=0.4%', 'TW': '3/807=0.4%'} | under budget {'CB': '92%', 'J': '92%', 'M': '86%', 'TW': '89%'} over 0 ratio med 0.99 | border ops med - feasible true
swv12 PG 38.06 inc 4146 it 267 submed 0.0766 TL 0.104 fallback 0 | rate {'CB': '9/67=13.4%', 'J': '6/67=9.0%', 'M': '5/67=7.5%', 'TW': '3/66=4.5%'} | under budget {'CB': '99%', 'J': '99%', 'M': '97%', 'TW': '100%'} over 0 ratio med 0.957 | border ops med - feasible true
== PolicyB_StructureBased_v2
ft10 PG 0.65 inc 936 it 1593 submed 0.0173 TL 0.0 fallback 1112 | rate {'BB': '6/36=16.7%', 'J': '2/125=1.6%', 'M': '2/126=1.6%', 'TW': '2/194=1.0%', 'fallback': '0/1112=0.0%'} | under budget {'BB': '78%', 'J': '89%', 'M': '84%', 'TW': '77%', 'fallback': '100%'} over 0 ratio med 0.991 | border ops med 9 feasible true
la21 PG 0.67 inc 1053 it 427 submed 0.0204 TL 0.056 fallback 0 | rate {'BB': '6/149=4.0%', 'J': '5/97=5.2%', 'M': '6/88=6.8%', 'TW': '2/93=2.2%'} | under budget {'BB': '89%', 'J': '88%', 'M': '84%', 'TW': '92%'} over 0 ratio med 0.991 | border ops med 12 feasible true
ta01 PG 1.79 inc 1253 it 2974 submed 0.0135 TL 0.0 fallback 0 | rate {'BB': '10/158=6.3%', 'J': '4/811=0.5%', 'M': '5/911=0.5%', 'TW': '2/1095=0.2%'} | under budget {'BB': '91%', 'J': '90%', 'M': '87%', 'TW': '90%'} over 0 ratio med 0.991 | borde
[… gekürzt, vollständig im Rohlog]
````

</details>

I'll also check how many iterations fall below the absolute budget minimum (200 free y):

**Tool: Bash** (Count iterations outside 200..800 free y)
````sh
cd "/Users/larshansmeier/Repos/OR Lab B" && python3 -c "
import csv
for d,m in (('benchmark_policyB_fill','PolicyB_StructureBased_fill'),('benchmark_policyB_v2','PolicyB_StructureBased_v2')):
    rows=[r for r in csv.DictReader(open(f'results/{d}/policyB_log.csv')) if r['method']==m]
    for inst in ('ft10','la21','ta01','swv12'):
        rs=[r for r in rows if r['instance']==inst]
        print(m[-4:], inst, 'below 200:', sum(int(r['n_free_y'])<200 for r in rs), 'above 800:', sum(int(r['n_free_y'])>800 for r in rs), 'of', len(rs))
"
````

<details><summary>Tool-Ausgabe</summary>

````
fill ft10 below 200: 6 above 800: 0 of 1701
fill la21 below 200: 1 above 800: 0 of 467
fill ta01 below 200: 29 above 800: 0 of 3229
fill swv12 below 200: 19 above 800: 0 of 267
d_v2 ft10 below 200: 7 above 800: 0 of 1593
d_v2 la21 below 200: 2 above 800: 0 of 427
d_v2 ta01 below 200: 24 above 800: 0 of 2975
d_v2 swv12 below 200: 15 above 800: 0 of 248
````

</details>

PolicyB_v2 is the best method on la21 and swv12, second-best on ft10, and slightly behind `_fill` on ta01. All four solutions passed the feasibility checker. Each method was run once with seed 42, so differences of a few makespan units are not meaningful.

**Final primal gap after 60 s:**

| Instance | Gurobi | Random | Window | B `_fill` | **B `_v2`** |
|---|---|---|---|---|---|
| ft10 | **0.00 %** | 3.98 % | 0.86 % | 1.08 % | 0.65 % (936) |
| la21 | 1.53 % | 1.72 % | 1.15 % | 1.43 % | **0.67 %** (1053) |
| ta01 | **1.14 %** | 5.52 % | 1.38 % | 1.71 % | 1.79 % (1253) |
| swv12 | 41.82 % | 32.20 % | 35.46 % | 38.06 % | **31.14 %** (3938) |

Gurobi, random and window come from `benchmark_prev`, and `_fill` from `benchmark_policyB_fill`. All runs used identical settings.

**`_fill` vs. `_v2` per instance:**

| | ft10 | la21 | ta01 | swv12 |
|---|---|---|---|---|
| Primal gap | 1.08 → **0.65 %** | 1.43 → **0.67 %** | **1.71** → 1.79 % | 38.06 → **31.14 %** |
| Iterations | 1700 → 1593 | 467 → 427 | 3229 → 2974 | 267 → 248 |
| Median subproblem time | 0.016 → 0.017 s | 0.018 → 0.020 s | 0.015 → 0.014 s | 0.077 → 0.112 s |
| Share hitting the time limit | 0 → 0 % | 4.7 → 5.6 % | 0 → 0 % | 10.4 → 10.1 % |
| Fallback iterations | 1189 → 1112 | 0 → 0 | 0 → 0 | 0 → 0 |
| BB improvement rate (v2) | 6/36 = **16.7 %** | 6/149 = 4.0 % | 10/158 = **6.3 %** | 56/124 = **45.2 %** |
| CB improvement rate (`_fill`) | 3/53 = 5.7 % | 7/117 = 6.0 % | 8/688 = 1.2 % | 9/67 = 13.4 % |
| M / J / TW rates (v2) | 1.6 / 1.6 / 1.0 % | 6.8 / 5.2 / 2.2 % | 0.5 / 0.5 / 0.2 % | 19.0 / 19.5 / 4.9 % |
| M / J / TW rates (`_fill`) | 1.2 / 1.6 / 1.2 % | 4.3 / 1.7 / 4.3 % | 0.4 / 0.7 / 0.4 % | 7.5 / 9.0 / 4.5 % |

**What the numbers show**
- **BB is the most productive type.** On three of four instances it has the highest improvement rate, 2–5 times higher than CB. On la21, M is slightly ahead (6.8 % vs. 4.0 %).
- **But BB is used far less than the cycle intends.** It gets every second slot, yet BB iterations were 50 % on swv12, 35 % on la21, 5 % on ta01 and 2 % on ft10. The cause is the one I mentioned earlier: all BB candidates produce the same release set. After one non-improving BB iteration, BB stays tabu until the next improvement. On swv12, improvements come often and clear the tabu list, so BB almost reaches its intended share. On ta01 and ft10 it rarely does, which probably explains why v2 doesn't gain there.
- **ft10 still gets stuck in the fallback** in about 70 % of iterations (1112 of 1593). The fixed set of k lowest-slack operations repeats there.

**Budget check (test 4):**
- **Above the maximum (800 free y):** 0 iterations in both variants. The budget n is never exceeded either.
- **Below the minimum (200 free y), v2 vs. `_fill`:**

  | Instance | v2 | `_fill` |
  |---|---|---|
  | ft10 | 7 of 1593 (0.44 %) | 6 of 1701 (0.35 %) |
  | la21 | 2 of 427 (0.47 %) | 1 of 467 (0.21 %) |
  | ta01 | 24 of 2975 (0.81 %) | 29 of 3229 (0.90 %) |
  | swv12 | 15 of 248 (6.0 %) | 19 of 267 (7.1 %) |

  So v2 is minimally worse on ft10 and la21 (1 extra iteration each) and better on ta01 and swv12. Strictly, "no worse than `_fill`" is therefore not met everywhere, but the differences are single iterations.
- **Use of the budget:** the median ratio of free y to budget is the same in both (0.99; swv12 0.96). The per-type shares below the target n are also similar (about 77–100 %). This is the usual small undershoot of the fill logic.

**Changes**
- **`src/structure_based.jl`:**
  - `_border_ops`, `_bb_border_list` and `bb_candidates` implement the BB neighborhood. The N5 reasoning is in the docstring.
  - New constant `POLICY_B_V2_CYCLE` for the weighted rotation.
  - `policyB_select` has a new `cycle` keyword, with the old round-robin as default. It also returns `n_border_ops`.
  - `StructuralPolicyState` has a new `cycle` field. New function `policyB_v2_selector()`.
  - The log has a new column `n_border_ops`, `missing` for types other than BB.
- **`src/JSSPLab.jl`:** export `policyB_v2_selector`.
- **`scripts/benchmark_window.jl`:** register `PolicyB_StructureBased_v2`.
- **`test/runtests.jl`:** tests for border logic, candidates, rotation, determinism, budget and feasibility. All 819 pass.
- `_fill` and the original variant are unchanged in behaviour. I checked this side by side against the saved file on ft10 and la21.

**Commands**
- Alone, from Julia: `random_fao(inst; select_free = policyB_v2_selector())`
- In the benchmark:
  ```bash
  julia --project=. scripts/benchmark_window.jl --methods=PolicyB_StructureBased_v2 --out=benchmark_policyB_v2 --reuse=benchmark_prev
  ```

Results are in `results/benchmark_policyB_v2/`: `comparison.csv`, `anytime.png`, `median_sub_time.png`, `runs.csv`, `traces.csv` and `policyB_log.csv`.

## Prompt 7 (2026-11-23 13:00 UTC)

````text
# Task: Implement `PolicyB_v3` — fix BB candidate diversity (single change on top of v2)

## Context
`src/structure_based.jl` contains `PolicyB_StructureBased_v2`. It has:
- the block-border neighborhood BB,
- the fixed rotation BB → M → BB → TW → BB → J,
- M, J and TW from `_fill`, plus the shared fill, tabu and fallback logic.

**Problem found in the v2 benchmark:** all BB candidates produce the same released set. Candidate i only changes the cyclic starting block. But each block contributes just 2–4 border operations (median 8–12 in total across about 3 blocks), so the borders of all blocks always fit into the budget, and every candidate ends up identical. After one non-improving BB iteration, BB stays tabu until the next improvement. BB therefore got only 2% of iterations on ft10 and 5% on ta01, instead of the intended 50%.

Implement **`PolicyB_v3`**, which changes **only how BB candidates are built**. Everything else must stay identical to v2: rotation, M/J/TW, budget, fill, tabu, fallback and logging format. Keep `_fill` and `_v2` unchanged and runnable.

## Step 0: Read first
Read the v2 implementation in `src/structure_based.jl`. Identify:
- the BB candidate construction,
- the border-operation helper,
- the block ranking,
- the "CB-style" machine-neighbor expansion from the original CB type (alternating before/after along the machine sequence),
- the shared fill function,
- how variants are selected and registered.

Reuse all of them; do not duplicate logic. If a function needs to support both v2 and v3, add a keyword argument whose default keeps v2's behavior.

## The change: new BB candidate list
Let the critical blocks (length ≥ 2) be ranked `b_1, …, b_B` exactly as in v2: `score(b) = Σ p_o` descending, ties broken by lowest machine index, then earliest position. Border operations are defined as in v2: all operations if `L ≤ 3`, otherwise the first two and the last two.

BB now has **B + 1 candidates**, tried in this order:

**Candidate 0: all borders** (same as v2's candidate 1)
1. Add the border operations of `b_1, …, b_B` in rank order, skipping any block whose borders would push `n_free_y` above the budget maximum.
2. Apply the shared slack fill up to the iteration's budget target.

**Candidate i, for i = 1…B: single-block focus**
1. Add only the border operations of `b_i`.
2. **Machine-neighbor expansion:** on `b_i`'s machine, add operations alternately outward from the block: the operation directly before the block's first operation, the one directly after its last operation, two before, two after, and so on. Skip operations already in the set. Stop when the budget target in `n_free_y` is reached, the next operation would exceed the budget maximum, or the machine sequence is exhausted on both sides. Reuse the original CB expansion helper if it exists.
3. If the target isn't reached yet, apply the shared slack fill.

**Common rules:**
- Return every set sorted (canonical form), as before.
- **Duplicates:** if a candidate's final set equals an earlier candidate's set from the same iteration, skip it. This can happen, e.g. with B = 1.
- **Tabu:** unchanged. Try the candidates in order 0, 1, …, B, return the first one not in the tabu list, and continue with the next type in the rotation only if all BB candidates are tabu.
- **No blocks (B = 0):** BB has no candidates and behaves exactly as in v2.

**Logging:** keep `type = "BB"`. Set `candidate` to `"all borders (B blocks)"` for candidate 0 and `"block i borders + machine nbrs (M<m>, L ops)"` for candidate i. Keep `n_border_ops` as the number of border operations before expansion and fill. Add a column `bb_candidate_index` (0…B), left empty or `missing` for the other types.

## Integration
- Register the variant as **`PolicyB_StructureBased_v3`**, using the same mechanism as v2.
- Benchmark under identical controlled conditions (same instances, initial solution, time limits, Gurobi configuration and budget range), with the same output files and formats.
- Include `_v2` in the same benchmark run for a direct comparison.
- No LLM calls at runtime.

## Tests
1. **Distinctness:** on a schedule with ≥ 2 critical blocks, the BB candidates of one iteration produce pairwise different released sets, after duplicate removal.
2. **Candidate i content:** it contains all border operations of `b_i`, and its expansion operations lie on `b_i`'s machine, adjacent to the block, in alternating before/after order.
3. **Candidate 0** is identical to v2's BB set for the same incumbent and budget.
4. **Tabu progression:** with the incumbent fixed and no improvements, successive BB slots return candidates 0, 1, 2, …, B. Only after that do BB slots fall through to the next type.
5. **Determinism:** two runs with identical inputs produce identical sets.
6. **Budget:** per type, the share of iterations below the minimum and above the maximum `n_free_y`. Report it next to v2's.
7. **Feasibility:** all final solutions pass the independent validator.

## Deliverable
Report:
- the changed functions, with one sentence each,
- the run command,
- test results,
- a v2 vs. v3 table per instance:
  - final primal gap,
  - primal integral over 60 s (mean gap over the time grid),
  - iterations,
  - share of iterations per type (BB/M/J/TW/fallback),
  - BB improvement rate, split into candidate 0 vs. candidates 1…B,
  - fallback iterations,
  - iteration of the last improvement.
````

### Agent

I'll read the current BB/CB code and the relevant parts of `policyB_select` first:

**Tool: Bash** (Locate Policy B functions and variant plumbing)
````sh
cd "/Users/larshansmeier/Repos/OR Lab B" && grep -n "function \|^const\|^_border\|policyB_v2_selector\|cycle\|n_border" src/structure_based.jl | head -60
````

<details><summary>Tool-Ausgabe</summary>

````
29:# Variant PolicyB_v2 (policyB_v2_selector, "PolicyB_StructureBased_v2"): as the fill
31:# bb_candidates) and the round-robin by the fixed cycle BB → M → BB → TW → BB → J.
40:const Op = Tuple{Int,Int}
41:const POLICY_B_TYPES = (:CB, :M, :J, :TW)
43:const POLICY_B_V2_CYCLE = (:BB, :M, :BB, :TW, :BB, :J)
58:function _successors(inst::JSSPInstance, msucc::Dict{Op,Op}, o::Op)
73:function compute_structural_features(inst::JSSPInstance, incumbent::Schedule)
129:function _fill_trim(R::Vector{Op}, k::Int, F::StructuralFeatures, slack_order::Vector{Op})
144:function _min_slack_window(seq::Vector{Op}, len::Int, F::StructuralFeatures)
157:function cb_candidates(inst::JSSPInstance, F::StructuralFeatures, k0::Int)
164:        build = function (k)
189:function m_candidates(inst::JSSPInstance, F::StructuralFeatures, k0::Int)
195:        build = function (k)
216:function j_candidates(inst::JSSPInstance, F::StructuralFeatures, k0::Int)
221:        build = function (k)
243:function tw_candidates(inst::JSSPInstance, F::StructuralFeatures, k0::Int)
254:_border_ops(b::Vector{Op}) = length(b) <= 3 ? copy(b) : [b[1], b[2], b[end-1], b[end]]
260:function _bb_border_list(ranked::Vector{Vector{Op}}, i::Int, n_free_y::Union{Nothing,Int},
278:    bb_candidates(inst, F, k; n_free_y = nothing, pairs_of = nothing) -> ranked Vector of (id, build, n_border)
288:function bb_candidates(inst::JSSPInstance, F::StructuralFeatures, k0::Int;
300:const _CANDIDATES = Dict(:CB => cb_candidates, :M => m_candidates,
311:function _release_set(build, k::Int, F::StructuralFeatures, slack_order::Vector{Op},
324:    policyB_select(inst, F, k, type_index, tabu; n_free_y = nothing, cycle = POLICY_B_TYPES)
325:        -> (type, candidate_id, R, n_border_ops)
327:Tries the types of `cycle` in order starting at `cycle[type_index]` (cyclically, at most
[… gekürzt, vollständig im Rohlog]
````

</details>

**Tool: Bash** (Implement PolicyB_v3 BB candidates and register)
````sh
cd "/Users/larshansmeier/Repos/OR Lab B" && cp src/structure_based.jl /private/tmp/claude-501/-Users-larshansmeier-Repos-OR-Lab-B/c95e0280-db5e-4c2e-8f4e-1aab41d4fc08/scratchpad/structure_based_v2.jl && python3 - <<'EOF'
p='src/structure_based.jl'
s=open(p).read()
rep=[
("""# bb_candidates) and the round-robin by the fixed cycle BB → M → BB → TW → BB → J.""",
"""# bb_candidates) and the round-robin by the fixed cycle BB → M → BB → TW → BB → J.
# Variant PolicyB_v3 (policyB_v3_selector, "PolicyB_StructureBased_v3"): as v2, only the
# BB candidates differ – candidate 0 = all borders (v2), candidate i = borders of block i
# expanded along its machine (single-block focus), so BB has B + 1 distinct sets."""),
# expansion helper + CB refactor
('''"""
    cb_candidates(inst, F, k) -> ranked Vector of (id, build)''',
'''"""
Operations of `seq` alternately outward from the block at positions `s:e`: one before,
one after, two before, two after, … (CB expansion; also used by BB in PolicyB_v3).
"""
function _expansion_order(seq::Vector{Op}, s::Int, e::Int)
    order = Op[]
    d = 1
    while s - d >= 1 || e + d <= length(seq)
        s - d >= 1 && push!(order, seq[s-d])
        e + d <= length(seq) && push!(order, seq[e+d])
        d += 1
    end
    return order
end

"""
    cb_candidates(inst, F, k) -> ranked Vector of (id, build)'''),
('''            R = copy(b)
            d = 1
            while length(R) < k && (s - d >= 1 || e + d <= length(seq))
                s - d >= 1 && length(R) < k && push!(R, seq[s-d])
                e + d <= length(seq) && length(R) < k && push!(R, seq[e+d])
                d += 1
            end
            R''',
'''            R = copy(b)
            for o in _expansion_order(seq, s, e)
                length(R) >= k && break
                push!(R, o)
            end
            R'''),
# BB candidates
('''then earliest position); candidate i walks the blocks cyclically from the i-th ranked block,
skipping blocks whose borders would exceed the y budget, and is then filled by slack.
"""
function bb_candidates(inst::JSSPInstance, F::StructuralFeatures, k0::Int;
                       n_free_y::Union{Nothing,Int} = nothing, pairs_of = nothing)
    p = inst.ptime
    score = [sum(p[o...] for o in b) for b in F.blocks]
    ranked = F.blocks[sort(1:length(F.blocks); by = i -> (-score[i], i))]
    B = length(ranked)
    return map(1:B) do i
        borders = _bb_border_list(ranked, i, n_free_y, pairs_of)
        ("borders from block $i (of $B)", k -> copy(borders), length(borders))
    end
end''',
'''then earliest position); candidate i walks the blocks cyclically from the i-th ranked block,
skipping blocks whose borders would exceed the y budget, and is then filled by slack.

`single_focus = true` (PolicyB_v3): B + 1 candidates `(id, build, n_border, index)` –
index 0 = all borders in rank order (as v2's first candidate); index i = only the borders
of the i-th ranked block, expanded alternately outward along its machine sequence
(`_expansion_order`) until the y budget is reached, the next operation would exceed it or
the sequence is exhausted; all are then filled by slack.
"""
function bb_candidates(inst::JSSPInstance, F::StructuralFeatures, k0::Int;
                       n_free_y::Union{Nothing,Int} = nothing, pairs_of = nothing,
                       single_focus::Bool = false)
    p = inst.ptime
    score = [sum(p[o...] for o in b) for b in F.blocks]
    ranked = F.blocks[sort(1:length(F.blocks); by = i -> (-score[i], i))]
    B = length(ranked)
    single_focus || return map(1:B) do i
        borders = _bb_border_list(ranked, i, n_free_y, pairs_of)
        ("borders from block $i (of $B)", k -> copy(borders), length(borders))
    end
    B == 0 && return []
    all_b = _bb_border_list(ranked, 1, n_free_y, pairs_of)
    cands = Any[("all borders ($B blocks)", k -> copy(all_b), length(all_b), 0)]
    for i in 1:B
        b = ranked[i]
        m = inst.machine[b[1]...]
        seq = F.seqs[m]
        s = findfirst(==(b[1]), seq)
        R = _border_ops(b)
        n_border = length(R)
        free = union(Set{Tuple{Op,Op}}(), (pairs_of[o] for o in R)...)
        for o in _expansion_order(seq, s, s + length(b) - 1)
            n_free_y !== nothing && length(free) >= n_free_y && break     # target reached
            new_free = union(free, pairs_of[o])
            n_free_y !== nothing && length(new_free) > n_free_y && break  # would exceed
            push!(R, o)
            free = new_free
        end
        push!(cands, ("block $i borders + machine nbrs (M$m, $(length(b)) ops)",
                      k -> copy(R), n_border, i))
    end
    return cands
end'''),
# select
('''    policyB_select(inst, F, k, type_index, tabu; n_free_y = nothing, cycle = POLICY_B_TYPES)
        -> (type, candidate_id, R, n_border_ops)''',
'''    policyB_select(inst, F, k, type_index, tabu; n_free_y = nothing, cycle = POLICY_B_TYPES,
                   bb_focus = false) -> (type, candidate_id, R, n_border_ops, bb_candidate_index)'''),
('''`_release_set`). `n_border_ops` = border operations before fill (BB only, else `missing`).
"""''', '''`_release_set`). `n_border_ops` = border operations before fill (BB only, else `missing`);
`bb_focus` selects the PolicyB_v3 BB candidates (`bb_candidates(...; single_focus = true)`),
whose index is returned as `bb_candidate_index` (else `missing`). Within a type, a set
equal to an earlier candidate's set is skipped (it has the same tabu status anyway).
"""'''),
('''                        n_free_y::Union{Nothing,Int} = nothing, cycle = POLICY_B_TYPES)''',
 '''                        n_free_y::Union{Nothing,Int} = nothing, cycle = POLICY_B_TYPES,
                        bb_focus::Bool = false)'''),
('''        cands = typ == :BB ? bb_candidates(inst, F, k; n_free_y, pairs_of) :
                             _CANDIDATES[typ](inst, F, k)
        for c in cands
            R = _release_set(c[2], k, F, slack_order, n_free_y, pairs_of)
            R in tabu || return (typ, c[1], R, length(c) >= 3 ? c[3] : missing)
        end
    end
    R = _release_set(kk -> slack_order[1:kk], k, F, slack_order, n_free_y, pairs_of)
    return (:fallback, "smallest slack", R, missing)''',
'''        cands = typ == :BB ? bb_candidates(inst, F, k; n_free_y, pairs_of, single_focus = bb_focus) :
                             _CANDIDATES[typ](inst, F, k)
        seen = Set{Vector{Op}}()
        for c in cands
            R = _release_set(c[2], k, F, slack_order, n_free_y, pairs_of)
            R in seen && continue                     # duplicate of an earlier candidate
            push!(seen, R)
            R in tabu || return (typ, c[1], R, length(c) >= 3 ? c[3] : missing,
                                 length(c) >= 4 ? c[4] : missing)
        end
    end
    R = _release_set(kk -> slack_order[1:kk], k, F, slack_order, n_free_y, pairs_of)
    return (:fallback, "smallest slack", R, missing, missing)'''),
# state
('''    cycle::Tuple                   # type rotation (POLICY_B_TYPES or POLICY_B_V2_CYCLE)
end
StructuralPolicyState(; fill_budget::Bool = false, cycle::Tuple = POLICY_B_TYPES) =
    StructuralPolicyState(Set{Vector{Op}}(), nothing, NamedTuple[], fill_budget, cycle)''',
'''    cycle::Tuple                   # type rotation (POLICY_B_TYPES or POLICY_B_V2_CYCLE)
    bb_focus::Bool                 # PolicyB_v3 BB candidates (see bb_candidates)
end
StructuralPolicyState(; fill_budget::Bool = false, cycle::Tuple = POLICY_B_TYPES,
                      bb_focus::Bool = false) =
    StructuralPolicyState(Set{Vector{Op}}(), nothing, NamedTuple[], fill_budget, cycle, bb_focus)'''),
('''policyB_selector(; fill_budget::Bool = false, cycle::Tuple = POLICY_B_TYPES) =
    StructuralPolicyState(; fill_budget, cycle)''',
'''policyB_selector(; fill_budget::Bool = false, cycle::Tuple = POLICY_B_TYPES,
                 bb_focus::Bool = false) = StructuralPolicyState(; fill_budget, cycle, bb_focus)'''),
('''policyB_v2_selector() = policyB_selector(fill_budget = true, cycle = POLICY_B_V2_CYCLE)''',
'''policyB_v2_selector() = policyB_selector(fill_budget = true, cycle = POLICY_B_V2_CYCLE)

"""
    policyB_v3_selector()

PolicyB_v3: PolicyB_v2 with diverse BB candidates – all borders, then each block's borders
expanded along its machine (B + 1 distinct sets instead of one).
"""
policyB_v3_selector() = policyB_selector(fill_budget = true, cycle = POLICY_B_V2_CYCLE,
                                         bb_focus = true)'''),
('''    typ, id, R, n_border = policyB_select(inst, F, k, mod(iter, length(st.cycle)) + 1, st.tabu;
                                          n_free_y = st.fill_budget ? n_free_y : nothing,
                                          cycle = st.cycle)''',
'''    typ, id, R, n_border, bb_idx = policyB_select(inst, F, k, mod(iter, length(st.cycle)) + 1,
                                                  st.tabu; n_free_y = st.fill_budget ? n_free_y : nothing,
                                                  cycle = st.cycle, bb_focus = st.bb_focus)'''),
('''                   n_tabu = length(st.tabu), n_border_ops = n_border))''',
 '''                   n_tabu = length(st.tabu), n_border_ops = n_border,
                   bb_candidate_index = bb_idx))'''),
]
for a,b in rep:
    assert s.count(a)==1, a[:70]; s=s.replace(a,b)
open(p,'w').write(s)

p='src/JSSPLab.jl'; s=open(p).read()
a="policyB_v2_selector, policyB_log,"; assert s.count(a)==1
s=s.replace(a,"policyB_v2_selector, policyB_v3_selector, policyB_log,"); open(p,'w').write(s)

p='scripts/benchmark_window.jl'; s=open(p).read()
rep=[
('''"PolicyB_StructureBased_fill", "PolicyB_StructureBased_v2"]
const FAO_METHODS''', '''"PolicyB_StructureBased_fill", "PolicyB_StructureBased_v2",
                 "PolicyB_StructureBased_v3"]
const FAO_METHODS'''),
('''                     "PolicyB_StructureBased_v2"]''', '''                     "PolicyB_StructureBased_v2", "PolicyB_StructureBased_v3"]'''),
('''                   "PolicyB_StructureBased_v2" => (:teal, :solid))''',
 '''                   "PolicyB_StructureBased_v2" => (:teal, :solid),
                   "PolicyB_StructureBased_v3" => (:olive, :solid))'''),
('''        st = method == "PolicyB_StructureBased_v2" ? policyB_v2_selector() :''',
 '''        st = method == "PolicyB_StructureBased_v2" ? policyB_v2_selector() :
             method == "PolicyB_StructureBased_v3" ? policyB_v3_selector() :'''),
]
for a,b in rep:
    assert s.count(a)==1, a[:70]; s=s.replace(a,b)
open(p,'w').write(s)
print("ok")
EOF
````

<details><summary>Tool-Ausgabe</summary>

````
ok
````

</details>

I'll check that the original variant, `_fill` and v2 still produce exactly the same release sets as the saved previous version. That also covers the CB refactor.

**Tool: Bash** (Verify default/fill/v2 unchanged after v3 changes)
````sh
cd "/Users/larshansmeier/Repos/OR Lab B" && SP=/private/tmp/claude-501/-Users-larshansmeier-Repos-OR-Lab-B/c95e0280-db5e-4c2e-8f4e-1aab41d4fc08/scratchpad && julia --project=. -e "
include(\"src/JSSPLab.jl\"); using .JSSPLab
module P2; using ..JSSPLab; import ..JSSPLab: policyA_k; include(\"$SP/structure_based_v2.jl\"); end
for name in (\"ft10\", \"la21\", \"swv12\"), (label, mk_new, mk_old) in (
        (\"default\", () -> policyB_selector(), () -> P2.policyB_selector()),
        (\"fill\", () -> policyB_selector(fill_budget = true), () -> P2.policyB_selector(fill_budget = true)),
        (\"v2\", policyB_v2_selector, P2.policyB_v2_selector))
    inst = load_jsplib(name); new, old = mk_new(), mk_old(); same = Ref(true)
    f = (i, c, h, r, n) -> (a = Set(new(i, c, h, r, n)); same[] &= a == Set(old(i, c, h, r, n)); collect(a))
    res = random_fao(inst; time_limit = 5, select_free = f, ub = makespan(inst, initial_schedule(inst)))
    println(rpad(name, 6), rpad(label, 8), \"identical to saved version in all \", length(res.iterations), \" iterations: \", same[])
end
" 2>&1 | grep -v "^Set\|^Academic"
````

<details><summary>Tool-Ausgabe</summary>

````
ft10  default identical to saved version in all 264 iterations: true
ft10  fill    identical to saved version in all 114 iterations: true
ft10  v2      identical to saved version in all 93 iterations: true
la21  default identical to saved version in all 172 iterations: true
la21  fill    identical to saved version in all 21 iterations: true
la21  v2      identical to saved version in all 57 iterations: true
swv12 default identical to saved version in all 7 iterations: true
swv12 fill    identical to saved version in all 6 iterations: true
swv12 v2      identical to saved version in all 14 iterations: true
````

</details>

The original variant, `_fill` and v2 are unchanged on all three instances. Now the v3 tests:

**Tool: Edit** `/Users/larshansmeier/Repos/OR Lab B/test/runtests.jl`
````diff
-         # in the loop: feasible, ≤ start, round-robin CB → M → J → TW, deterministic
+         # PolicyB_v3: diverse BB candidates (ft10 start solution has 3 critical blocks)
+         ft10 = load_jsplib("ft10")
+         s10 = initial_schedule(ft10)
+         F = compute_structural_features(ft10, s10)
+         B = length(F.blocks)
+         @test B >= 2
+         n = 337
+         k0 = JSSPLab.policyA_k(ft10, n)
+         slack_order = sort(operations(ft10); by = o -> (F.slack[o...], o))
+         pairs_of = Dict(o => Tuple{Op,Op}[] for o in operations(ft10))
+         for (a, b) in machine_pairs(ft10)
+             push!(pairs_of[a], (a, b)); push!(pairs_of[b], (a, b))
+         end
+         rel(c) = JSSPLab._release_set(c[2], k0, F, slack_order, n, pairs_of)
+         c3 = JSSPLab.bb_candidates(ft10, F, k0; n_free_y = n, pairs_of, single_focus = true)
+         c2 = JSSPLab.bb_candidates(ft10, F, k0; n_free_y = n, pairs_of)
+         @test length(c3) == B + 1 && [c[4] for c in c3] == 0:B
+         @test length(unique(rel.(c3))) == B + 1                       # 1. pairwise distinct
+         @test rel(c3[1]) == rel(c2[1])                                # 3. candidate 0 == v2
+         p10 = ft10.ptime
+         ranked = F.blocks[sort(1:B; by = i -> (-sum(p10[o...] for o in F.blocks[i]), i))]
+         for i in 1:B                                                   # 2. candidate i content
+             b = ranked[i]; bo = JSSPLab._border_ops(b)
+             seq = F.seqs[ft10.machine[b[1]...]]
+             s = findfirst(==(b[1]), seq)
+             raw = c3[i+1][2](k0)
+             @test raw[1:length(bo)] == bo && c3[i+1][3] == length(bo)
+             @test raw[length(bo)+1:end] ==
+                   JSSPLab._expansion_order(seq, s, s + length(b) - 1)[1:length(raw)-length(bo)]
[… gekürzt, vollständig im Rohlog]
````

**Tool: Bash** (Run test suite with v3 tests)
````sh
cd "/Users/larshansmeier/Repos/OR Lab B" && caffeinate -i julia --project=. test/runtests.jl 2>&1 | grep -v "^Set\|^Academic" | tail -30
````

<details><summary>Tool-Ausgabe</summary>

````
The file /Users/larshansmeier/Repos/OR Lab B/test/runtests.jl has been updated successfully.
````

</details>

<details><summary>Tool-Ausgabe</summary>

````
  Expression: [r.bb_candidate_index for r = bb_slots[1:B + 1]] == 0:B
   Evaluated: Union{Missing, Int64}[0, 2, 3, missing] == 0:3
  Stacktrace:
   [1] top-level scope
     @ ~/Repos/OR Lab B/test/runtests.jl:21
   [2] macro expansion
     @ ~/.julia/juliaup/julia-1.13.4+0.aarch64.apple.darwin14/Julia-1.13.app/Contents/Resources/julia/share/julia/stdlib/v1.13/Test/src/Test.jl:1967 [inlined]
   [3] macro expansion
     @ ~/Repos/OR Lab B/test/runtests.jl:187 [inlined]
   [4] macro expansion
     @ ~/.julia/juliaup/julia-1.13.4+0.aarch64.apple.darwin14/Julia-1.13.app/Contents/Resources/julia/share/julia/stdlib/v1.13/Test/src/Test.jl:1967 [inlined]
   [5] macro expansion
     @ ~/Repos/OR Lab B/test/runtests.jl:326 [inlined]
   [6] macro expansion
     @ ~/.julia/juliaup/julia-1.13.4+0.aarch64.apple.darwin14/Julia-1.13.app/Contents/Resources/julia/share/julia/stdlib/v1.13/Test/src/Test.jl:758 [inlined]
Test Summary:                          | Pass  Fail  Total     Time
JSSPLab                                |  835     2    837  1m12.6s
  Reading                              |    5            5     0.4s
  Start solution & checker             |    4            4     0.2s
  Checker detects errors               |    2            2     0.0s
  JSPLIB                               |  342          342     0.1s
  MIP model (Gurobi)                   |   10           10     1.7s
  Random Fix-and-Optimize              |   47           47    37.1s
  Reference neighbourhood window_free  |   26           26     5.2s
  Policy B (structural neighbourhoods) |  294     2    296    27.7s
[… gekürzt, vollständig im Rohlog]
````

</details>

**Tool: Bash** (Diagnose skipped BB candidate 1)
````sh
cd "/Users/larshansmeier/Repos/OR Lab B" && julia --project=. -e '
include("src/JSSPLab.jl"); using .JSSPLab
ft10 = load_jsplib("ft10"); s10 = initial_schedule(ft10)
st = policyB_v3_selector(); hist = NamedTuple[]; Rs = []
for it in 0:20
    st(ft10, s10, hist, nothing, 337); push!(Rs, st.last_R); push!(hist, (improved = false,))
end
for (i, r) in enumerate(st.log[1:12]); println(r.iteration, " ", rpad(r.type, 4), " ", rpad(r.candidate, 50), " idx=", r.bb_candidate_index); end
F = compute_structural_features(ft10, s10)
n = 337; k0 = JSSPLab.policyA_k(ft10, n)
slack_order = sort(operations(ft10); by = o -> (F.slack[o...], o))
pairs_of = Dict(o => Tuple{Tuple{Int,Int},Tuple{Int,Int}}[] for o in operations(ft10))
for (a, b) in machine_pairs(ft10); push!(pairs_of[a], (a, b)); push!(pairs_of[b], (a, b)); end
c3 = JSSPLab.bb_candidates(ft10, F, k0; n_free_y = n, pairs_of, single_focus = true)
cand1 = JSSPLab._release_set(c3[2][2], k0, F, slack_order, n, pairs_of)
println("BB candidate 1 set == M set of iteration 2: ", cand1 == Rs[2], "  (", c3[2][1], ")")
' 2>&1 | grep -v "^Set\|^Academic"
````

<details><summary>Tool-Ausgabe</summary>

````
1 BB   all borders (3 blocks)                             idx=0
2 M    machine 8                                          idx=missing
3 BB   block 2 borders + machine nbrs (M1, 4 ops)         idx=2
4 TW   window 3 (r = 0)                                   idx=missing
5 BB   block 3 borders + machine nbrs (M9, 3 ops)         idx=3
6 J    job 6                                              idx=missing
7 M    machine 1                                          idx=missing
8 M    machine 9                                          idx=missing
9 TW   window 1 (r = 0)                                   idx=missing
10 TW   window 2 (r = 0)                                   idx=missing
11 J    job 2                                              idx=missing
12 J    job 8                                              idx=missing
BB candidate 1 set == M set of iteration 2: false  (block 1 borders + machine nbrs (M8, 10 ops))
````

</details>

**Tool: Bash** (Adjust v3 tests for duplicates and rerun)
````sh
cd "/Users/larshansmeier/Repos/OR Lab B" && python3 - <<'EOF'
p='test/runtests.jl'; s=open(p).read()
rep=[
('''        @test length(c3) == B + 1 && [c[4] for c in c3] == 0:B
        @test length(unique(rel.(c3))) == B + 1                       # 1. pairwise distinct''',
'''        @test length(c3) == B + 1 && [c[4] for c in c3] == 0:B
        sets3 = rel.(c3)
        # 1. after duplicate removal (first occurrence kept) the sets are pairwise distinct;
        #    here block 1 covers all of machine 8, so its focus set equals candidate 0's
        distinct_idx = [c[4] for (j, c) in enumerate(c3) if !(sets3[j] in sets3[1:j-1])]
        @test length(distinct_idx) >= 2 && allunique(sets3[distinct_idx .+ 1])'''),
('''        @test [r.bb_candidate_index for r in bb_slots[1:B+1]] == 0:B
        @test all(r -> r.type != "BB", bb_slots[B+2:end])''',
'''        nd = length(distinct_idx)
        @test [r.bb_candidate_index for r in bb_slots[1:nd]] == distinct_idx
        @test all(r -> r.type != "BB", bb_slots[nd+1:end])'''),
]
for a,b in rep:
    assert s.count(a)==1, a[:60]; s=s.replace(a,b)
open(p,'w').write(s)
EOF
caffeinate -i julia --project=. test/runtests.jl 2>&1 | grep -v "^Set\|^Academic" | tail -3
````

<details><summary>Tool-Ausgabe</summary>

````
Test Summary: | Pass  Total     Time
JSSPLab       |  837    837  1m12.3s
````

</details>

**Tool: Bash** (Benchmark PolicyB v2 and v3 together)
````sh
cd "/Users/larshansmeier/Repos/OR Lab B" && julia --project=. scripts/benchmark_window.jl --methods=PolicyB_StructureBased_v2,PolicyB_StructureBased_v3 --out=benchmark_policyB_v3 --reuse=benchmark_prev 2>&1 | grep -v "^Set\|^Academic"
````

<details><summary>Tool-Ausgabe</summary>

````
Command running in background with ID: bmk26uyey. Output is being written to: /private/tmp/claude-501/-Users-larshansmeier-Repos-OR-Lab-B/c95e0280-db5e-4c2e-8f4e-1aab41d4fc08/tasks/bmk26uyey.output. You will be notified when it completes — do not poll that file or sleep while waiting. Read the file only if the user asks for progress, or if you need a line it prints before you can go on, such as a server's ready line or port.
Session cwd remains /Users/larshansmeier/Repos/OR Lab B; directory changes made by the backgrounded command do not apply to subsequent commands.
````

</details>

While the benchmark runs, I'll prepare the evaluation script for the v2 vs. v3 table, including the primal integral and the BB improvement rate split into candidate 0 vs. 1…B:

**Tool: Write** `/private/tmp/claude-501/-Users-larshansmeier-Repos-OR-Lab-B/c95e0280-db5e-4c2e-8f4e-1aab41d4fc08/scratchpad/compare_v2_v3.py` (54 Zeilen)

<details><summary>Tool-Ausgabe</summary>

````
File created successfully at: /private/tmp/claude-501/-Users-larshansmeier-Repos-OR-Lab-B/c95e0280-db5e-4c2e-8f4e-1aab41d4fc08/scratchpad/compare_v2_v3.py (file state is current in your context — no need to Read it back)
````

</details>

The evaluation script is ready. The benchmark (v2 + v3, about 8 min) is still running; once it finishes I'll run the evaluation and send the full report.

*2026-11-23 13:14 – Hintergrundaufgabe gemeldet: Background command "Benchmark PolicyB v2 and v3 together" completed (exit code 0)*

**Tool: Bash** (Evaluate v2 vs v3 benchmark)
````sh
cd "/Users/larshansmeier/Repos/OR Lab B" && grep -E "✓|✗|Warn|Error" /private/tmp/claude-501/-Users-larshansmeier-Repos-OR-Lab-B/c95e0280-db5e-4c2e-8f4e-1aab41d4fc08/tasks/bmk26uyey.output; ls results/benchmark_policyB_v3; python3 /private/tmp/claude-501/-Users-larshansmeier-Repos-OR-Lab-B/c95e0280-db5e-4c2e-8f4e-1aab41d4fc08/scratchpad/compare_v2_v3.py results/benchmark_policyB_v3
````

<details><summary>Tool-Ausgabe</summary>

````
ft10   PolicyB_StructureBased_v2Inc=  936  PG=0.65 %  It=1596  TL-Anteil=0.0  sub(med)=0.017 s  ✓
ft10   PolicyB_StructureBased_v3Inc=  936  PG=0.65 %  It=1562  TL-Anteil=0.0  sub(med)=0.017 s  ✓
la21   PolicyB_StructureBased_v2Inc= 1065  PG=1.82 %  It=666  TL-Anteil=0.036  sub(med)=0.015 s  ✓
la21   PolicyB_StructureBased_v3Inc= 1053  PG=0.67 %  It=1144  TL-Anteil=0.01  sub(med)=0.016 s  ✓
ta01   PolicyB_StructureBased_v2Inc= 1253  PG=1.79 %  It=3005  TL-Anteil=0.0  sub(med)=0.013 s  ✓
ta01   PolicyB_StructureBased_v3Inc= 1253  PG=1.79 %  It=2963  TL-Anteil=0.0  sub(med)=0.014 s  ✓
swv12  PolicyB_StructureBased_v2Inc= 3938  PG=31.14 %  It=248  TL-Anteil=0.101  sub(med)=0.109 s  ✓
swv12  PolicyB_StructureBased_v3Inc= 4084  PG=36.0 %  It=242  TL-Anteil=0.124  sub(med)=0.089 s  ✓
anytime.png
comparison.csv
median_sub_time.png
policyB_log.csv
runs.csv
traces.csv
== ft10
  v2: PG=0.65% inc=936 PI=0.99% it=1596 [BB=2% M=8% J=8% TW=12% fallback=70%] BB c0 6/36=16.7% | c1..B 0/0 | fallback=1115 last_impr_it=12 | <200: 7 (0.44%) >800: 0 >n: 0 feasible=true
      below 200 by type: {'J': 4, 'M': 1, 'TW': 2}
  v3: PG=0.65% inc=936 PI=0.99% it=1562 [BB=7% M=7% J=6% TW=10% fallback=70%] BB c0 6/36=16.7% | c1..B 0/79=0.0% | fallback=1087 last_impr_it=12 | <200: 5 (0.32%) >800: 0 >n: 0 feasible=true
      below 200 by type: {'J': 4, 'M': 1}
== la21
  v2: PG=1.82% inc=1065 PI=2.33% it=666 [BB=26% M=24% J=25% TW=25% fallback=0%] BB c0 6/176=3.4% | c1..B 0/0 | fallback=0 last_impr_it=156 | <200: 3 (0.45%) >800: 0 >n: 0 feasible=true
      below 200 by type: {'TW': 1, 'J': 2}
  v3: PG=0.67% inc=1053 PI=1.60% it=1144 [BB=48% M=17% J=17% TW=17% fallback=0%] BB c0 7/239=2.9% | c1..B 0/310=0.0% | fallback=0 last_impr_it=550 | <200: 7 (0.61%) >800: 0 >n: 0 feasible=true
      below 200 by type: {'J': 3, 'BB': 4}
== ta01
[… gekürzt, vollständig im Rohlog]
````

</details>

v3 brings no gain: the new single-block BB candidates (1…B) did not produce a single improvement on any instance. Every BB improvement in v3 came from candidate 0, which is the same set as v2's BB. All 8 solutions passed the feasibility checker.

**v2 vs. v3** (60 s, run together in `results/benchmark_policyB_v3/`):

| | ft10 v2 / v3 | la21 v2 / v3 | ta01 v2 / v3 | swv12 v2 / v3 |
|---|---|---|---|---|
| Final primal gap | 0.65 / 0.65 % | 1.82 / **0.67 %** | 1.79 / 1.79 % | **31.14** / 36.00 % |
| Primal integral (mean gap over 0–60 s) | 0.99 / 0.99 % | 2.33 / **1.60 %** | 2.08 / 2.08 % | **36.25** / 37.90 % |
| Iterations | 1596 / 1562 | 666 / 1144 | 3005 / 2963 | 248 / 242 |
| BB / M / J / TW / fallback share, v2 | 2 / 8 / 8 / 12 / 70 % | 26 / 24 / 25 / 25 / 0 % | 5 / 31 / 27 / 37 / 0 % | 50 / 17 / 17 / 17 / 0 % |
| BB / M / J / TW / fallback share, v3 | 7 / 7 / 6 / 10 / 70 % | 48 / 17 / 17 / 17 / 0 % | 12 / 29 / 26 / 33 / 0 % | 50 / 17 / 17 / 17 / 0 % |
| BB improvement rate, candidate 0 | 6/36 / 6/36 (16.7 %) | 6/176 (3.4 %) / 7/239 (2.9 %) | 10/158 (6.3 %) / 10/149 (6.7 %) | 56/124 (45.2 %) / 28/86 (32.6 %) |
| BB improvement rate, candidates 1…B (v3 only) | 0/79 | 0/310 | 0/212 | 0/34 |
| Fallback iterations | 1115 / 1087 | 0 / 0 | 0 / 0 | 0 / 0 |
| Iteration of last improvement | 12 / 12 | 156 / 550 | 254 / 254 | 247 / 146 |

**What the numbers show**
- **The fix works mechanically.** BB now gets far more slots: 48 % instead of 26 % on la21, 12 % instead of 5 % on ta01, 7 % instead of 2 % on ft10.
- **The extra slots are wasted.** The single-block candidates improved nothing in 635 attempts across the four instances. This fits the N5 reasoning: what helps is releasing the borders of all blocks at once. One block plus its machine neighbours doesn't.
- **On swv12, v3 is clearly worse.** Improvements happen often there and keep clearing the tabu list. Whenever candidate 0 fails, v2 hands the BB slot to M or J (about 19 % improvement rate on swv12); v3 gives it to an unproductive single-block candidate instead. Candidate 0 was also tried less often (86 vs. 124 times).
- **The la21 advantage is most likely noise.** In the previous run, v2 reached exactly the same 1053 (0.67 %) on la21. Here it got 1065. Runs are deterministic in their choices, but how many iterations fit into 60 s varies, especially when some subproblems hit the 1-s limit.
- **On ft10 and ta01 the results are identical.** ft10 makes its last improvement in iteration 12 and then sits in the fallback for 70 % of the run, in both versions.

**Budget (test 6), iterations below 200 / above 800 free y:**
- ft10: v2 7 (0.44 %), v3 5 (0.32 %)
- la21: v2 3 (0.45 %), v3 7 (0.61 %)
- ta01: v2 25 (0.83 %), v3 26 (0.88 %)
- swv12: v2 15 (6.05 %), v3 15 (6.20 %)
- Above 800, or above the iteration's budget n: 0 in every run.
- In v3, BB accounts for 4 of the cases below 200 on la21 and ta01. That happens when a single block's expansion stops early because the next operation would exceed the budget.

**Changes**
- **`src/structure_based.jl`:**
  - New helper `_expansion_order`, extracted from CB's inline expansion (alternating before/after along the machine). CB now uses it; its behaviour is unchanged.
  - `bb_candidates(...; single_focus)`: with `true`, it builds candidate 0 (all borders, identical to v2) plus candidates 1…B (one block's borders plus machine expansion within the budget).
  - `policyB_select(...; bb_focus)`: passes the variant through, skips duplicate sets within a type (this never changes the result) and returns `bb_candidate_index`.
  - `StructuralPolicyState.bb_focus` and `policyB_v3_selector()`.
  - The log has a new column `bb_candidate_index` (0…B for v3, `missing` otherwise).
- **`src/JSSPLab.jl`:** exports `policyB_v3_selector`.
- **`scripts/benchmark_window.jl`:** registers `PolicyB_StructureBased_v3`.
- **`test/runtests.jl`:** v3 tests.

**Tests:** all 837 pass.
- **Unchanged variants:** the original, `_fill` and v2 produce exactly the same release sets as the saved previous version, checked side by side on ft10, la21 and swv12.
- **Candidate 0** is identical to v2's BB set.
- **Candidate i** contains block i's border operations, followed by the machine neighbours in alternating before/after order.
- **Tabu progression:** successive BB slots run through the distinct candidates in order, then fall through to the next type.
- **Determinism, budget and feasibility** are checked in the real loop.
- **Correction to the test spec:** the candidates are not always B+1 distinct sets. On ft10's start solution, block 1 covers all 10 operations of machine 8, so its single-block set equals candidate 0 and is skipped as a duplicate. The tests now check the distinct candidates in order.

**Run command**
```bash
julia --project=. scripts/benchmark_window.jl --methods=PolicyB_StructureBased_v2,PolicyB_StructureBased_v3 --out=benchmark_policyB_v3 --reuse=benchmark_prev
```
From Julia, v3 alone: `random_fao(inst; select_free = policyB_v3_selector())`.

**Recommendation:** keep v2 as the Policy B version for the final benchmark. One alternative would be to vary the BB candidates in which border operations they combine across blocks, rather than in focusing on a single block. Given these numbers, I'd only try that if you have time left.

