# Replays the development runs (ft10, la21, ta01, swv12; seed 42) of Random and Policy A v1/v2/v3 for exactly the
# recorded number of iterations, to obtain the drawn target n and the free y of every iteration (not logged in the
# original runs). Each replay is compared with the recorded median free y, incumbent sequence and final makespan.
#   julia --project=. scripts/development/verification/policyA_budget/replay.jl     → summary.csv next to this file (≈ 16 min)
const ROOT = normpath(joinpath(@__DIR__, "..", "..", "..", ".."))
using CSV, DataFrames, Statistics
include(joinpath(ROOT, "src", "JSSPLab.jl")); using .JSSPLab
module V1; using ..JSSPLab; include(joinpath(@__DIR__, "score_based_v1.jl")); end
const D = joinpath(ROOT, "results", "development")
const R = [("Random", "benchmark_policyA_v2", "random", () -> random_free),
           ("A v1", "benchmark_policyA_v1", "PolicyA_ScoreBased", () -> V1.policyA_selector()),
           ("A v2", "benchmark_policyA_v2", "PolicyA_ScoreBased", () -> policyA_selector()),
           ("A v3", "benchmark_policyA_v3", "PolicyA_ScoreBased", () -> policyA_selector(fill_budget = true))]
random_fao(load_jsplib("ft06"); time_limit = 1.0); keep_awake()
dd(z) = [x for (k, x) in enumerate(z) if k == 1 || x != z[k-1]]
out = DataFrame()
for i in ["ft10", "la21", "ta01", "swv12"], (lab, f, m, mk) in R
    inst = load_jsplib(i)
    r = only(eachrow(filter(x -> x.instance == i && x.method == m, CSV.read(joinpath(D, f, "runs.csv"), DataFrame))))
    rec = filter(x -> x.instance == i && x.method == m, CSV.read(joinpath(D, f, "traces.csv"), DataFrame))
    N = r.iterations; sel = mk(); ns = Int[]
    g = (a, c, h, rng, n) -> length(h) >= N ? STOP_SEARCH : (push!(ns, n); sel(a, c, h, rng, n))
    res = random_fao(inst; time_limit = 240.0, ub = makespan(inst, initial_schedule(inst)), select_free = g)
    h = res.iterations; fr = [x.n_free_y for x in h]; nd = ns[1:length(fr)]
    a = dd([t.incumbent for t in res.trace]); b = dd(sort(rec, :time).incumbent)
    push!(out, (version = lab, instance = i, iterations_recorded = N, iterations_replayed = length(fr),
                median_free_recorded = r.median_n_free_y, median_free = median(fr), median_n = median(nd), min_n = minimum(nd),
                min_free = minimum(fr), share_below_200 = mean(fr .< 200), share_below_n = mean(fr .< nd),
                share_above_n = mean(fr .> nd), time_limited = count(x -> x.sub_status == "TIME_LIMIT", h),
                incumbent_recorded = r.incumbent, incumbent = res.incumbent, same_incumbent_sequence = a == b))
    CSV.write(joinpath(@__DIR__, "summary.csv"), out); println(lab, " ", i); flush(stdout)
end
println("DONE")
