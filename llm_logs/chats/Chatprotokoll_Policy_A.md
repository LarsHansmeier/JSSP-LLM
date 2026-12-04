# Chatprotokoll Policy A

- **Tool:** Claude (Chat)
- **Modell:** Claude Opus 5.5
- **Hinweis:** Manuell aus dem Chatfenster kopiert. Anhänge sind nur namentlich genannt; die zugehörigen Ergebnisordner sind nicht mehr eindeutig zuzuordnen. Teile der Prompts sind Ausgaben des Coding-Agents. Format, Überschriften und Labels wurden nachträglich bereinigt, der Wortlaut nicht.

---

## Prompt 1

Create a policy for policy A:  
Score-based release: The LLM designs a deterministic scoring function that ranks operations using  
features such as remaining work, machine load, and local waiting time. Decisions associated  
with the highest-ranked operations are released.  
Keep it rather simple and be specific when describing how this scoring function works exactly. Include weights of the different factors.  

## Response 1

Policy A: score-based release  
Idea: At each iteration, every operation gets a score between 0 and 1 from four normalized features. The k operations with the highest scores are released. Every sequencing decision that involves a released operation becomes free in the Gurobi subproblem. All other decisions stay fixed at their incumbent values. The policy contains no randomness.  

1. What “release” means in the model  
The Santos et al. (2020) model uses start times S, the makespan C_max, and binary order variables y for each pair of operations on the same machine.  

Start times and C_max are always free. They are continuous and follow from the order decisions.  
An order variable y for two operations o, o’ on machine m is released if at least one of o or o’ is in the release set R. Otherwise it is fixed to its value in the incumbent schedule.  
A released operation can therefore be moved to any position in its machine’s sequence. Operations that aren’t released keep their order relative to each other.  
2. Features (computed from the incumbent at each iteration)  
Take operation o = O_ij (job i, position j, machine μ_ij, processing time p_ij, incumbent start S_ij). Each feature is scaled to [0, 1]. If the maximum used for scaling is 0, the feature is set to 0.  

| # | Feature | Raw value | Normalized | Intuition |
|---|---|---|---|---|
| f₁ | Remaining work | RW_ij = Σ_{l ≥ j} p_il (this operation plus all later operations of job i) | RW_ij / max_i Σ_l p_il | Moving an operation that has a lot of work after it has a large effect on the makespan |
| f₂ | Machine load | L_m = Σ of all processing times on machine m = μ_ij | L_m / max_m L_m | Operations on bottleneck machines matter most |
| f₃ | Local waiting time | W_ij = S_ij − C_{i,j−1}, with C_{i,0} = 0 (how long the job waits before this operation starts) | W_ij / max_{all ops} W | Long waits show a poor machine sequence, so there is room to improve |
| f₄ | Age (anti-repetition) | t − τ_o, where t is the current iteration and τ_o the last iteration o was released (τ_o = −∞ at the start) | min(1, (t − τ_o) / T), with T = ⌈N / k⌉ | Without this, a deterministic policy would release the same set again after a failed iteration |

N is the total number of operations and k is the release size, so T is about the number of iterations needed to cycle through all operations once.  

3. Scoring function and weights  

```
score(o) = 0.35·f3 + 0.25·f1 + 0.25·f2 + 0.15·f4
```
*(Formel nach dem Kopieren rekonstruiert)*

The weights add up to 1, so scores also lie in [0, 1].  

Waiting time (0.35) gets the highest weight because it points most directly to where a schedule can still be improved.  
Remaining work and machine load (0.25 each) capture how much an operation affects the makespan.  
Age (0.15) is only for diversification. It is strong enough to break ties and avoid repeated neighborhoods, but it doesn’t override the problem-based features.  
4. Selection rule  
Compute the score for every operation.  
Sort by score in descending order. Break ties first by smaller job index i, then by smaller position j, so the result is fully deterministic.  
Release the top k operations, where k = ⌈ρ · N⌉ and ρ is taken from the common release-budget range that all policies share. Example: ρ = 0.2, bounded to [k_min, k_max].  
Set τ_o = t for every o ∈ R.  
Build the subproblem (release and fix the y variables as in Section 1), warm-start it with the incumbent, and solve it with the shared per-iteration time limit.  
If the makespan improves, replace the incumbent. Then recompute all features and go to the next iteration.  
5. Julia sketch  

````julia
function policyA_release(inc, inst, t, last_rel; ρ = 0.2, kmin = 5, kmax = 50)
    N = inst.n_ops
    k = clamp(ceil(Int, ρ * N), kmin, kmax)
    T = ceil(Int, N / k)

    maxjob  = maximum(sum(inst.p[i]) for i in 1:inst.n_jobs)
    load    = [sum(inst.p[i][j] for (i, j) in inst.ops_on[m]) for m in 1:inst.n_machines]
    maxload = maximum(load)
    W(i, j) = inc.S[i][j] - (j == 1 ? 0.0 : inc.S[i][j-1] + inst.p[i][j-1])
    maxW    = maximum(W(i, j) for (i, j) in inst.ops)

    nz(x, d) = d > 0 ? x / d : 0.0
    scored = map(inst.ops) do (i, j)
        f1 = nz(sum(inst.p[i][j:end]), maxjob)
        f2 = nz(load[inst.mach[i][j]], maxload)
        f3 = nz(W(i, j), maxW)
        f4 = min(1.0, (t - get(last_rel, (i, j), -10^9)) / T)
        (0.35f3 + 0.25f1 + 0.25f2 + 0.15f4, i, j)
    end
    sort!(scored, by = s -> (-s[1], s[2], s[3]))   # deterministic tie-break
    R = [(i, j) for (_, i, j) in scored[1:k]]
    foreach(o -> last_rel[o] = t, R)
    return R
end
````

Variable fixing: for each machine pair (o, o’), if neither o nor o’ is in R, call fix(y[o, o'], inc_y[o, o']; force = true). Otherwise leave y unfixed.  

For your report, you can say that the four weights and the parameter T are fixed design constants chosen during the LLM-assisted design phase. They are frozen before benchmarking, so the final runs make no LLM calls.  

## Prompt 2

Write a prompt for the coding agent to implement this policy into a new script score_based.jl. It should only add this policy and integrate it into the benchmarking so that it is compared with existing solutions and change nothing else. The scoring function needs to get implemented exactly as you described it here.  

## Response 2

You can paste this prompt straight into your coding agent:  

````markdown
# Task: Implement "Policy A — Score-based release" in a new file `score_based.jl` and add it to the existing benchmark

## Context
This Julia project solves the Job Shop Scheduling Problem (JSSP). It uses a JuMP/Gurobi model based on Santos et al. (2020): continuous start times, a makespan variable, and binary order variables for each pair of operations on the same machine. It also has a fix-and-optimize matheuristic. A random fix-and-optimize baseline and a benchmarking pipeline already exist. Your job is to add one new neighborhood-selection policy, Policy A, and register it in the benchmark so it is compared with the existing methods under the same conditions.

## Hard constraints
- Create exactly ONE new file: `score_based.jl`. All Policy A logic goes there.
- Change existing files ONLY as far as needed to (a) include/import `score_based.jl` and (b) register Policy A as an extra method in the benchmark, the same way the random fix-and-optimize baseline is registered.
- Do NOT change the model formulation, the feasibility checker, the initial-solution procedure, the Gurobi configuration, time limits, instances, seeds, the release-budget range, logging formats, or any existing method's behavior.
- Policy A must use the SAME interfaces as the random baseline: the same incumbent/solution structures, the same subproblem builder and variable-fixing routine, the same warm start, the same per-iteration time limit, the same acceptance/incumbent-update logic, and the same logging. Only the choice of which operations to release is different.
- The policy must be fully deterministic. No randomness and no LLM calls.
- Implement the scoring function EXACTLY as specified below. Do not change weights, features, normalizations, or tie-breaking.

## Step 0: Read before writing
Before writing code, read the codebase and find:
1. The instance data structure (jobs, operations, machine per operation, processing times).
2. The incumbent schedule structure (start times per operation).
3. How the random fix-and-optimize baseline chooses released operations, and how released operations are turned into fixed/free order variables.
4. Where the release-budget parameters (fraction ρ and/or k_min, k_max) are defined.
5. Where methods are registered and run in the benchmark.

Reuse these existing names and functions. Adapt the field names in the reference sketch below to the real codebase. Do not invent parallel data structures.

## Policy A specification (implement exactly)

### Notation
- Operation o = O_ij: job i, position j in the job's route, machine μ_ij, processing time p_ij, incumbent start time S_ij.
- N = total number of operations. t = current fix-and-optimize iteration (integer).
- k = release size, taken from the existing shared release budget: k = clamp(ceil(ρ · N), k_min, k_max), using the same ρ, k_min and k_max as the other methods.

### Meaning of "released"
- Start times and the makespan are always free.
- The order variable y for two operations o, o' on the same machine is RELEASED (left free) if at least one of o, o' is in the release set R.
- Otherwise y is FIXED to its value in the incumbent. Use the existing fixing routine if it already does this. If the existing routine uses a different release rule, add a Policy A–specific helper in `score_based.jl` and do not change the existing routine.

### Features (recompute from the CURRENT incumbent at every iteration; each normalized to [0,1])
In each normalization, if the denominator is 0, the feature is 0.

1. f1, remaining work:
   f1 = (Σ_{l ≥ j} p_il) / (max over jobs i' of Σ_l p_i'l)
   The numerator includes operation j itself.
2. f2, machine load:
   L_m = Σ of processing times of all operations on machine m.
   f2 = L_{μ_ij} / (max over m of L_m)
3. f3, local waiting time:
   W_ij = S_ij − C_{i,j−1}, where C_{i,j−1} = S_{i,j−1} + p_{i,j−1}, and C_{i,0} = 0 (for j = 1, W_ij = S_ij).
   f3 = W_ij / (max over all operations of W)
4. f4, age (anti-repetition):
   T = ceil(N / k)
   f4 = min(1, (t − τ_o) / T), where τ_o is the last iteration in which o was released.
   If o has never been released, f4 = 1 (initialize τ_o as a very large negative number).

### Score
score(o) = 0.35·f3 + 0.25·f1 + 0.25·f2 + 0.15·f4

### Selection
1. Compute the score for all N operations.
2. Sort by score descending. Break ties by smaller job index i, then smaller position j.
3. R = top k operations.
4. For every o in R, set τ_o = t.
5. Return R to the existing fix-and-optimize loop, which builds the subproblem, warm-starts with the incumbent, solves with the shared time limit, and accepts the result if the makespan improves.

### State
The release history τ is per-run state. Reset it at the start of each instance/run so that runs are independent and reproducible.

## Reference sketch (adapt field names to the codebase)
```julia
function policyA_release(inc, inst, t, last_rel; ρ, kmin, kmax)
    N = inst.n_ops
    k = clamp(ceil(Int, ρ * N), kmin, kmax)
    T = ceil(Int, N / k)

    maxjob  = maximum(sum(inst.p[i]) for i in 1:inst.n_jobs)
    load    = [sum(inst.p[i][j] for (i, j) in inst.ops_on[m]) for m in 1:inst.n_machines]
    maxload = maximum(load)
    W(i, j) = inc.S[i][j] - (j == 1 ? 0.0 : inc.S[i][j-1] + inst.p[i][j-1])
    maxW    = maximum(W(i, j) for (i, j) in inst.ops)

    nz(x, d) = d > 0 ? x / d : 0.0
    scored = map(inst.ops) do (i, j)
        f1 = nz(sum(inst.p[i][j:end]), maxjob)
        f2 = nz(load[inst.mach[i][j]], maxload)
        f3 = nz(W(i, j), maxW)
        f4 = min(1.0, (t - get(last_rel, (i, j), -10^9)) / T)
        (0.35f3 + 0.25f1 + 0.25f2 + 0.15f4, i, j)
    end
    sort!(scored, by = s -> (-s[1], s[2], s[3]))
    R = [(i, j) for (_, i, j) in scored[1:k]]
    foreach(o -> last_rel[o] = t, R)
    return R
end
```
Note the indexing conventions in the codebase (0- vs 1-based job/operation indices, how operations are keyed) and adapt the sketch to match.

## Benchmark integration
- Register Policy A as its own method, labeled "PolicyA_ScoreBased", next to the existing methods (full Gurobi model, random fix-and-optimize, and any others).
- It must run under identical controlled conditions: the same initial solution, instances, time limits, Gurobi settings, and release-budget range.
- It must produce the same outputs as the other methods (anytime incumbent trajectory, final makespan, runtime, logs) and pass every solution through the existing independent feasibility checker.

## Verification (do all of these, then report)
1. Unit-check the scoring on a tiny instance (for example, the 3-job × 3-machine example with a known feasible schedule): print f1–f4 and the score for every operation and confirm by hand that they match the formulas.
2. Determinism: run Policy A twice on the same instance with the same settings and confirm the release sets and makespan trajectories are identical.
3. Run the benchmark on at least one small instance and confirm that Policy A appears in the results, every solution passes the feasibility checker, and the results of the existing methods are unchanged.
4. Run `git diff --stat` (or list the changed files) and confirm that only `score_based.jl` is new and the edits to existing files are limited to the include line and the benchmark registration.

## Final report
List:
- each file changed or added, with a one-line reason;
- the functions you reused;
- any assumption you had to make about the codebase;
- the verification results.
````

Two things in the prompt are worth checking against your code. Section 1 of the spec releases an order variable if at least one of the two operations is released. If your random baseline releases a pair only when both operations are released, the prompt has the agent add a separate helper for Policy A instead of changing the shared routine. You may want to choose one rule for both methods so the comparison stays fair.  

## Prompt 3 (enthält Output des Coding-Agents)

We have a problem:  
If there is no new incumbent, then 85% of the scoring function remains equal from one iteration to the next. This leads to the fact that the releases decision variable sets are incredibly similar (When attempting la21 with a fixed release budget of 600, 826 iterations only yield 61 distinct release sets). This entails that at some point the same sets are cycled through and the solution does not improve. How would you tackle this problem?  

## Response 3

The real cause is a bit worse than “85% stays the same.” f1 (remaining work) and f2 (machine load) don’t depend on the incumbent at all, so they never change. f3 changes only when a new incumbent is found. f4 is the only term that moves between non-improving iterations, and it caps at 1 after T iterations. Once every operation has reached that cap, the ranking falls back to the same static order. That produces exactly the cycle you’re seeing.  

Repeating a set is often wasted effort too. If Gurobi solved that subproblem to optimality the last time and found no improvement, solving it again from the same incumbent can’t find one either.  

I’d fix this with two small changes. Neither touches the release budget, so the comparison with the other methods stays fair.  

Fix 1: Replace the capped age with a release-frequency penalty  
Use long-term memory, as in tabu search. Keep a counter c_o of how often operation o has been released since the last improvement:  

```
f4(o) = 1 − c_o / max_o' c_o'      (f4 = 1 if all c = 0)
```
*(Formel nach dem Kopieren rekonstruiert)*

Every release increases c_o, so the score of each released operation drops in the next iteration. Unlike the old age term, this never flattens out.  
Operations that are rarely released rise in the ranking, which pushes the search toward covering all operations.  
Reset all c_o to 0 when a new incumbent is found. The schedule has changed, f3 is recomputed, and the problem-based features should lead again.  
I’d also raise the weight of this term, because 0.15 is too weak to shift a 600-variable set much:  

```
score = 0.30·f3 + 0.20·f1 + 0.20·f2 + 0.30·f4
```
*(Formel nach dem Kopieren rekonstruiert)*

Fix 2: Never repeat a release set without an improvement in between (hard rule)  
Keep a hash set of every release set R used since the last improvement. If the top-k selection produces a set you’ve already used:  

Remove the lowest-scored member of R.  
Add the highest-scored operation that isn’t in R yet.  
Check again, and repeat until R is new.  
Clear the hash set when a new incumbent is found. This rule is deterministic and cheap, and it guarantees there are no exact repeats. Fix 1 makes it rare that this fallback is needed at all.  

Why not other options  
Seeded random noise in the score: it would work, but Policy A would then just be random fix-and-optimize with a bias. That weakens your comparison with the random baseline.  
Adapting the neighborhood size when the search stagnates: that is what Policy C does. Doing it in A would blur the line between the policies.  
Replacing f2 with dynamic machine features: without a new incumbent these features don’t change either, so they don’t solve the problem.  
How to check whether it works  
Log these per run, along with your existing count of distinct sets:  

the number of distinct release sets (should be close to the number of iterations);  
the average Jaccard similarity between consecutive release sets, |R_t ∩ R_{t−1}| / |R_t ∪ R_{t−1}|.  
Comparing these numbers before and after the fix on la21 would make a good slide for your presentation.  

Should I update the coding-agent prompt with these changes?  

## Prompt 4

Write a prompt only for Fix 1  

## Response 4

This prompt is for your coding agent and covers only the frequency penalty (Fix 1):  

````markdown
# Task: Replace the age feature in Policy A (`score_based.jl`) with a release-frequency penalty and update the score weights

## Context
`score_based.jl` implements Policy A (score-based release) for our JSSP fix-and-optimize matheuristic. When an iteration finds no new incumbent, almost the whole score stays the same: f1 (remaining work) and f2 (machine load) are static, f3 (local waiting time) changes only with the incumbent, and f4 (age) caps at 1. As a result the release sets barely change and eventually cycle. On la21 with a release budget of 600, 826 iterations produced only 61 distinct release sets. This task replaces f4 with a feature that does not saturate and changes the weights. Nothing else changes.

## Hard constraints
- Change ONLY `score_based.jl`. Do not touch any other file: model, feasibility checker, fix-and-optimize loop, benchmark, other policies, configs, or logging formats.
- Do NOT change the release budget, how the budget is turned into the number of released operations or decision variables, the release rule for decision variables, the tie-breaking, or f1, f2 and f3.
- The policy must stay fully deterministic. No randomness.
- Implement the specification below EXACTLY.

## Step 0: Read first
Read `score_based.jl` and identify:
1. where f4 (age) is computed, including the parameter T and the last-release state τ;
2. where the score is formed;
3. where the release set is returned and τ is updated;
4. how the policy gets the current incumbent and its makespan;
5. where the per-run policy state is created and reset.

## Specification

### 1. Remove the age feature
Remove f4 = min(1, (t − τ_o)/T), the parameter T, and the last-release state τ, along with any code used only for them.

### 2. New state: release counters
Per run, keep:
- `count[o]`: an integer for every operation o, initialized to 0. It is the number of times o has been released since the last improvement.
- `last_makespan`: the incumbent makespan when the policy was last called, initialized to `nothing` / +Inf.

Like the old state, this state must be created fresh for each instance/run.

### 3. Reset on improvement (detect it inside the policy)
At the start of each policy call, compare the current incumbent makespan with `last_makespan`. If it is strictly smaller (a new incumbent), set every `count[o]` to 0. Then set `last_makespan` to the current makespan.
Do this inside `score_based.jl`. Do not add hooks to the fix-and-optimize loop.

### 4. New feature f4 (release frequency)
Let maxc = max over all operations of count[o].
- If maxc == 0: f4(o) = 1 for every operation.
- Otherwise: f4(o) = 1 − count[o] / maxc.

### 5. New score weights
score(o) = 0.30·f3 + 0.20·f1 + 0.20·f2 + 0.30·f4
(Before: 0.35 / 0.25 / 0.25 / 0.15.)

### 6. Update counters after selection
After the release set R has been chosen, with the existing selection and tie-breaking unchanged, increment count[o] by 1 for every operation o in R. This happens in place of the old τ_o = t update.

### Reference sketch (adapt names to the existing code)
```julia
# start of policy call
if state.last_makespan !== nothing && inc.makespan < state.last_makespan
    fill!(values(state.count), 0)        # or reset however the counters are stored
end
state.last_makespan = inc.makespan

maxc = maximum(values(state.count))
f4(o) = maxc == 0 ? 1.0 : 1.0 - state.count[o] / maxc

score(o) = 0.30*f3(o) + 0.20*f1(o) + 0.20*f2(o) + 0.30*f4(o)

# ... existing selection of R, unchanged ...

for o in R
    state.count[o] += 1
end
```
Note the floating-point comparison of makespans. If the makespan is an integer in the codebase, compare as integers. Otherwise use the tolerance the codebase already uses for improvement checks.

## Verification (do all of these, then report)
1. On a tiny instance, print count, f4 and the score for every operation over 3 consecutive non-improving iterations. Confirm by hand that the formulas match and that the counters increase only for released operations.
2. Confirm that the counters reset to 0 in the iteration after a new incumbent is found.
3. Determinism: two identical runs must give identical release sets and makespan trajectories.
4. Run la21 with the same settings as before (release budget 600, same time limit). In a separate verification script or a temporary local check, NOT in the benchmark outputs, report:
   - the number of iterations and the number of distinct release sets (before: 826 / 61);
   - the average Jaccard similarity between consecutive release sets, |R_t ∩ R_{t−1}| / |R_t ∪ R_{t−1}|;
   - the final makespan, compared with the previous Policy A version.
5. Every solution must still pass the feasibility checker.
6. Show `git diff --stat` and confirm that only `score_based.jl` changed.

## Final report
Give:
- a short summary of the code changes in `score_based.jl`;
- any assumptions you made about the codebase;
- the verification results, including the before/after numbers for la21.
````

The prompt has the policy detect an improvement itself by comparing makespans. That keeps the change inside score_based.jl, and the fix-and-optimize loop stays untouched.  

## Prompt 5

- [Anhang: `comparison.csv`]

- [Anhang: `runs.csv`]

- [Anhang: `traces.csv`]
The changes have worked to some extent. The sets are now distinct and the performance has improved. Still, performance is largely worse than benchmarks. I suspect this might be due to too trivial subproblems as can be seen in the median_sub_time graph. Is there a way to tackle this?  

## Response 5

I’d adjust the diagnosis a little. The subproblems are fast, but speed alone isn’t the problem. Random fix-and-optimize solves subproblems just as quickly (about 15 ms on la21 vs. 11 ms for Policy A) and still reaches 1064. The real difference is what Policy A releases. Your data shows three things.  

What the data shows  
Policy A stops improving very early. On la21 the last improvement comes at 2.2 s (1128), and the remaining ~4,300 iterations find nothing. On ta01 the last improvement is at 5.1 s, and on ft10 at 25 s. These neighborhoods are searched fully and quickly but contain no improving move.  
Policy A releases fewer variables than the other methods. The median number of free y variables is lower for Policy A on every instance:  

| Instance | Policy A | random | window |
|---|---|---|---|
| ft10 | 254 | 337 | 337 |
| la21 | 430 | 497 | 480 |
| ta01 | 449 | 501.5 | 474 |
| swv12 | 436 | 504 | 469.5 |

So Policy A doesn’t use its budget fully. When two released operations share a machine, their pairs overlap, and the set ends up smaller.  

The released operations are scattered and often don’t affect the makespan.  
Scattered: each released operation sits between fixed operations on its machine and in its job. It can barely move, so Gurobi’s presolve solves the subproblem almost instantly.  
Off the critical path: f1 (remaining work) is highest for the first operations of long jobs, and f3 favors any operation that waits. Many of these have slack. Re-sequencing an operation with slack can’t reduce the makespan.  
The window policy does the opposite. It releases operations that interact with each other, which explains why its subproblems are harder and more productive.  

Fixes, from simplest to most effective  
1. Fill the budget  
Keep adding operations in score order until the number of freed y variables reaches the shared budget, the same target the other methods use. This is a fairness fix and costs nothing.  

2. Replace remaining work (f1) with a criticality feature  
Compute slack in the incumbent’s disjunctive graph:  

head = S_o (start time of o)  
tail = length of the longest path from the end of o to the end of the schedule, following job and machine successors  
slack_o = C_max − (head + p_o + tail), which is 0 on a critical path  
Then define  

```
f1_new = 1 − slack_o / C_max
```
*(Formel nach dem Kopieren rekonstruiert)*

This sends the release budget to operations that can actually shorten the makespan. It’s still just a per-operation score, so it doesn’t turn into Policy B’s critical-block neighborhoods.  

3. Greedy selection with an interaction bonus (makes the subproblems non-trivial)  
Instead of taking the top k at once, build R one operation at a time and add the highest-scoring operation each time, using:  

```
score(o|R) = base(o) + 0.5·prox(o,R)
```
*(Formel nach dem Kopieren rekonstruiert)*

prox(o, R) = 1 if o is within 2 positions in the same machine sequence of an operation already in R, or is its direct job predecessor or successor. Otherwise prox = 0.  

This produces a few coherent clusters around high-scoring operations instead of isolated ones. The released operations can then swap places with each other, which is where improving moves come from. The selection is still entirely score-driven, so it stays clearly separate from Policy B’s predefined neighborhoods.  

Suggested base weights (with the frequency term from Fix 1 kept):  

```
base = 0.30·f_crit + 0.25·f_wait + 0.15·f_load + 0.30·f_freq
```
*(Formel nach dem Kopieren rekonstruiert)*

How to check the effect  
Besides the anytime plots, log two numbers per run:  

the share of iterations that improve the incumbent;  
the median n_free_y, which should match the other methods after fix 1.  
If subproblem times rise toward the window policy’s while the improvement rate goes up, the neighborhoods have become meaningful.  

I’d implement fixes 1 and 2 first, since they’re cheap and clearly justified, then add fix 3. Should I write the coding-agent prompt for these?  

## Prompt 6

Write a prompt for the fill the budget solution  

## Response 6

This prompt is for your coding agent and covers only the budget fill:  

````markdown
# Task: Make Policy A (`score_based.jl`) use the full release budget, measured in free y variables, like the other methods

## Context
`score_based.jl` implements Policy A (score-based release) for our JSSP fix-and-optimize matheuristic. Operations are ranked by a deterministic score, and the order variables y for each pair of operations on the same machine are released if at least one of the two operations is released.

The benchmark shows that Policy A releases fewer y variables than the other methods under the same budget (median_n_free_y):

| Instance | Policy A | random | window |
|---|---|---|---|
| ft10 | 254 | 337 | 337 |
| la21 | 430 | 497 | 480 |
| ta01 | 449 | 501.5 | 474 |
| swv12 | 436 | 504 | 469.5 |

The reason: the release set is a fixed number of top-ranked operations, and released operations on the same machine share pairs, so fewer distinct y variables are freed. Policy A must instead add operations in score order until the number of free y variables reaches the same budget target the other methods use.

## Hard constraints
- Change ONLY `score_based.jl`. Do not touch any other file: model, feasibility checker, fix-and-optimize loop, benchmark, other policies, configs, or logging formats.
- Do NOT change the score function, the features, the weights, the frequency counters and their reset logic, the tie-breaking, or the rule for which y variables are released.
- Do NOT change the budget values. Use exactly the same budget parameters and target that the random and window methods use.
- The policy must stay fully deterministic.

## Step 0: Read first
1. Read `score_based.jl` and find where the number of released operations (k) is computed and where the top k are selected.
2. Read the random fix-and-optimize baseline and the window policy and find out EXACTLY how they enforce the release budget:
   - Which quantity is budgeted (free y variables? released operations?) and where the target value comes from (parameter names, ρ, min/max, a fixed value such as 600).
   - How they deal with overshoot: do they stop before exceeding the target, allow the last addition to exceed it, or something else?
   - How they count free y variables. Reuse that counting function if one exists.
3. Policy A must copy their budget semantics exactly. If the baseline and the window policy differ, follow the random baseline and say so in your report.

## Specification

### Selection by budget instead of a fixed k
1. Compute the scores for all operations exactly as now, and sort them exactly as now (score descending, ties by smaller job index, then smaller position).
2. Start with R = ∅ and freeY = ∅, where freeY is the set of distinct y pairs released so far.
3. Go through the sorted list. For each operation o:
   - newPairs = all pairs (o, o') with o' on the same machine as o, minus those already in freeY.
   - If adding o keeps |freeY ∪ newPairs| within the budget (using the same overshoot rule as the baseline), add o to R and add newPairs to freeY.
   - If adding o would break the budget rule, SKIP o and go on with the next operation. Do not stop early: a later operation whose machine is already mostly covered may still fit.
   - Stop once the budget target is reached (by the baseline's definition) or the list is exhausted.
4. Remove the old fixed k as the selection rule. If k appears in other places, such as a minimum-size requirement, keep only what the baseline also enforces.
5. After selection, increment the frequency counters for the operations in R exactly as before. Only operations actually added to R are counted.

### Reference sketch (adapt names and the budget rule to the codebase)
```julia
R = Tuple{Int,Int}[]
freeY = Set{Tuple{Op,Op}}()            # use the codebase's pair representation
for (_, i, j) in scored                 # already sorted and tie-broken
    o = (i, j)
    newpairs = [pairkey(o, o2) for o2 in ops_on_machine(o) if o2 != o]
    added = setdiff(Set(newpairs), freeY)
    if within_budget(length(freeY) + length(added))   # same rule as random baseline
        push!(R, o); union!(freeY, added)
    end
    budget_reached(length(freeY)) && break
end
for o in R; state.count[o] += 1; end
```
`pairkey` must use the same canonical pair representation (orientation/ordering) as the code that fixes and frees the y variables, so that the count matches what is actually freed in the model.

## Verification (do all of these, then report)
1. On a tiny instance, print the step-by-step selection (operation, new pairs, running |freeY|) for one iteration. Confirm by hand that skipping works and that the final |freeY| equals the number of y variables actually left unfixed in the JuMP subproblem.
2. Determinism: two identical runs must give identical release sets and makespan trajectories.
3. Rerun the benchmark for Policy A on ft10, la21, ta01 and swv12 with unchanged settings. Report median_n_free_y for Policy A next to the existing random/window values above. It should now be at the same level as the baselines.
4. Report the primal gap, the number of iterations and median_sub_time for Policy A before and after the change.
5. Every solution must still pass the feasibility checker.
6. Show `git diff --stat` and confirm that only `score_based.jl` changed.

## Final report
Give:
- how the baseline enforces the budget (quantity, target, overshoot rule) and how you copied it;
- a short summary of the code changes;
- any assumptions you made;
- the verification results with the before/after numbers.
````

One thing to check: the other methods also differ from each other here (random 497 vs. window 480 free y on la21). The prompt has the agent copy the random baseline’s budget rule exactly, so Policy A is compared on the same terms.  

## Prompt 7

- [Anhang: `comparison.csv`]

- [Anhang: `runs.csv`]

- [Anhang: `traces.csv`]
With the change it does not improve other multiple instances  

## Response 7

I agree the budget fill alone didn’t help. Before vs. after (incumbent makespan, primal gap):  

| Instance | Before | After | Change |
|---|---|---|---|
| ft10 | 966 (3.9%) | 967 (4.0%) | about the same |
| la21 | 1128 (7.8%) | 1100 (5.2%) | better |
| ta01 | 1304 (5.9%) | 1319 (7.1%) | worse |
| swv12 | 4054 (35.0%) | 4136 (37.7%) | worse |

That fits what I expected: the size of the release sets wasn’t the main problem, their content is. Three observations:  

1. The fill worked, except on swv12. median_n_free_y is now 337 / 498 / 493 for ft10 / la21 / ta01, matching random. On swv12 it’s still 439 vs. 504. Check whether the overshoot rule blocks too many operations there. swv12 has more jobs per machine, so each new operation adds many pairs at once.  

2. The gains and losses are probably within noise. You have one run per instance, and wall-clock time limits make Gurobi’s results path-dependent even with a deterministic policy. A slightly different release set early on leads to a completely different trajectory. Don’t read too much into ±1–2 percentage points. For the final benchmark, consider 3–5 repetitions per method.  

3. The stagnation pattern hasn’t changed, and this is the real problem. Policy A’s last improvement comes at 4.6 s on la21, 5.8 s on ta01 and 8.9 s on ft10, followed by about 50 s of nothing. Random stalls too (la21 also at 4.6 s), but at a better level. The likely reason: the makespan can only drop if the release set touches every critical path. If even one critical path is fully fixed, C_max can’t go down, however well the rest is re-sequenced. Policy A’s features don’t target critical operations:  

remaining work favors early operations of long jobs;  
waiting time favors operations that by definition have slack;  
the frequency term actively pushes the selection away from operations it has already tried.  
So most iterations release operations that cannot affect C_max.  

Next step  
Add the criticality feature from my earlier suggestion. It targets this cause directly:  

slack_o = C_max − (S_o + p_o + tail_o), where tail_o is the longest path from the end of o to the end of the schedule in the incumbent’s disjunctive graph;  
f_crit = 1 − slack_o / C_max, which is 1 for operations on a critical path;  
replace remaining work (f1) with f_crit, using the weights 0.30 f_crit + 0.25 f_wait + 0.15 f_load + 0.30 f_freq.  
Before building it, you can confirm the diagnosis cheaply. Log the share of released operations with slack = 0 for Policy A and for random. If Policy A’s share is not clearly higher, that explains why the scoring doesn’t beat random selection.  

If criticality helps but the subproblems stay trivial, add the greedy interaction bonus (the clustering fix) next.  

Should I write the coding-agent prompt for the criticality feature, including the diagnostic logging?  


