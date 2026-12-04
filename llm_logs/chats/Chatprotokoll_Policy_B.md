# Chatprotokoll Policy B

- **Tool:** Claude (Chat)
- **Modell:** Claude Opus 5.5
- **Hinweis:** Manuell aus dem Chatfenster kopiert. Anhänge sind nur namentlich genannt; die zugehörigen Ergebnisordner sind nicht mehr eindeutig zuzuordnen. Teile der Prompts sind Ausgaben des Coding-Agents. Format, Überschriften und Labels wurden nachträglich bereinigt, der Wortlaut nicht.

---

## Prompt 1

Create a policy for policy B:  
Structural neighborhoods The LLM designs interpretable neighborhoods based on JSSP structure,  
such as jobs, machines, critical blocks, or time windows.  
Keep it rather simple and be specific when describing how this scoring function works exactly.  

## Response 1

Here’s a simple, fully deterministic Policy B for the fix-and-optimize loop. Each iteration it picks one structural neighborhood, releases exactly k operations, and fixes everything else.  

Policy B: Structural neighborhoods  
1. What “releasing” means  
Each iteration selects a set R of operations with |R| = k.  
In the Gurobi subproblem:  
Free: the disjunctive order variables y(o,o′) for each pair o, o′ ∈ R on the same machine.  
Fixed to the incumbent: every other order variable, i.e. any pair where at least one operation is outside R.  
Always free: all start times S_o (they are continuous). This lets fixed operations shift in time, and the incumbent always stays feasible.  
Budget: k is the same fixed value for every iteration, taken from the shared release-budget range (e.g. its midpoint). Policy B changes which operations are released, never how many. Changing the size is left to Policy C.  
2. Features computed from the incumbent  
Before each selection, left-shift the incumbent (earliest start times given its machine sequences). Then for every operation o compute:  

Head: r_o = S_o  
Tail q_o: the longest path from the end of o to the sink, computed in reverse topological order:  
q_o = max over successors s of (p_s + q_s), where s is o’s job successor or machine successor. If o has neither, q_o = 0.  
Slack: slack_o = C_max − (r_o + p_o + q_o). An operation is critical if slack_o = 0.  
Critical blocks: maximal runs of consecutive critical operations on the same machine. Only blocks with at least 2 operations count, since a single operation can’t be resequenced.  
3. The four neighborhood types and their scores  
Types are used in a fixed round-robin: CB → M → J → TW → CB → …  
Within a type, every candidate gets a score and the highest-scoring candidate that isn’t tabu (see 4) wins. Ties go to the lowest index.  

| Type | Candidate | Score | Released set |
|---|---|---|---|
| CB (critical block) | each critical block b | score(b) = Σ_{o∈b} p_o, the total processing time in the block | The block, then its machine neighbors alternately: the operation directly before the block, the one directly after, two before, two after, and so on until k is reached |
| M (machine) | each machine m | score(m) = Σ_{o on m, critical} p_o + 0.01·Σ_{o on m} p_o, i.e. critical load with total load as tie-breaker | Of the k consecutive operations in m’s sequence, the window with the smallest total slack. If m has fewer than k operations, release all of them and continue with the next-ranked machine |
| J (job) | each job j | score(j) = W_j = C_j − r_{first op of j} − Σ_{o∈j} p_o, the total waiting time inside the job | All operations of the top-ranked job, then the next-ranked job, and so on. The last job is cut down to its latest operations so that exactly k are released |
| TW (time window) | each window of k consecutive operations in the list sorted by r_o | score(w) = Σ_{o∈w, critical} p_o | The k operations in the window |

Padding or trimming to exactly k: if a type’s rule gives fewer than k operations, add operations not yet in R in order of smallest slack (ties to the lowest index). If it gives more, keep the k with the smallest slack.  

4. Avoiding repeats (tabu)  
Keep a tabu list of released sets R (stored as sorted ID vectors or hashes) that brought no improvement since the last improvement.  
A candidate whose released set is already in the list gets skipped, and the next-best candidate of the same type is used.  
If every candidate of a type is tabu, move on to the next type in the round-robin.  
Whenever the incumbent improves, clear the list. The scores change anyway because the schedule changed.  
5. One iteration in pseudocode  

````julia
function policy_B(inc, iter, tabu, k)
    feats = compute_heads_tails_slack(inc)       # r, q, slack, critical, blocks
    types = (:CB, :M, :J, :TW)
    for shift in 0:3
        t = types[mod(iter + shift, 4) + 1]
        for cand in ranked_candidates(t, feats)  # sorted by score desc, tie: lowest index
            R = fill_to_k(release_set(t, cand, feats, k), feats, k)
            sort!(R)
            R ∉ tabu && return R
        end
    end
    return smallest_slack_ops(feats, k)          # fallback
end
# outer loop: solve subproblem(R); if improved -> empty!(tabu) else push!(tabu, R)
````

Why this works as a JSSP neighborhood  
Makespan only drops if the critical path changes, so all four scores are built on critical or low-slack operations.  
Each type covers a different direction of the structure:  
CB: local swaps within critical blocks, the classic N5/N6 idea.  
M: a whole machine sequence.  
J: a job’s route across machines.  
TW: a time slice across all machines.  
Round-robin plus tabu keeps it diverse without randomness, so runs are reproducible for benchmarking.  
Want me to save this as a doc in the OR Lab B project, or turn it into a working Julia implementation for your JuMP model?  

## Prompt 2

Write a prompt for my coding agent to implement this policy into the existing project. Be specific and let the agent reuse all existing features like the release budget and then integrate it into the benchmarking. Let it create a src script "structure_based.jl"  

## Response 2

Here’s a prompt you can paste straight into your coding agent:  

````markdown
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

Step 0 makes the agent map out your loop’s policy interface and budget mechanism before it writes anything, since I don’t know your exact function names. That keeps it from duplicating the release budget or the subproblem logic.  

## Prompt 3

Explain the approach and especially the selection logic one more time  

## Response 3

The big picture  
Your matheuristic repeats one loop. It starts from a schedule (the incumbent), picks a small set of operations it may change, freezes everything else, and lets Gurobi re-solve that small problem. If the result is better, it becomes the new incumbent.  

Gurobi does the optimizing. Policy B’s only job is to answer one question each iteration: which k operations should be released?  

Random fix-and-optimize answers that question randomly. Policy B answers it with the structure of the schedule. The idea is to release groups of operations that belong together and that are actually blocking a shorter makespan.  

Step 1: Find out where the schedule is “tight”  
The makespan is set by the critical path: a chain of operations with no gap between them, running from time 0 to C_max. That chain is linked by two kinds of precedence: a job’s route, and the order of operations on a machine. If you change the order of operations that aren’t on this chain, the makespan can’t go down. So the policy first works out how far each operation is from being critical.  

For each operation o it computes:  

r_o: the earliest time o can start (its head).  
q_o: the longest remaining chain of work after o finishes (its tail).  
slack_o = C_max − (r_o + p_o + q_o): how much o could be delayed without increasing the makespan.  
Slack 0 means o is on a critical path, and these are the operations worth touching. Small slack means o is close to becoming critical.  

It also identifies critical blocks: two or more critical operations in a row on the same machine. Swapping the order inside such a block is the classic way to shorten a JSSP schedule.  

Step 2: Choose a type of neighborhood  
There are four ways to cut a JSSP schedule into meaningful groups:  

| Type | What it releases | Intuition |
|---|---|---|
| CB: critical block | A block on the critical path plus its neighbors on that machine | Reorder the exact spot where the makespan is decided |
| M: machine | A stretch of k consecutive operations on one machine | Resequence a bottleneck machine |
| J: job | All operations of a few jobs | Re-route jobs that spend a lot of time waiting |
| TW: time window | k operations that start around the same time | Reorganize a time slice across all machines |

The policy doesn’t choose a type cleverly. It just rotates: CB, M, J, TW, CB, and so on. That keeps it simple and makes it search in different “directions”. Choosing the type adaptively is Policy C’s job.  

Step 3: Within the type, pick the best candidate with a score  
Each type has many candidates: all blocks, all machines, all jobs, or all time windows. Each candidate gets a number, and the highest number wins.  

CB: score = total processing time of the block. Long critical blocks carry a lot of the makespan, so reordering them has the most potential.  
M: score = processing time of the machine’s critical operations, plus a tiny bonus for its total load to break ties. The machine carrying the most of the critical path wins.  
J: score = how long the job waits in total, meaning its time in the system minus its processing time. A job that waits a lot is probably badly placed in the machine sequences.  
TW: score = processing time of the critical operations in the window. Windows where the critical path is dense win.  
Ties are always broken by the lowest index, so the same input gives the same output every time. That reproducibility matters for the benchmark.  

Step 4: Make the set exactly k operations  
All policies must use the same release budget, so the chosen group is adjusted to exactly k operations:  

Too few (e.g. a block of 3 when k = 10): add more operations in order of smallest slack, so the near-critical ones come first.  
Too many: keep only the k with the smallest slack.  
Each type also has its own natural way to grow: CB adds machine neighbors next to the block, M slides a window along the machine, and J adds the next-worst job.  

Step 5: Don’t try the same thing twice (tabu)  
There’s one catch. The scores are deterministic, so if the incumbent doesn’t change, the policy would choose the same set again and Gurobi would return the same result again.  

The fix is a tabu list. Every released set that brought no improvement goes on the list, and the next time the policy skips it and takes the next-best candidate. As soon as an improvement happens, the list is cleared, because the schedule and therefore all the scores have changed.  

Example  
Say k = 8 and the current makespan is 55.  

Iteration 1 (CB). The longest critical block is 3 operations on machine 2. The policy adds 2 machine neighbors before and 2 after, then 1 more low-slack operation, for 8 in total. Gurobi reorders them and the makespan drops to 52, so the tabu list is cleared.  
Iteration 2 (M). On the new schedule, machine 4 now carries the most critical time. The policy releases the 8-operation window on machine 4 with the least slack. There’s no improvement, so this set goes on the tabu list.  
Iteration 3 (J). The two jobs with the most waiting time are released (5 + 3 operations).  
If the policy reaches M again before any improvement, machine 4’s window is tabu, so it takes the next-best window or machine.  
In one sentence: Policy B rotates through four structural views of the schedule, uses slack to find the critical, most promising part in each view, releases exactly k operations there, and uses a tabu list so it doesn’t get stuck repeating itself.  

## Prompt 4

How does step 4 work exactly? If my ideal CB block has length 4 and my second has length 3 and my third has length 2 and my budget is 8: What do I do? Only the first and then fill up with 4 others ot first and second and then fill with one from somewhere else?  

## Response 4

Neither of those two. As I specified it, CB takes only the best block and fills up from the same machine, not from other blocks.  

What happens in your example (k = 8)  
Blocks ranked by score: B1 (4 operations), B2 (3), B3 (2). Say B1 sits on machine 2, whose sequence looks like this:  

machine 2:  a  b  [B1: c d e f]  g  h  i  j  
Start with B1: {c, d, e, f}, which gives 4 operations.  
Add machine-2 neighbors, alternating before and after the block, nearest first:  
one before: b (5 operations)  
one after: g (6)  
two before: a (7)  
two after: h (8), so you’re done.  
Released set: {a, b, c, d, e, f, g, h}. B2 and B3 aren’t touched in this iteration.  

Slack-based fill only kicks in if the machine runs out of neighbors. For example, if machine 2 only had 6 operations, the last 2 slots would go to the operations with the smallest slack anywhere in the schedule. Those are usually critical operations, often from B2 or B3.  

Why the neighbors and not B2?  
A block alone can only be shuffled internally. Releasing its neighbors also lets Gurobi move an operation into or out of the block, e.g. put g in front of f. That’s often what actually breaks the critical path.  
It keeps the neighborhood “one interpretable thing”: one bottleneck spot on one machine. That’s the point of Policy B.  
B2 isn’t lost. If iteration 1 brings no improvement, B1’s set goes on the tabu list, and the next time CB comes around, B2 becomes the top candidate.  
The alternative is legitimate too  
Releasing several blocks at once (B1 + B2 = 7, then 1 filled by slack) means changing several spots on the critical path simultaneously. That can help, because a makespan reduction often requires fixing two bottlenecks together. The downside is that each block gets no room to exchange operations with its surroundings.  

If you prefer that version, replace the CB “Released set” rule in the agent prompt with:  

Released set: add whole critical blocks in ranked order as long as they fit into k. Fill the remaining slots by ascending slack.  

My recommendation: keep the single-block-plus-neighbors version as the main policy. It’s closer to the classic JSSP block neighborhoods, and it’s easier to explain in your report. If you have time, you could test the multi-block version as a small variant.  

## Prompt 5

For the other types does it then add operations of the same machine/job/time window?  

## Response 5

Mostly yes, but each type has its own way of reaching k. The global slack fill is only a safety net.  

How each type reaches k  
M (machine): stays on the same machine.  

The released set is already a window of exactly k consecutive operations in that machine’s sequence, so nothing needs to be added.  
Only if the machine has fewer than k operations (e.g. 6 operations, k = 8) are all 6 released, and the remaining 2 come from the next-ranked machine (its best window of 2 consecutive operations).  
J (job): adds other jobs, not more of the same one. A job only has as many operations as it has machines, so there’s nothing more to take from it.  

The released set is all operations of the top job, then the next-ranked job, and so on.  
The last job is cut down to its latest operations so that exactly k are released.  
TW (time window): nothing to add. The candidate is defined as exactly k consecutive operations in start-time order, so it always has the right size.  

Slack fill: only used when a type’s own rule runs out (e.g. M with very small machines). It practically never fires for J and TW.  

One problem I need to correct  
While answering this I noticed a weak spot in my design that depends on how your subproblem fixes variables. In step 1 I said that order variables are freed only for pairs where both operations are released. If your existing code works that way, Gurobi only gains freedom where at least two released operations share a machine.  

That’s fine for CB and M, since all their operations are on one machine. For J and TW it can backfire:  

J: one job has exactly one operation per machine. With k = 8 and, say, 10 machines, you’d release 8 operations of a single job, and there would be no pair on a shared machine at all. Gurobi could only shift start times, so the iteration would be wasted.  
TW: operations that start around the same time are mostly on different machines. With a small k relative to the number of machines, there are only a few freed pairs.  
First, check what your subproblem does:  

If it frees an order variable as soon as one of the two operations is released, there’s no problem and everything above stands.  
If it requires both, I’d change two things:  
J: release the top job’s operations with the smallest slack, each together with its direct machine predecessor. With k = 8 that’s 4 job operations plus 4 predecessors. Every pair can then be swapped, and it’s still interpretable: “can this job be pulled forward on its machines?”  
TW: this is only useful if k is clearly larger than the number of machines (roughly k ≥ 2 × #machines), so that several operations per machine fall into the window. If your budget is smaller, either accept that TW is weak or drop it and rotate over just CB, M, and J.  
If you tell me your release-budget range and the instance sizes (jobs × machines), I can tell you which case you’re in and update the agent prompt.  

## Prompt 6

- [Anhang: `comparison.csv`]
- [Anhang: `policyB_log.csv`]

- [Anhang: `runs.csv`]

- [Anhang: `traces.csv`]
The benchmark results for Policy B. What are strengths and weaknesses?  

## Response 6

Bottom line  
Policy B is the fastest method in the first second on the three standard instances (ft10, la21, ta01). After that it gets stuck early, so by 60 s it’s mid-table or last on everything except swv12. The policy logic itself works. The weak spot is what happens once it stagnates.  

Primal gap (%) at selected times. Bold marks Policy B where it is best or second best:  

| Instance | Method | 1 s | 5 s | 10 s | 60 s | Primal integral (lower = better) |
|---|---|---|---|---|---|---|
| ft10 | Policy B | 6.5 | 3.9 | 3.9 | 3.9 | 4.01 (3rd) |
| Gurobi / random / window | 6.7 / 10.0 / 19.1 | 2.4 / 4.0 / 0.9 | 0.0 / 4.0 / 0.9 | 0.0 / 4.0 / 0.9 |  |  |
| la21 | Policy B | 4.9 | 3.9 | 3.5 | 3.5 | 3.69 (4th) |
| Gurobi / random / window | 9.1 / 10.6 / 8.0 | 7.0 / 1.7 / 5.5 | 6.0 / 1.7 / 3.7 | 1.5 / 1.7 / 1.1 |  |  |
| ta01 | Policy B | 4.9 | 4.9 | 3.8 | 2.5 | 3.86 (3rd) |
| Gurobi / random / window | 14.5 / 10.0 / 21.1 | 4.9 / 7.1 / 7.2 | 3.0 / 6.6 / 1.4 | 1.1 / 5.5 / 1.4 |  |  |
| swv12 | Policy B | 44.1 | 43.3 | 42.5 | 34.0 | 38.09 (2nd) |
| Gurobi / random / window | 44.1 / 43.9 / 44.1 | 44.1 / 42.0 / 43.5 | 44.1 / 39.9 / 43.3 | 41.8 / 32.2 / 35.9 |  |  |

(The primal integral is the average gap over the 60 s. It’s a single number for anytime performance, which is the course’s primary metric, so it might be worth putting in your report.)  

Strengths  
Very strong early phase. At 1 s, Policy B is clearly ahead on ft10, la21 and ta01. On ta01, for example, it’s at 4.9% while Gurobi is at 14.5% and random at 10%. This is where the structural selection pays off: in the first iterations every neighborhood type finds an improvement (the log shows CB, M, J and TW all improving in iterations 1–4).  
Cheap subproblems. Median subproblem time is about 0.01 s, slightly faster than random and 10–100× faster than window. Policy B almost never hits the subproblem time limit (0% on ft10 and ta01). That gives it the most iterations of any method (6,411 on ft10).  
CB is clearly the best neighborhood type. It has the highest improvement rate on every instance: 3.6% on ft10, 1.75% on ta01 and 31% on swv12, versus 0.3–0.6% for TW. This confirms the critical-path logic.  
Robust on the hard instance. On swv12 (50×10, where Gurobi barely moves), Policy B is second: it beats window and Gurobi and is only behind random.  
Weaknesses  
Early stagnation. This is the main problem.  
ft10: the last improvement is in iteration 28, at about 1.1 s. The remaining ~6,380 iterations are wasted.  
la21: the last improvement is in iteration 203, at about 5.9 s.  
ta01: stuck from about 5 s to 51 s.  
The reason is that the policy is deterministic and its neighborhoods are small. Once the incumbent is a local optimum with respect to “one block / one machine / one job / one window”, the same candidates keep coming up. The tabu list then just makes it walk through all of them.  

The fallback runs in a loop. On ft10, 4,834 of 6,411 iterations (75%) are the smallest slack fallback. Its set is always the same, so it can never improve, and the tabu list doesn’t stop it because the fallback bypasses tabu. Pure wasted time.  
The release budget may be violated. If the “n ∈ 200:800” in your plot title is the release budget measured in free y variables, Policy B is often below 200. That happens in 92% of M iterations on ft10 and 44% of CB iterations there, and 26% of M iterations on la21 and ta01. Its median free y is also lower than random’s (270 vs 337 on ft10; 378 vs 495 on la21). The cause is that a single machine or block on ft10 (10×10) simply doesn’t have enough operations, and the fill rule doesn’t push it up to the budget. The slide says all policies must respect the same range, so you should fix this before final benchmarking.  
Weak neighborhood types. M and TW have the lowest improvement rates (often under 0.5%). J and TW usually contain only 1–5 critical operations, so they are often not aimed at the makespan.  
swv12 needs more iterations. Only 165 iterations, and 22% of subproblems hit the time limit. Random beats Policy B there, probably because random’s diversity pays off on large instances.  
On my earlier concern: your logs show far more free y variables than released operations (e.g. k = 6 and 279 free y). That means your subproblem frees an order variable as soon as one of the two operations is released. So the J/TW problem I warned about doesn’t apply.  

What I would fix (without turning it into Policy C)  
Lower bound for the budget: keep adding operations by slack until n_free_y reaches at least the budget minimum (200). This also gives each neighborhood more room and should reduce stagnation.  
Fallback that changes: instead of the same smallest-slack set every time, use a deterministic rotation, e.g. a time window that moves forward by a fixed offset after each fallback, or “the k-th to 2k-th smallest slack”. The fallback should also respect the tabu list.  
Optional: grow the neighborhood once all candidates are tabu, e.g. CB plus its two neighboring blocks. Strictly speaking, though, adaptive sizing is Policy C’s territory, so keep it as a fixed rule.  
For your report, Policy B is a good story: structural knowledge gives a big head start, but deterministic selection without diversification runs out of steam. That’s the motivation for Policy C’s adaptive control.  

## Prompt 7

Is the subproblem lower bound problem only there for the M case?  

## Response 7

No. M is the worst case, but the budget undershoot happens in every neighborhood type. Only the fallback is never below 200.  

Share of iterations with fewer than 200 free y:  

| Instance | CB | M | J | TW |
|---|---|---|---|---|
| ft10 | 44% | 92% | 16% | 22% |
| la21 | 19% | 26% | 2% | 1% |
| ta01 | 16% | 26% | 2% | 2% |
| swv12 | 7% | 5% | 10% | 7% |

There are two groups:  

CB and M are clearly affected. Both put their released operations on one machine. In your subproblem, each released operation frees its order variables with all other operations on its machine. If several released operations sit on the same machine, they share those pairs, and each pair is only counted once. So k operations concentrated on one machine free far fewer y variables than k operations spread across machines. This is worst on ft10, which has only 10 operations per machine.  
J and TW are mostly fine (around 1–2%) because their operations are spread across different machines. ft10 is the exception: the instance is so small that even spread-out sets fall short there.  
swv12 is a separate case, at 5–10% for all types. That points less to the type and more to how k is chosen for each iteration: k there is sometimes only 4–6.  

The fix should therefore apply to all types, not just M. Build the type’s released set as before. Then, as a final step in every case, keep adding operations by ascending slack until n_free_y ≥ 200 (staying ≤ 800). That’s more reliable than checking only the operation count k, since the budget is measured in free y.  

## Prompt 8

- [Anhang: `comparison.csv`]
- [Anhang: `policyB_log.csv`]

- [Anhang: `runs.csv`]

- [Anhang: `traces.csv`]
The corrected benchmarking. What is interesting and where are the policies problems?  

## Response 8

I read the full Policy B log and re-ran the same analysis as before: gaps over time, the primal integral, and statistics per neighborhood type. I also included the previous Policy B version for comparison.  

Headline  
The fill fix helped a lot on three of the four instances. Policy B now has the best anytime performance on ta01 and the second best on ft10. It has gotten worse on swv12, though, and the stagnation problem is still there.  

| Instance | Old B: gap at 60 s / primal integral | New B: gap at 60 s / primal integral | Best other method (primal integral) | New B rank by primal integral |
|---|---|---|---|---|
| ft10 | 3.9% / 4.01 | 1.1% / 1.31 | Gurobi 0.53 | 2nd of 4 |
| la21 | 3.5% / 3.69 | 1.4% / 3.38 | random 2.06 | 3rd |
| ta01 | 2.5% / 3.86 | 1.7% / 2.05 | window 2.34 | 1st |
| swv12 | 34.0% / 38.09 | 38.1% / 39.38 | random 36.20 | 2nd (but worse than before) |

What’s interesting  
The comparison is fair now. Policy B’s median free y is now almost identical to random’s (334 vs 337 on ft10, 478 vs 495 on la21, 489 vs 501 on ta01). Budget violations are almost gone: below 200 in 0–2% of iterations, apart from swv12. So any difference from random now comes from which operations are selected, not how many. That’s exactly the comparison the assignment wants.  
Structure pays off on ta01 and ft10. On ta01, Policy B is at 2.1% after 2 s, while Gurobi is at 11.9%, window at 9.6% and random at 9.5%. On ft10 it goes from 3.9% to 1.1% final, beating window and random.  
CB is still the best neighborhood type. It has the highest improvement rate on every instance: 5.7% on ft10, 6.0% on la21, 13.4% on swv12 and 1.2% on ta01. With the larger sets, M and TW also became useful on la21 (about 4% each, up from about 0.5%).  
Trade-off between iterations and quality. Larger neighborhoods mean fewer iterations (ft10: 6,411 → 1,700; la21: 1,925 → 467) and somewhat slower subproblems (0.016 s vs 0.010 s on ft10). Each iteration is more productive, though, so overall it pays off.  
la21 changed character. The early phase is weaker than before (11% vs 4.9% at 1 s), but there are late improvements at 33 s, and the final 1.4% beats Gurobi and random.  
Where the policy still has problems  
The fallback loop wasn’t fixed. On ft10, 1,189 of 1,701 iterations (70%) are the identical smallest slack set. That’s about 58 s of wasted time after the last improvement at iteration 15 (around 1.6 s). Fix this before anything else.  
Stagnation from deterministic cycling. After its last improvement, the policy only walks through a small, fixed set of candidates:  

| Instance | Iterations without improvement at the end | Distinct candidates in that phase |
|---|---|---|
| ta01 | 1,556 (≈32–60 s) | 86 |
| la21 | 202 | 33 |
| swv12 | 178 | 43 |

The tabu list only stops identical sets from repeating. It can’t escape the local optimum, because “one block / one machine / one job / one window” around the same incumbent always gives the same few neighborhoods.  

swv12: the neighborhoods are too small in operations. swv12 has 50 jobs, so each released operation frees about 49 order variables. To fill the 200–800 free y budget, Policy B releases only about 9 operations (k = 4–16). That’s barely more than one critical block. Random spreads the same free y over many operations across the whole schedule and wins (32.2% vs 38.1%). Policy B even got worse than its old version there (34.0%). On large-n instances, the structural focus becomes a disadvantage.  
J neighborhoods miss the critical path. Median critical operations per J set are only 2–4 on la21, ta01 and swv12, compared with 17–26 for CB. J has one of the lowest improvement rates. You could rank jobs by their critical processing time instead of their waiting time, or accept J as the “diversification” type and say so in your report.  
The budget lower bound is still slightly soft. Minimum free y is 189–195, and on swv12 J and TW fall below 200 in about 10% of iterations. That’s minor, but worth closing with a final “keep filling until ≥ 200” check.  
Suggested next steps  
Fallback: make it rotate deterministically, e.g. shift a time window forward by a fixed offset each time, and have it respect the tabu list. This alone should free up most of ft10’s wasted time.  
Stagnation (optional): once all candidates of a cycle are tabu, combine two top candidates, e.g. the best block plus the best job. That’s still a fixed rule, so it doesn’t step into Policy C territory.  
For the report: swv12 is a good illustration of a limitation. Structural neighborhoods work well when the budget allows enough operations, but with many jobs per machine the free-y budget leaves too few operations to work with, and random’s breadth wins. It also motivates Policy C.  

## Prompt 9

Why does the anytime graph look so different for the different instances? Does this not show that the problem is not an early cycle into the fallback? In this case the solution quality sould completely stagnate, correct?  

## Response 9

You’re right, and I need to correct my earlier ranking. The fallback loop only occurs on ft10. On la21, ta01 and swv12 there isn’t a single fallback iteration. In their stagnation phases the policy keeps cycling through the regular types (CB, M, J, TW all appear at roughly equal frequency). So the fallback isn’t the general problem. It’s a symptom on one instance.  

And yes, if a run falls into the fallback, quality has to stagnate completely, because the same set is solved over and over. That’s exactly what ft10 shows: the last improvement is in iteration 15 at about 1.6 s, after which the curve stays flat at 1.1% until 60 s. The graph and the log are consistent.  

Why the curves look so different  
The main reason is how large the free budget is relative to the instance. The budget is measured in free order variables y (200–800). The total number of y variables per instance is m · n(n−1)/2, where n is the number of jobs and m the number of machines:  

| Instance | Size (jobs × machines) | Total y | Median free y (Policy B) | Share of the problem released per iteration | Curve shape |
|---|---|---|---|---|---|
| ft10 | 10 × 10 | 450 | 334 | ≈ 74% | sharp drop, then completely flat |
| la21 | 15 × 10 | 1,050 | 478 | ≈ 46% | stairs with long plateaus |
| ta01 | 15 × 15 | 1,575 | 489 | ≈ 31% | fast drop, long plateau, late steps |
| swv12 | 50 × 10 | 12,250 | 441 | ≈ 4% | slow, steady, small steps |

ft10: each subproblem is nearly the whole problem. After a few iterations the incumbent is a local optimum for almost every possible neighborhood. On top of that, the candidate pool is tiny (about 3 blocks, 10 machines, 10 jobs and a few windows), so it’s used up immediately, and only the fallback is left. A better fallback would help a little at most here. Gurobi on the full model, which finds the optimum in 10 s, is simply the right tool for this instance size.  
la21 and ta01: the neighborhoods are medium-sized, and there are enough candidates that the tabu list rarely runs empty. The plateaus come from the policy slowly walking through block × machine × job × window combinations around an unchanged incumbent. The budget also varies per iteration (the budget column), so the same candidate gives slightly different sets each time. Once in a while one of them hits, and you see a late step: la21 at 20, 23 and 33 s; ta01 at 32 s. So it isn’t complete stagnation, more like a very slow deterministic search through a fixed candidate list.  
swv12: each iteration only changes about 4% of the problem, using about 9 operations. Every improvement is small, so the curve falls gradually and never really converges within 60 s. Random wins here because its about 9 operations are spread across the whole schedule, while Policy B always looks at the same few critical spots.  
Revised assessment  

| Instance | Actual problem | Effect of fixing the fallback |
|---|---|---|
| ft10 | Fallback loop after the candidates are used up | Small, because the instance is nearly solved within a neighborhood anyway |
| la21, ta01 | Slow cycling through a fixed candidate list around the same incumbent | None |
| swv12 | Neighborhoods are too small and too concentrated for the instance size | None |

So the core weakness is that the selection is deterministic and depends only on the current incumbent. The fallback is just the most visible symptom of that on the smallest instance. That’s a nice argument for your report, and it’s what motivates Policy C: using the search history to decide when to switch the type or the size of the neighborhood.  

## Prompt 10

So you have no more obvious improvement ideas for policy B?  

## Response 10

Yes, I do have some. The earlier ideas were mostly about plugging leaks (fallback, budget). These go after the real weakness: the same few neighborhoods around a stuck incumbent. They’re all still static structural rules with no adaptation to search history, so they stay within Policy B and don’t overlap with Policy C. Ordered by expected impact:  

1. Block-border neighborhood across all critical blocks (based on the classic N5 idea).  
JSSP theory (Nowicki & Smutnicki) says a swap inside a critical block can only shorten the makespan if it involves the first two or last two operations of that block. Swaps in the middle can’t help. So instead of releasing one whole block plus its machine neighbors, release the first two and last two operations of every critical block at once, then fill by slack.  

Why it helps: it’s very targeted and changes several bottlenecks at the same time.  
Fits swv12 especially well, where the budget only allows about 9 operations. Right now those 9 go to one block. With this rule they’d go to the places where improvements are actually possible.  
2. Replace J with a critical-path segment.  
J barely touches the critical path (2–4 critical operations per set) and has one of the lowest improvement rates. A better neighborhood: walk along the critical path and release a consecutive segment of it, together with each operation’s machine predecessor. Unlike CB, this crosses machines but stays on the bottleneck. The candidates are the segments starting at position 1, 1 + s, 1 + 2s, …, so the policy automatically walks along the whole path.  

3. Fixed weighted rotation instead of a plain round-robin.  
Your data clearly shows CB working best on every instance. A fixed sequence like CB → M → CB → TW → CB → J gives the strongest type half of the iterations. It’s still a predefined schedule, not reacting to the search history, so it stays Policy B. (Policy C would decide this adaptively.)  

4. Let TW and the fallback sweep the whole schedule.  
TW currently always ranks the same “critical-dense” windows first, so it keeps looking at the same few time ranges. Instead, step through the horizon with a pointer: window 1, window 1 + offset, and so on, covering the whole schedule over time. The fallback can use the same mechanism, which also fixes the ft10 loop.  

5. Accept moves that keep the makespan (only if your course rules allow it).  
JSSP has huge plateaus: many different schedules with the same makespan. If the subproblem returns a different schedule with an equal makespan and the loop accepts it, the critical path changes, and with it all of Policy B’s candidates. That is probably the strongest single lever against the plateaus on la21 and ta01. But it changes the shared loop, not the selection logic, and the slide says only selection logic may differ. Either clarify it with your supervisor or apply it to all methods equally.  

What I’d expect:  

1 and 2: mainly swv12 and the plateaus on la21 and ta01.  
3: better early performance everywhere.  
4: mainly ft10.  
If you want, I can write an updated agent prompt with 1–4 as PolicyB_v2 so you can benchmark it against the current fill version.  

## Prompt 11

Create a prompt for PolicyB_v2 that uses your suggestions 1 and 3  

## Response 11

Here’s the prompt for your coding agent:  

````markdown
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

I deliberately kept the fallback unchanged, so any difference between _fill and _v2 comes only from BB and the rotation. Expect the biggest effect on swv12, where the small budget now goes to the block borders instead of one whole block.  

## Prompt 12 (enthält Output des Coding-Agents)

- [Anhang: `comparison.csv`]
- [Anhang: `policyB_log.csv`]

- [Anhang: `runs.csv`]

- [Anhang: `traces.csv`]
The output and benchmark results  

PolicyB_v2 is the best method on la21 and swv12, second-best on ft10, and slightly behind _fill on ta01. All four solutions passed the feasibility checker. Each method was run once with seed 42, so differences of a few makespan units are not meaningful.  

Final primal gap after 60 s:  

Instance    Gurobi    Random    Window    B _fill    B _v2  
ft10    0.00 %    3.98 %    0.86 %    1.08 %    0.65 % (936)  
la21    1.53 %    1.72 %    1.15 %    1.43 %    0.67 % (1053)  
ta01    1.14 %    5.52 %    1.38 %    1.71 %    1.79 % (1253)  
swv12    41.82 %    32.20 %    35.46 %    38.06 %    31.14 % (3938)  
Gurobi, random and window come from benchmark_prev, and _fill from benchmark_policyB_fill. All runs used identical settings.  

_fill vs. _v2 per instance:  

ft10    la21    ta01    swv12  
Primal gap    1.08 → 0.65 %    1.43 → 0.67 %    1.71 → 1.79 %    38.06 → 31.14 %  
Iterations    1700 → 1593    467 → 427    3229 → 2974    267 → 248  
Median subproblem time    0.016 → 0.017 s    0.018 → 0.020 s    0.015 → 0.014 s    0.077 → 0.112 s  
Share hitting the time limit    0 → 0 %    4.7 → 5.6 %    0 → 0 %    10.4 → 10.1 %  
Fallback iterations    1189 → 1112    0 → 0    0 → 0    0 → 0  
BB improvement rate (v2)    6/36 = 16.7 %    6/149 = 4.0 %    10/158 = 6.3 %    56/124 = 45.2 %  
CB improvement rate (_fill)    3/53 = 5.7 %    7/117 = 6.0 %    8/688 = 1.2 %    9/67 = 13.4 %  
M / J / TW rates (v2)    1.6 / 1.6 / 1.0 %    6.8 / 5.2 / 2.2 %    0.5 / 0.5 / 0.2 %    19.0 / 19.5 / 4.9 %  
M / J / TW rates (_fill)    1.2 / 1.6 / 1.2 %    4.3 / 1.7 / 4.3 %    0.4 / 0.7 / 0.4 %    7.5 / 9.0 / 4.5 %  
What the numbers show  

BB is the most productive type. On three of four instances it has the highest improvement rate, 2–5 times higher than CB. On la21, M is slightly ahead (6.8 % vs. 4.0 %).  
But BB is used far less than the cycle intends. It gets every second slot, yet BB iterations were 50 % on swv12, 35 % on la21, 5 % on ta01 and 2 % on ft10. The cause is the one I mentioned earlier: all BB candidates produce the same release set. After one non-improving BB iteration, BB stays tabu until the next improvement. On swv12, improvements come often and clear the tabu list, so BB almost reaches its intended share. On ta01 and ft10 it rarely does, which probably explains why v2 doesn't gain there.  
ft10 still gets stuck in the fallback in about 70 % of iterations (1112 of 1593). The fixed set of k lowest-slack operations repeats there.  
Budget check (test 4):  

Above the maximum (800 free y): 0 iterations in both variants. The budget n is never exceeded either.  

Below the minimum (200 free y), v2 vs. _fill:  

Instance    v2    _fill  
ft10    7 of 1593 (0.44 %)    6 of 1701 (0.35 %)  
la21    2 of 427 (0.47 %)    1 of 467 (0.21 %)  
ta01    24 of 2975 (0.81 %)    29 of 3229 (0.90 %)  
swv12    15 of 248 (6.0 %)    19 of 267 (7.1 %)  
So v2 is minimally worse on ft10 and la21 (1 extra iteration each) and better on ta01 and swv12. Strictly, "no worse than _fill" is therefore not met everywhere, but the differences are single iterations.  

Use of the budget: the median ratio of free y to budget is the same in both (0.99; swv12 0.96). The per-type shares below the target n are also similar (about 77–100 %). This is the usual small undershoot of the fill logic.  

## Response 12

The agent’s report holds up. I checked it against the full log and traces, and the anytime metric tells the same story as the final gaps.  

Anytime performance (primal integral, lower = better)  

| Instance | Gurobi | Random | Window | B _fill | B _v2 |
|---|---|---|---|---|---|
| ft10 | 0.53 | 4.17 | 1.52 | 1.31 | 1.07 |
| la21 | 3.47 | 2.06 | 2.28 | 3.38 | 1.90 |
| ta01 | 2.80 | 6.35 | 2.34 | 2.05 | 2.09 |
| swv12 | 43.36 | 36.20 | 40.14 | 39.38 | 36.26 |

v2 has the best or near-best anytime performance on every instance except ft10, where nothing beats Gurobi. Two results stand out:  

swv12: v2 moves from 38.1% to 31.1% final gap. That’s exactly where the N5 reasoning predicted the gain: the small budget now goes to the block borders instead of one whole block.  
la21: v2 is ahead from 1 s onward (6.9% vs 11.0% for _fill), and its anytime score drops from 3.38 to 1.90.  
The weak spot: a flaw in my BB design  
The agent’s diagnosis is right, and the flaw is in my spec. I made BB candidates distinct only through the cyclic starting block. But each block contributes just 2–4 border operations: the median is 8–12 border operations in total, across about 3 blocks. So every block’s borders always fit into the budget, and all B candidates end up as the same set. After one BB iteration with no improvement, BB stays tabu until the next improvement anywhere.  

You can see this in the logs:  

ta01: the last improvement is in iteration 254 (about 5.8 s). In the remaining ~2,700 iterations BB runs only 77 times; the rest go to TW (1,037), M (853) and J (754), which have improvement rates around 0.5%. That’s why ta01 doesn’t gain from v2.  
ft10: BB accounts for only 2% of iterations, and the fallback for 70%.  
swv12: improvements happen often, so the tabu list keeps getting cleared. BB reaches its intended 50% share there, with a 45% improvement rate.  
Fix: make the BB candidates genuinely different.  

Candidate 0: the borders of all blocks plus slack fill, exactly as now.  
Candidate i (i = 1…B): only the borders of block i. Fill first with machine neighbors of block i, alternating before and after (the old CB expansion), then by slack.  
That gives B + 1 genuinely different sets. BB then keeps working through its own candidates instead of handing over to M, J and TW. It’s still a static rule, so it stays Policy B.  

Other points  
ft10 fallback: the remaining 70% fallback share is now the obvious next thing to fix. Use the rotating fallback (idea 4) so it stops repeating one set. Make it a separate step after the BB fix, so each change can be attributed on its own.  
Budget: the undershoot is negligible, at most one extra iteration on ft10 and la21. You can mention it in a footnote in the report.  
Noise: I agree that differences of a few makespan units don’t mean much in a single run. The policy is deterministic, but subproblem time limits make the runs timing-dependent. If time allows, run 3–5 repetitions (even with the same seed). For the report, the primal integral is more robust than the final gap, since one late lucky step changes it only a little.  
Want a short follow-up prompt for the agent covering the BB candidate fix as PolicyB_v3?  

## Prompt 13

Make a prompt only for the BB fix  

## Response 13

````markdown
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

Splitting the BB improvement rate into candidate 0 and candidates 1…B shows you which part of BB actually brings the gains. That’s useful for the report.  

## Prompt 14

Explain the change idea to me again?  

## Response 14

The problem in v2  
BB was meant to release the borders of the critical blocks, meaning the first two and last two operations of each block. Theory says that’s where swaps can shorten the makespan.  

In v2, the different BB candidates were only supposed to differ in which block they start with: candidate 1 starts with block 1, candidate 2 with block 2, and so on. Starting order only matters, though, if the budget runs out before all blocks are included.  

In practice there are about 3 critical blocks, each contributing only 2–4 border operations, so about 8–12 operations in total. These always fit into the budget. So every candidate contains all borders of all blocks, plus the same slack fill on top. Candidate 1, candidate 2 and candidate 3 are the same set.  

The consequence:  

BB is tried once and doesn’t improve, so this one set goes on the tabu list.  
The next time it’s BB’s turn, all of its “candidates” are that same tabu set, so BB is skipped.  
That repeats until some other neighborhood finds an improvement and the tabu list gets cleared.  
So BB, the most productive type, is effectively blocked for long stretches. On ta01 it got only 5% of iterations, and on ft10 2%.  

The fix in v3  
BB gets genuinely different candidates:  

Candidate 0, “all borders”: the same as before. The borders of all blocks, filled up by slack. This works on several bottlenecks at once.  
Candidate i, “one block in depth”: only the borders of block i, then filled up with that block’s neighbors on the same machine (one before, one after, two before, two after, …). This works intensively on one bottleneck and also gives Gurobi room to move operations into or out of that block.  
Example  
Three critical blocks: B1 on machine 2, B2 on machine 5, B3 on machine 8.  

| Candidate | Released set |
|---|---|
| 0 | borders of B1 + B2 + B3, filled up by slack |
| 1 | borders of B1 + neighbors on machine 2 |
| 2 | borders of B2 + neighbors on machine 5 |
| 3 | borders of B3 + neighbors on machine 8 |

Suppose candidate 0 doesn’t improve and becomes tabu. The next time it’s BB’s turn, it now takes candidate 1 instead of being skipped. If that doesn’t help either, candidate 2 comes next, and so on. BB only hands its slot to the other types once all four sets have been tried without success.  

Why this should help  
BB keeps its intended 50% share for much longer, even when the search is stuck. That should matter most on ta01 and ft10, where BB was barely used.  
Two strategies, both based on the critical path: “many bottlenecks a little” (candidate 0) and “one bottleneck thoroughly” (candidates 1…B).  
Only BB changes. Rotation, budget, tabu and everything else stay as in v2, so any difference between v2 and v3 in the benchmark can be traced back to this one change.  

## Prompt 15 (enthält Output des Coding-Agents)

v3 brings no gain: the new single-block BB candidates (1…B) did not produce a single improvement on any instance. Every BB improvement in v3 came from candidate 0, which is the same set as v2's BB. All 8 solutions passed the feasibility checker.  

v2 vs. v3 (60 s, run together in results/benchmark_policyB_v3/):  

|  | ft10 v2 / v3 | la21 v2 / v3 | ta01 v2 / v3 | swv12 v2 / v3 |
|---|---|---|---|---|
| Final primal gap | 0.65 / 0.65 % | 1.82 / 0.67 % | 1.79 / 1.79 % | 31.14 / 36.00 % |
| Primal integral (mean gap over 0–60 s) | 0.99 / 0.99 % | 2.33 / 1.60 % | 2.08 / 2.08 % | 36.25 / 37.90 % |
| Iterations | 1596 / 1562 | 666 / 1144 | 3005 / 2963 | 248 / 242 |
| BB / M / J / TW / fallback share, v2 | 2 / 8 / 8 / 12 / 70 % | 26 / 24 / 25 / 25 / 0 % | 5 / 31 / 27 / 37 / 0 % | 50 / 17 / 17 / 17 / 0 % |
| BB / M / J / TW / fallback share, v3 | 7 / 7 / 6 / 10 / 70 % | 48 / 17 / 17 / 17 / 0 % | 12 / 29 / 26 / 33 / 0 % | 50 / 17 / 17 / 17 / 0 % |
| BB improvement rate, candidate 0 | 6/36 / 6/36 (16.7 %) | 6/176 (3.4 %) / 7/239 (2.9 %) | 10/158 (6.3 %) / 10/149 (6.7 %) | 56/124 (45.2 %) / 28/86 (32.6 %) |
| BB improvement rate, candidates 1…B (v3 only) | 0/79 | 0/310 | 0/212 | 0/34 |
| Fallback iterations | 1115 / 1087 | 0 / 0 | 0 / 0 | 0 / 0 |
| Iteration of last improvement | 12 / 12 | 156 / 550 | 254 / 254 | 247 / 146 |

What the numbers show  

The fix works mechanically. BB now gets far more slots: 48 % instead of 26 % on la21, 12 % instead of 5 % on ta01, 7 % instead of 2 % on ft10.  
The extra slots are wasted. The single-block candidates improved nothing in 635 attempts across the four instances. This fits the N5 reasoning: what helps is releasing the borders of all blocks at once. One block plus its machine neighbours doesn't.  
On swv12, v3 is clearly worse. Improvements happen often there and keep clearing the tabu list. Whenever candidate 0 fails, v2 hands the BB slot to M or J (about 19 % improvement rate on swv12); v3 gives it to an unproductive single-block candidate instead. Candidate 0 was also tried less often (86 vs. 124 times).  
The la21 advantage is most likely noise. In the previous run, v2 reached exactly the same 1053 (0.67 %) on la21. Here it got 1065. Runs are deterministic in their choices, but how many iterations fit into 60 s varies, especially when some subproblems hit the 1-s limit.  
On ft10 and ta01 the results are identical. ft10 makes its last improvement in iteration 12 and then sits in the fallback for 70 % of the run, in both versions.  
Budget (test 6), iterations below 200 / above 800 free y:  

ft10: v2 7 (0.44 %), v3 5 (0.32 %)  
la21: v2 3 (0.45 %), v3 7 (0.61 %)  
ta01: v2 25 (0.83 %), v3 26 (0.88 %)  
swv12: v2 15 (6.05 %), v3 15 (6.20 %)  
Above 800, or above the iteration's budget n: 0 in every run.  
In v3, BB accounts for 4 of the cases below 200 on la21 and ta01. That happens when a single block's expansion stops early because the next operation would exceed the budget.  
Changes  

src/structure_based.jl:  
New helper _expansion_order, extracted from CB's inline expansion (alternating before/after along the machine). CB now uses it; its behaviour is unchanged.  
bb_candidates(...; single_focus): with true, it builds candidate 0 (all borders, identical to v2) plus candidates 1…B (one block's borders plus machine expansion within the budget).  
policyB_select(...; bb_focus): passes the variant through, skips duplicate sets within a type (this never changes the result) and returns bb_candidate_index.  
StructuralPolicyState.bb_focus and policyB_v3_selector().  
The log has a new column bb_candidate_index (0…B for v3, missing otherwise).  
src/JSSPLab.jl: exports policyB_v3_selector.  
scripts/benchmark_window.jl: registers PolicyB_StructureBased_v3.  
test/runtests.jl: v3 tests.  
Tests: all 837 pass.  

Unchanged variants: the original, _fill and v2 produce exactly the same release sets as the saved previous version, checked side by side on ft10, la21 and swv12.  
Candidate 0 is identical to v2's BB set.  
Candidate i contains block i's border operations, followed by the machine neighbours in alternating before/after order.  
Tabu progression: successive BB slots run through the distinct candidates in order, then fall through to the next type.  
Determinism, budget and feasibility are checked in the real loop.  
Correction to the test spec: the candidates are not always B+1 distinct sets. On ft10's start solution, block 1 covers all 10 operations of machine 8, so its single-block set equals candidate 0 and is skipped as a duplicate. The tests now check the distinct candidates in order.  
Run command  

````sh
julia --project=. scripts/benchmark_window.jl --methods=PolicyB_StructureBased_v2,PolicyB_StructureBased_v3 --out=benchmark_policyB_v3 --reuse=benchmark_prev
````

From Julia, v3 alone: random_fao(inst; select_free = policyB_v3_selector()).  

Recommendation: keep v2 as the Policy B version for the final benchmark. One alternative would be to vary the BB candidates in which border operations they combine across blocks, rather than in focusing on a single block. Given these numbers, I'd only try that if you have time left.  

## Response 15

I agree with the agent: keep v2 as the final Policy B. My v3 idea didn’t work. The single-block candidates (1…B) improved nothing in 635 attempts, while taking slots from types that do improve. That’s especially visible on swv12, where v3 is clearly worse.  

Why the single-block candidates fail  
The likely reason is that a JSSP schedule usually has several critical paths at the same time. The makespan only drops if every critical path gets shorter. Freeing one block, plus its neighbors on that machine, can shorten at most the paths that run through that block. The others still hold the makespan at C_max.  

Candidate 0 works because it frees the borders of all blocks at once, so Gurobi can break every critical path in one step. And if candidate 0 has already failed for the current incumbent, a smaller version of it focused on one block is unlikely to succeed. That’s why the extra BB slots in v3 are wasted.  

This is a useful point for your report. Structure only helps if the neighborhood covers the whole bottleneck. That’s both the explanation for v2’s gains over _fill and the reason v3 failed.  

Noise  
On la21, the same v2 code gave 1053 in one run and 1065 in the other, about 1.1 percentage points apart. That’s roughly the size of most of the differences between Policy B variants. So the solid result is only swv12: v2 (31%) vs. _fill (38%). That’s large and reproduced exactly in both runs. Everything else between variants, I’d describe as “about equal”.  

What I’d do next  
Freeze v2 as the official Policy B, along with the agent’s conclusion that v3 was tested and rejected. This can go in your report as one sentence.  
Optional, cheap: the rotating fallback for ft10. It’s the only remaining structural leak: 70% of iterations repeat one set. Expect it to help ft10 only a little, though, because 74% of the problem is already released every iteration.  
For the final benchmark: if time allows, run 3–5 repetitions per method, and report the primal integral along with the final gap.  
Then I’d move on to Policy C. Your results for B already show what an adaptive rule should react to: when the search stalls, and which type is still productive on which instance.  

