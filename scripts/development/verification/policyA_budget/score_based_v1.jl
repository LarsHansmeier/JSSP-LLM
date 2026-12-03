# [repository note] Policy A v1 as of 2026-11-23 (age term), recovered from the session transcript; used only by replay.jl.
# =============================================================================
# score_based.jl — Policy A: score-based release (deterministic)
# =============================================================================
#
# Plugs into the existing Fix-and-Optimize loop (random_fao) as `select_free`;
# start solution, model, fixing, warm start, time limits, acceptance and logging
# are unchanged. Only the choice of released operations differs.
#
# Release size: the loop passes the shared per-iteration y budget n (drawn from
# n_free_min:n_free_max, capped at FREE_CAP of all machine pairs). It is converted
# into an operation count k = max(1, floor(n / (n_jobs - 1))): every operation has
# n_jobs - 1 pairs on its machine, so releasing k operations frees at most n y.
#
# Released y (rule "any"): y[(a,b)] is free if a ∈ R or b ∈ R, otherwise fixed.
#
# Features of operation o = (i, j) (job i, position j), from the CURRENT incumbent,
# each in [0, 1] (denominator 0 -> feature 0):
#   f1 remaining work   = Σ_{l ≥ j} p[i,l] / max_i' Σ_l p[i',l]
#   f2 machine load     = L[machine[i,j]] / max_m L[m],  L[m] = Σ p of operations on m
#   f3 local waiting    = W[i,j] / max W,  W[i,j] = S[i,j] - (S[i,j-1] + p[i,j-1]), W[i,1] = S[i,1]
#   f4 age              = min(1, (t - τ[o]) / T),  T = ceil(N / k),  τ[o] = last iteration
#                         in which o was released (never released -> f4 = 1)
#   score = 0.35 f3 + 0.25 f1 + 0.25 f2 + 0.15 f4
# Selection: sort by score descending, ties by smaller job, then smaller position;
# R = top k; τ[o] = t for o ∈ R.
# =============================================================================

"Operation count k for Policy A from the shared y budget n (see file header)."
policyA_k(inst::JSSPInstance, n_free_y::Int) =
    inst.n > 1 ? clamp(fld(n_free_y, inst.n - 1), 1, length(operations(inst))) :
                 length(operations(inst))

"""
    policyA_scores(inst, incumbent, t, last_rel, k) -> Vector of NamedTuples

Features f1–f4 and score of every operation, sorted by score descending (ties: smaller
job, then smaller position). `last_rel[o]` = last iteration in which o was released.
"""
function policyA_scores(inst::JSSPInstance, incumbent::Schedule, t::Int,
                        last_rel::Dict{Tuple{Int,Int},Int}, k::Int)
    p, S = inst.ptime, incumbent.start
    ops = operations(inst)
    N = length(ops)
    T = ceil(Int, N / k)

    maxjob = maximum(sum(p[i, :]) for i in 1:inst.n)
    load = [sum(p[i, j] for (i, j) in ops_on_machine(inst, m); init = 0) for m in 1:inst.m]
    maxload = maximum(load)
    W(i, j) = S[i, j] - (j == 1 ? 0 : S[i, j-1] + p[i, j-1])
    maxW = maximum(W(i, j) for (i, j) in ops)

    nz(x, d) = d > 0 ? x / d : 0.0
    scored = map(ops) do (i, j)
        f1 = nz(sum(p[i, j:end]), maxjob)
        f2 = nz(load[inst.machine[i, j]], maxload)
        f3 = nz(W(i, j), maxW)
        f4 = min(1.0, (t - get(last_rel, (i, j), -10^9)) / T)
        (op = (i, j), f1 = f1, f2 = f2, f3 = f3, f4 = f4,
         # explicit `*`: in Julia `0.35f3` would be the Float32 literal 350.0
         score = 0.35 * f3 + 0.25 * f1 + 0.25 * f2 + 0.15 * f4)
    end
    return sort!(scored; by = s -> (-s.score, s.op[1], s.op[2]))
end

"""
    policyA_release(inst, incumbent, t, last_rel, k) -> Vector{Tuple{Int,Int}}

Release set R = top k operations by score; sets `last_rel[o] = t` for o ∈ R.
"""
function policyA_release(inst::JSSPInstance, incumbent::Schedule, t::Int,
                         last_rel::Dict{Tuple{Int,Int},Int}, k::Int)
    R = [s.op for s in policyA_scores(inst, incumbent, t, last_rel, k)[1:k]]
    foreach(o -> last_rel[o] = t, R)
    return R
end

"""
    policyA_selector() -> select_free function for random_fao

Creates Policy A with a fresh release history τ (call once per run, so runs are
independent). The returned function has the `select_free` signature; it ignores
`rng` (fully deterministic) and frees all machine pairs with at least one operation
in R. Iteration t = length(history) + 1.
"""
function policyA_selector()
    last_rel = Dict{Tuple{Int,Int},Int}()
    return function policyA_free(inst, incumbent, history, rng, n_free_y)
        t = length(history) + 1
        R = Set(policyA_release(inst, incumbent, t, last_rel, policyA_k(inst, n_free_y)))
        return [(a, b) for (a, b) in machine_pairs(inst) if a in R || b in R]
    end
end
