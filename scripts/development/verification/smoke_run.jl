#!/usr/bin/env julia
# =============================================================================
# smoke_run.jl — deterministic smoke run for the repository refactoring (REFACTOR_PLAN.md, steps 2 and 4)
#
#   julia --project=. scripts/development/verification/smoke_run.jl <output.csv>
#
# Runs Random, Policy A (budget fill), Policy B v2 and Policy C v3 with the shared fix-and-optimize loop
# (`random_fao`) on ft06 and la16, seed 42, one thread. The run length is limited by ITERATIONS, not by
# wall time: a wrapper around `select_free` returns the loop's existing STOP_SEARCH signal once the loop
# has made ITERATIONS calls. Sub-problem and overall time limits are set far above what these small
# instances need, so no limit is hit and the result does not depend on machine speed. The full model
# (`solve_model`) is solved to optimality on ft06.
# Writes one row per instance × method: final makespan, number of iterations, the sequence of accepted
# sub-problem makespans, Gurobi statuses and free-y counts (for comparison before/after the refactoring).
# Uses only the public interface of src/JSSPLab.jl; changes nothing in src/.
# =============================================================================
import Pkg
const _ROOT = normpath(joinpath(@__DIR__, "..", "..", ".."))
Base.active_project() == joinpath(_ROOT, "Project.toml") || Pkg.activate(_ROOT; io = devnull)
using CSV, DataFrames
include(joinpath(_ROOT, "src", "JSSPLab.jl"))
using .JSSPLab

const ITERATIONS = 40
const INSTANCES = ["ft06", "la16"]
const N_FREE_MIN, N_FREE_MAX = 50, 300       # varies the drawn budget; capped by FREE_CAP as usual

"Wraps a select_free function: STOP_SEARCH once ITERATIONS calls have been made."
capped(sel) = (inst, incumbent, history, rng, n) -> length(history) >= ITERATIONS ? JSSPLab.STOP_SEARCH :
                                                     sel(inst, incumbent, history, rng, n)

selectors() = [("Random", random_free), ("Policy A (fill)", policyA_selector(fill_budget = true)),
               ("Policy B v2", policyB_v2_selector()), ("Policy C v3", policyC_v3_selector(n_free_min = N_FREE_MIN, n_free_max = N_FREE_MAX))]

function main(out)
    rows = DataFrame()
    inst0 = load_jsplib("ft06")
    full = solve_model(inst0; time_limit = 600, threads = 1, seed = 42, silent = true)
    push!(rows, (instance = "ft06", method = "Full model", iterations = 0, final_makespan = full.incumbent,
                 status = string(full.status), accepted_makespans = "", sub_status = "", n_free_y = ""))
    for name in INSTANCES
        inst = load_jsplib(name)
        for (lab, sel) in selectors()                      # fresh selector state per run
            res = random_fao(inst; time_limit = 600.0, sub_time_limit = 60.0, n_free_min = N_FREE_MIN,
                             n_free_max = N_FREE_MAX, seed = 42, threads = 1, select_free = capped(sel))
            h = res.iterations
            push!(rows, (instance = name, method = lab, iterations = length(h), final_makespan = res.incumbent,
                         status = res.status,
                         accepted_makespans = join([string(r.sub_makespan) for r in h if r.accepted], ";"),
                         sub_status = join(unique(string.(getproperty.(h, :sub_status))), ";"),
                         n_free_y = join(string.(getproperty.(h, :n_free_y)), ";")))
            println("$name  $lab: $(length(h)) iterations, makespan $(res.incumbent)")
        end
    end
    CSV.write(out, rows)
    println("wrote $out")
end

main(isempty(ARGS) ? error("usage: smoke_run.jl <output.csv>") : ARGS[1])
