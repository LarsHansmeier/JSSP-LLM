# =============================================================================
# benchmark_large_seeds.jl — any instance group (v1 / v2 / v3) of the large benchmark with any seed
# =============================================================================
#
# Generated as a mechanical copy of scripts/benchmark_large_v3.jl (← benchmark_large_v2_seed.jl ←
# benchmark_large_v2.jl). Unchanged: run order, crash safety (.tmp → atomic rename → DONE, restart
# skips DONE runs), stall check after every run (1 rerun, then mark), the workers (scripts/benchmark_seed.jl
# --worker --seed, scripts/cpsat_jssp.py --seed), CP-SAT validation, check, aggregation and plots.
# Changes:
#   * --group=v1|v2|v3 selects the instances; reference values are copied unchanged from the group's
#     seed-42 folder (results/benchmark_large_<group>/reference_values.csv)
#   * output results/benchmark_large_<group>_seed<seed>; seed-42 folders are read only; for seed 43 only
#     results/benchmark_large_v1_seed43 may be written, and only with the CP-SAT methods (Part A)
#   * progress.csv has a seed column; --env-file= (default environment.txt); --no-aggregate
#   * CP-SAT hints are checked against the initial makespans of the folder's / the seed-42 runs
#   * --dry-run prints every planned run; --seed-compare compares with seed 42 (v1: + benchmark_large_cpsat_v1)
#   * --combined-13x2 (rebuild) and --combined-13x3 (seeds 42, 43, 44)
#
#   julia --project=. scripts/benchmark_large_seeds.jl --group=v1 --seed=44 [--dry-run|--check|--aggregate|--seed-compare]
#   julia --project=. scripts/benchmark_large_seeds.jl --group=v1 --seed=43 --methods=CPSAT_1w,CPSAT_8w \
#         --out=benchmark_large_v1_seed43 --env-file=environment_cpsat_seed43.txt --no-aggregate      # Part A
#   julia --project=. scripts/benchmark_large_seeds.jl --combined-13x2 | --combined-13x3
# =============================================================================

import Pkg
Pkg.activate(normpath(joinpath(@__DIR__, "..")); io = devnull)
ENV["GKSwstype"] = "100"     # GR without window (file output)

module JSSPLabLargeSeeds

using CSV, DataFrames, Dates, Plots, Statistics
include(joinpath(@__DIR__, "..", "src", "JSSPLab.jl"))
using .JSSPLab

const ROOT = normpath(joinpath(@__DIR__, ".."))
const PY = joinpath(ROOT, ".venv-cpsat", "bin", "python")
const V2_OUT = "benchmark_large_v2"            # (read only)
const GROUPS = Dict("v1" => ["ta41", "ta61", "swv12", "ta71"], "v2" => ["swv11", "ta31", "ta51", "ta72"],
                    "v3" => ["ta21", "yn1", "ta42", "ta62", "swv13"])
const GROUP = Ref("")                          # set from --group
const BASE42 = Ref("")                         # seed-42 folder of the group (references, comparison)
const INSTANCES = String[]                     # instances of the group
const ENVFILE = Ref("environment.txt")         # --env-file (Part A: do not overwrite environment.txt)
const NOAGG = Ref(false)                       # --no-aggregate
const OUR = ["random", "gurobi", "PolicyA_ScoreBased_fill", "PolicyB_StructureBased_v2", "PolicyC_Dynamic_v3"]
const FAO = filter(!=("gurobi"), OUR)
const CPSAT = Dict("CPSAT_1w" => 1, "CPSAT_8w" => 8)
const ALL = vcat(OUR, ["CPSAT_1w", "CPSAT_8w"])
const SEED = Ref(44)                           # set from --seed (the only change)
const Y_MIN, Y_MAX, SUB_T, THREADS = 250, 4000, 7.5, 1      # as in scripts/benchmark_large.jl
const SHORT = Dict("random" => "random", "gurobi" => "gurobi", "PolicyA_ScoreBased_fill" => "A v2",
                   "PolicyB_StructureBased_v2" => "B v2", "PolicyC_Dynamic_v3" => "C v3",
                   "CPSAT_1w" => "CPSAT_1w", "CPSAT_8w" => "CPSAT_8w")
const STYLE = Dict("random" => (:seagreen, :dash), "gurobi" => (:royalblue, :solid),
                   "PolicyA_ScoreBased_fill" => (:purple, :solid),
                   "PolicyB_StructureBased_v2" => (:teal, :solid),
                   "PolicyC_Dynamic_v3" => (:darkgreen, :dot),
                   "CPSAT_1w" => (:darkorange, :solid), "CPSAT_8w" => (:red, :dash))
# reference values: JSPLIB metadata; optimizizer.com only where JSPLIB has none (as for ta71)
# reference values: read from the group's seed-42 folder (reference_values.csv is copied unchanged)
const REFS = Dict{String,Tuple{Int,String,Any,Any}}()     # (reference, source, proven optimal, LB)

base(out) = joinpath(ROOT, "results", out)
final_dir(out, i, m) = joinpath(base(out), "runs", "$(i)__$(m)")
tmp_dir(out, i, m) = final_dir(out, i, m) * ".tmp"
is_done(out, i, m) = isfile(joinpath(final_dir(out, i, m), "DONE"))

"Log line with timestamp, flushed immediately (stdout is a file under nohup)."
say(args...) = (println(now(), "  ", args...); flush(stdout))

# --- durable file writes -----------------------------------------------------------------
fsync_io(io) = (flush(io); ccall(:fsync, Cint, (Cint,), fd(io)))
"Write `df` to `path` atomically: temp file, fsync, rename."
function write_durable(path, df::DataFrame)
    tmp = path * ".part"
    open(tmp, "w") do io
        CSV.write(io, df)
        fsync_io(io)
    end
    mv(tmp, path; force = true)
end
function touch_durable(path)
    open(io -> fsync_io(io), path, "w")
end

# --- order --------------------------------------------------------------------------------
"Our five methods interleaved exactly as in benchmark_large_v1, then all CPSAT_1w, then all CPSAT_8w."
function run_order(insts, methods)
    ours = [m for m in OUR if m in methods]
    seq = [(insts[i], ours[mod1(i + r - 1, length(ours))]) for r in 1:length(ours) for i in eachindex(insts)]
    for v in ("CPSAT_1w", "CPSAT_8w")
        v in methods && append!(seq, [(i, v) for i in insts])
    end
    return seq
end

# --- reference values / environment ----------------------------------------------------------
"Copy reference_values.csv unchanged from the group's seed-42 folder (same values as all earlier seeds)."
function write_references(out, insts)
    src = joinpath(base(BASE42[]), "reference_values.csv")
    dst = joinpath(base(out), "reference_values.csv")
    abspath(src) == abspath(dst) || cp(src, dst; force = true)
end

function write_environment(out, n_runs, T)
    gv = let a = Ref{Cint}(), b = Ref{Cint}(), c = Ref{Cint}()
        JSSPLab.Gurobi.GRBversion(a, b, c); "$(a[]).$(b[]).$(c[])"
    end
    sh(c) = strip(read(c, String))
    cpu, p, e = sh(`sysctl -n machdep.cpu.brand_string`), sh(`sysctl -n hw.perflevel0.physicalcpu`), sh(`sysctl -n hw.perflevel1.physicalcpu`)
    mem = parse(Int, sh(`sysctl -n hw.memsize`)) ÷ 2^30
    py = sh(`$PY -c "import sys; print(sys.version.split()[0])"`)
    ort = sh(`$PY -c "import ortools; print(ortools.__version__)"`)
    open(joinpath(base(out), ENVFILE[]), "w") do io
        println(io, "machine: $cpu, $(Sys.CPU_THREADS) cores ($p performance + $e efficiency), $mem GB RAM, macOS $(sh(`sw_vers -productVersion`))")
        println(io, "julia: $(VERSION), gurobi: $gv, python: $py (project venv .venv-cpsat), ortools: $ort")
        println(io, "runs: $n_runs, $(T) s each, strictly sequential (one process at a time), not in parallel with other benchmarks")
        println(io, "our methods: $(join(OUR, ", ")) via scripts/benchmark_seed.jl --worker --seed=$(SEED[]) (same worker code as v2, one Julia process per run, ft06 warm-up)")
        println(io, "  free-y range [$Y_MIN, $Y_MAX] (capped by FREE_CAP = $FREE_CAP), y_floor = effective range minimum for A v2 and B v2,")
        println(io, "  sub-problem TimeLimit $SUB_T s, Gurobi Threads = $THREADS, Seed = $(SEED[]), start = initial_schedule, Big-M ub = its makespan")
        println(io, "CP-SAT: CPSAT_1w = num_workers 1, CPSAT_8w = num_workers 8; random_seed $(SEED[]), hint = initial_schedule (+ its makespan), other parameters default")
        println(io, "note: the machine has only $p performance cores, so the 8-worker variant also runs on efficiency cores")
        println(io, "crash safety: runs/<inst>__<method>.tmp → atomic rename → DONE; see header of scripts/benchmark_large_v2.jl; stall check after every run (scripts/stall_check.py)")
        println(io, "written: $(now())")
    end
end

# --- start-up cleanup ----------------------------------------------------------------------
"Kill a still-running child of a killed driver (pid recorded in child.pid), if it is one of ours."
function kill_orphan(dir)
    f = joinpath(dir, "child.pid")
    isfile(f) || return
    pid = tryparse(Int, strip(read(f, String)))
    pid === nothing && return
    cmdline = try strip(read(`ps -p $pid -o command=`, String)) catch; "" end
    if occursin("benchmark_seed.jl", cmdline) || occursin("cpsat_jssp.py", cmdline)
        say("killing orphaned child $pid ($(first(cmdline, 80)))")
        run(ignorestatus(`kill -9 $pid`))
        sleep(1)
    end
end

"Delete every run folder that is not complete (no DONE); returns the deleted names."
function cleanup(out)
    runs = joinpath(base(out), "runs")
    removed = String[]
    for d in readdir(runs)
        p = joinpath(runs, d)
        isdir(p) || continue
        # complete only at the final name with DONE (never a *.tmp / *.FAILED folder)
        !endswith(d, ".tmp") && !endswith(d, ".FAILED") && isfile(joinpath(p, "DONE")) && continue
        kill_orphan(p)
        rm(p; recursive = true, force = true)
        push!(removed, d)
    end
    return removed
end

function load_progress(out)
    f = joinpath(base(out), "progress.csv")
    if isfile(f)
        df = CSV.read(f, DataFrame; types = String)
        for c in names(df)
            df[!, c] = coalesce.(df[!, c], "")
        end
    else
        df = DataFrame(instance = String[], method = String[], seed = String[], start = String[], finish = String[], status = String[])
    end
    hasproperty(df, :seed) || insertcols!(df, 3, :seed => fill("", nrow(df)))
    for r in eachrow(df)
        r.status == "running" || continue
        if is_done(out, r.instance, r.method)
            r.status = "done"
        else
            r.status = "interrupted"
            r.finish = "restart $(now())"
        end
    end
    return df
end

# --- one run -------------------------------------------------------------------------------
"Run a child process (stdout+stderr → log), recording its pid in `dir`/child.pid."
function run_child(cmd, dir, log)
    p = run(pipeline(cmd; stdout = log, stderr = log); wait = false)
    open(io -> (print(io, getpid(p)); fsync_io(io)), joinpath(dir, "child.pid"), "w")
    wait(p)
    return success(p)
end

read_matrix(path) = Matrix{Int}(CSV.read(path, DataFrame))

"Our methods: worker of scripts/benchmark_seed.jl (seed parameter), then an independent check of schedule.csv."
function run_ours(out, inst, m, T, dir)
    cmd = `$(Base.julia_cmd()) --project=$ROOT $(joinpath(@__DIR__, "benchmark_seed.jl")) --worker --instance=$inst --method=$m --seed=$(SEED[]) --time=$T --run-dir=$dir`
    ok = run_child(cmd, dir, joinpath(dir, "worker.log"))
    ok && isfile(joinpath(dir, "done")) && isfile(joinpath(dir, "run.csv")) && isfile(joinpath(dir, "schedule.csv")) ||
        return false, "worker failed (see worker.log)"
    row = CSV.read(joinpath(dir, "run.csv"), DataFrame)[1, :]
    I = load_jsplib(inst)
    feas, errs = check_schedule(I, Schedule(read_matrix(joinpath(dir, "schedule.csv"))); claimed_makespan = row.incumbent, verbose = false)
    feas && row.feasible === true || return false, "final schedule INFEASIBLE: $(first(errs, 3))"
    # the worker's own marker `done` would be the same file as DONE on case-insensitive macOS
    # file systems → rename it, so that DONE is created only by the driver after validation
    mv(joinpath(dir, "done"), joinpath(dir, "worker_finished.txt"))
    return true, "done"
end

"CP-SAT: scripts/cpsat_jssp.py, then validation in Julia; writes run.csv and trace.csv into `dir`."
function run_cpsat(out, inst, m, T, dir)
    w = CPSAT[m]
    input = joinpath(base(out), "input", "$inst.json")
    cmd = `$PY $(joinpath(@__DIR__, "cpsat_jssp.py")) --input $input --output $(joinpath(dir, "cpsat.json")) --workers $w --time $T --seed $(SEED[])`
    ok = run_child(cmd, dir, joinpath(dir, "cpsat.log"))
    ok && isfile(joinpath(dir, "cpsat_meta.csv")) || return false, "cpsat_jssp.py failed (see cpsat.log)"
    md = let d = CSV.read(joinpath(dir, "cpsat_meta.csv"), DataFrame; types = String)
        Dict(r.key => coalesce(r.value, "") for r in eachrow(d))
    end
    status = md["status"]
    obj = isempty(md["objective"]) ? missing : round(Int, parse(Float64, md["objective"]))
    ismissing(obj) && return false, "CP-SAT found no solution (status $status)"
    bnd = isempty(md["bound"]) ? missing : ceil(Int, parse(Float64, md["bound"]) - 1e-6)
    build, wall = parse(Float64, md["build_time"]), parse(Float64, md["wall_time"])
    init_ms = parse(Int, md["initial_makespan"])
    I = load_jsplib(inst)
    st = read_matrix(joinpath(dir, "cpsat_starts.csv"))
    size(st) == (I.n, I.m) || return false, "start-time matrix $(size(st))"
    s = Schedule(st)
    ms_julia = makespan(I, s)
    feas, errs = check_schedule(I, s; claimed_makespan = obj, verbose = false)
    feas || return false, "final schedule INFEASIBLE: $(first(errs, 3))"
    ms_julia == obj || return false, "MAKESPAN MISMATCH: Julia $ms_julia ≠ CP-SAT $obj"
    # trace exactly as in scripts/benchmark_cpsat.jl: initial at 0, solutions shifted by the
    # build time, improvements only, carried forward to max(T, runtime)
    tr = CSV.read(joinpath(dir, "cpsat_trace.csv"), DataFrame)
    times = vcat(0.0, build .+ tr.time)
    incs = vcat(init_ms, round.(Int, tr.objective))
    bnds = vcat(missing, ceil.(Int, tr.bound .- 1e-6))
    keep = [1; [i for i in 2:length(incs) if incs[i] < minimum(incs[1:i-1])]]
    times, incs, bnds = times[keep], incs[keep], bnds[keep]
    runtime = build + wall
    imp = times[2:end]
    push!(times, max(T, runtime)); push!(incs, incs[end]); push!(bnds, bnd)
    CSV.write(joinpath(dir, "trace.csv"), DataFrame(time = times, incumbent = incs, bound = bnds))
    ref = REFS[inst][1]
    CSV.write(joinpath(dir, "run.csv"), DataFrame([(instance = inst, method = m, reference = ref, initial = init_ms,
        incumbent = obj, primal_gap = (obj - ref) / ref, bound = bnd, status = status, runtime = runtime,
        feasible = feas, incumbents_checked = 1, incumbents_infeasible = 0,
        peak_rss_mb = round(parse(Float64, md["peak_rss_mb"]), digits = 1), threads = w,
        time_last_improvement = isempty(imp) ? missing : last(imp), num_workers = w, cpsat_status = status,
        final_bound = bnd, build_time = build, makespan_julia = ms_julia, n_solutions = nrow(tr))]))
    return true, "done"
end

"""
Stall check of one finished run (scripts/stall_check.py). Attempt 1: a stalled run is moved to
runs_invalidated/ (→ rerun); attempt 2: a stalled run is kept and marked in repair_log.txt.
Returns true if the run is stalled.
"""
function stall_check(out, inst, m, attempt)
    opt = attempt == 1 ? `--invalidate --reason=stalled-after-run` : `--retry-note=stalled-again-after-rerun`
    cmd = `$PY $(joinpath(@__DIR__, "stall_check.py")) $(base(out)) --runs=$(inst)__$(m) --scan-dir=$(joinpath(base(out), "stall_checks")) $opt`
    p = run(pipeline(ignorestatus(cmd); stdout = stdout, stderr = stderr))
    flush(stdout)
    p.exitcode == 1 && say("WARNING: stall check of $inst $m failed (exit 1); run kept as not stalled")
    return p.exitcode == 2
end

function drive(out, T, insts, methods)
    mkpath(joinpath(base(out), "runs"))
    keep_awake()
    progress = load_progress(out)
    removed = cleanup(out)
    isempty(removed) || say("removed incomplete run folders (re-run from scratch): ", join(removed, ", "))
    write_durable(joinpath(base(out), "progress.csv"), progress)
    todo = run_order(insts, methods)
    write_references(out, insts)
    write_environment(out, length(todo), T)
    if any(m -> haskey(CPSAT, m), methods)
        run(`$(Base.julia_cmd()) --project=$ROOT $(joinpath(@__DIR__, "export_instances.jl")) --out=$(joinpath(base(out), "input")) --instances=$(join(insts, ","))`)
    end
    any(m -> haskey(CPSAT, m), methods) && verify_hints(out, insts)
    for (inst, m) in todo
        if is_done(out, inst, m)
            say("$inst $m: DONE earlier, skipped")
            continue
        end
        for attempt in 1:2                                  # second attempt only after a stall
            dir, fin = tmp_dir(out, inst, m), final_dir(out, inst, m)
            rm(dir; recursive = true, force = true); rm(fin; recursive = true, force = true)
            mkpath(dir)
            push!(progress, (inst, m, string(SEED[]), string(now()), "", "running"))
            write_durable(joinpath(base(out), "progress.csv"), progress)
            say("$inst $m: started", attempt > 1 ? " (rerun after stall)" : "")
            ok, msg = try
                haskey(CPSAT, m) ? run_cpsat(out, inst, m, T, dir) : run_ours(out, inst, m, T, dir)
            catch err
                false, "driver error: $(sprint(showerror, err))"
            end
            if ok
                isfile(joinpath(dir, "DONE")) && error("unexpected DONE in $dir before validation")
                rm(joinpath(dir, "child.pid"); force = true)
                mv(dir, fin)                                # atomic rename (same file system)
                touch_durable(joinpath(fin, "DONE"))
                run(`sync`)
            else
                mv(dir, fin * ".FAILED"; force = true)      # kept for inspection, redone on restart
            end
            stalled = ok && stall_check(out, inst, m, attempt)
            progress[end, :finish] = string(now())
            progress[end, :status] = !ok ? "FAILED: $msg" : !stalled ? "done" :
                attempt == 1 ? "STALLED → invalidated, rerun" : "done (STALLED again, kept; see repair_log.txt)"
            write_durable(joinpath(base(out), "progress.csv"), progress)
            say("$inst $m: ", progress[end, :status])
            (ok && stalled && attempt == 1) || break
        end
    end
    NOAGG[] || aggregate(out, T, insts, methods)
end

# --- aggregation (reads only DONE folders, writes only top-level files) --------------------
"Same formula as scripts/benchmark_large.jl: step-function mean gap (%) over [0, T]."
function primal_integral(times, incs, ref, T)
    area, t_prev, g_prev = 0.0, 0.0, 100 * (incs[1] - ref) / ref
    for (t, z) in zip(times, incs)
        t = min(t, T)
        area += g_prev * (t - t_prev)
        t_prev, g_prev = t, 100 * (z - ref) / ref
    end
    return (area + g_prev * (T - t_prev)) / T
end

function gap_panel(traces, inst, methods, ref, T; legend = false)
    q = plot(; xscale = :log10, xlabel = "time [s] (log)", ylabel = "primal gap [%]", title = inst,
             titlefontsize = 10, xlims = (1, T * 1.05), legend = legend)
    for m in methods
        t = sort(traces[(traces.instance .== inst) .& (traces.method .== m) .& .!ismissing.(traces.incumbent), :], :time)
        isempty(t) && continue
        c, ls = STYLE[m]
        plot!(q, max.(t.time, 1.0), 100 .* (t.incumbent .- ref) ./ ref; seriestype = :steppost, lw = 2, color = c, ls = ls, label = m)
    end
    return q
end

function aggregate(out, T, insts, methods)
    B = base(out)
    write_references(out, insts)
    runs, traces, its, logs = DataFrame(), DataFrame(), DataFrame(), DataFrame()
    for inst in insts, m in methods
        is_done(out, inst, m) || continue
        dir = final_dir(out, inst, m)
        append!(runs, CSV.read(joinpath(dir, "run.csv"), DataFrame); cols = :union, promote = true)
        tr = CSV.read(joinpath(dir, "trace.csv"), DataFrame)
        tr.instance .= inst; tr.method .= m
        append!(traces, tr; cols = :union, promote = true)
        if isfile(joinpath(dir, "iterations.csv"))
            it = CSV.read(joinpath(dir, "iterations.csv"), DataFrame)
            it.instance .= inst; it.method .= m
            append!(its, it; cols = :union, promote = true)
        end
        if isfile(joinpath(dir, "policy_log.csv"))
            lg = CSV.read(joinpath(dir, "policy_log.csv"), DataFrame)
            hasproperty(lg, :skipped) && (lg = lg[.!coalesce.(lg.skipped, false), :])   # C v3: skipped = no solve
            append!(logs, DataFrame(instance = inst, method = m, type = string.(lg.type),
                                    improved = coalesce.(lg.improved, false)); cols = :union, promote = true)
        end
    end
    isempty(runs) && return println("no finished runs")
    # reference and primal gap from this benchmark's reference table (the worker only knows JSPLIB)
    runs.reference = [REFS[i][1] for i in runs.instance]
    runs.primal_gap = (runs.incumbent .- runs.reference) ./ runs.reference
    runs.run_check = map(eachrow(runs)) do r
        t_end = maximum(traces[(traces.instance .== r.instance) .& (traces.method .== r.method), :time])
        if haskey(CPSAT, r.method)
            r.status == "OPTIMAL" && r.runtime < T - 5 ? "cpsat optimal" : abs(r.runtime - T) <= 5 ? "full" : "INCOMPLETE"
        else
            abs(r.runtime - T) <= 5 ? "full" :
            r.method == "gurobi" && r.status == "OPTIMAL" ? "gurobi optimal" :
            hasproperty(r, :stop_reason) && isequal(r.stop_reason, "exhausted") && t_end >= T - 5 ?
                "C v3 exhausted (trace carried to T)" : "INCOMPLETE"
        end
    end
    sort!(runs, [order(:instance, by = i -> findfirst(==(i), insts)), order(:method, by = m -> findfirst(==(m), ALL))])
    CSV.write(joinpath(B, "runs.csv"), runs)
    CSV.write(joinpath(B, "traces.csv"), select(traces, :instance, :method, :time, :incumbent, :bound))
    isempty(its) || CSV.write(joinpath(B, "iterations.csv"), its)

    cmp = DataFrame()
    for r in eachrow(runs)
        t = sort(traces[(traces.instance .== r.instance) .& (traces.method .== r.method) .& .!ismissing.(traces.incumbent), :], :time)
        push!(cmp, (instance = r.instance, method = r.method, incumbent = r.incumbent, primal_gap = r.primal_gap,
                    primal_integral = primal_integral(t.time, t.incumbent, r.reference, T)); promote = true)
    end
    CSV.write(joinpath(B, "comparison.csv"), cmp)

    # sub-problem statistics per instance × fix-and-optimize method
    sub = DataFrame()
    if !isempty(its)
        for inst in insts, m in FAO
            d = its[(its.instance .== inst) .& (its.method .== m) .& (its.sub_status .!= "SKIPPED_DUPLICATE"), :]
            isempty(d) && continue
            tl = d[d.sub_status .== "TIME_LIMIT", :]
            push!(sub, (instance = inst, method = m, gurobi_calls = nrow(d), median_free_y = median(d.n_free_y),
                        median_sub_time = median(d.sub_time), mean_sub_time = mean(d.sub_time),
                        share_optimal = count(==("OPTIMAL"), d.sub_status) / nrow(d),
                        share_time_limit = nrow(tl) / nrow(d),
                        share_solve_time_in_time_limited = sum(tl.sub_time; init = 0.0) / sum(d.sub_time),
                        # Gurobi reports gap 1e100 when it has none (sub-problem cut after ~0.1 s
                        # by the end of the run) → excluded from the median, counted separately
                        median_mip_gap_time_limited = let g = [x for x in skipmissing(tl.sub_gap) if x < 1e10]
                            isempty(g) ? missing : median(g) end,
                        time_limited_without_gap = count(x -> ismissing(x) || x >= 1e10, tl.sub_gap),
                        improving_iterations = count(coalesce.(d.improved, false))); promote = true)
        end
        CSV.write(joinpath(B, "subproblems.csv"), sub)
    end
    if !isempty(logs)
        ty = combine(groupby(logs, [:instance, :method, :type]), nrow => :iterations, :improved => (x -> count(x)) => :improving_iterations)
        CSV.write(joinpath(B, "types.csv"), ty)
    end

    # plots
    present = [m for m in ALL if m in runs.method]
    insts_p = [i for i in insts if i in runs.instance]
    lay = length(insts_p) == 4 ? (2, 2) : (1, length(insts_p))
    for inst in insts_p
        ref = REFS[inst][1]
        p = plot(; xscale = :log10, xlabel = "time [s] (log)", ylabel = "makespan", title = inst,
                 legend = :topright, size = (900, 550), dpi = 120, titlefontsize = 11, xlims = (1, T * 1.05))
        for m in present
            t = sort(traces[(traces.instance .== inst) .& (traces.method .== m) .& .!ismissing.(traces.incumbent), :], :time)
            isempty(t) && continue
            c, ls = STYLE[m]
            plot!(p, max.(t.time, 1.0), t.incumbent; seriestype = :steppost, lw = 2, color = c, ls = ls, label = m)
        end
        hline!(p, [ref]; color = :black, ls = :dash, label = "reference $ref")
        savefig(p, joinpath(B, "anytime_$inst.png"))
    end
    panels = [gap_panel(traces, i, present, REFS[i][1], T; legend = i == insts_p[1] ? :topright : false) for i in insts_p]
    savefig(plot(panels...; layout = lay, size = (1200, 850), dpi = 110), joinpath(B, "anytime_gap_all.png"))
    fao_p = [m for m in FAO if m in runs.method]
    xs = 1:length(insts_p)
    for (col, file, lbl, ysc) in ((:median_sub_time, "median_sub_time.png", "median sub-problem time [s] (log)", :log10),
                                  (:share_time_limit, "share_time_limit.png", "share of sub-problems hitting 7.5 s", :identity))
        p = plot(; xticks = (xs, insts_p), ylabel = lbl, yscale = ysc, size = (850, 480), dpi = 120,
                 legend = :outertopright, title = string(col), titlefontsize = 11)
        for m in fao_p
            v = [let r = runs[(runs.instance .== i) .& (runs.method .== m), :]
                     isempty(r) || ismissing(r[1, col]) ? NaN : max(Float64(r[1, col]), ysc == :log10 ? 1e-4 : 0.0) end
                 for i in insts_p]
            c, ls = STYLE[m]
            plot!(p, xs, v; marker = :circle, lw = 2, color = c, ls = ls, label = m)
        end
        savefig(p, joinpath(B, file))
    end
    if !isempty(its)
        solved = its[its.sub_status .!= "SKIPPED_DUPLICATE", :]
        bp = map(insts_p) do i
            d = solved[solved.instance .== i, :]
            q = plot(; title = i, ylabel = "free y", titlefontsize = 10, legend = false,
                     xticks = (1:length(fao_p), [SHORT[m] for m in fao_p]))
            for (k, m) in enumerate(fao_p)          # box = quartiles, whiskers = min/max
                v = d[d.method .== m, :n_free_y]
                isempty(v) && continue
                q1, med, q3 = quantile(v, [0.25, 0.5, 0.75])
                c = STYLE[m][1]
                plot!(q, Shape([k - 0.3, k + 0.3, k + 0.3, k - 0.3], [q1, q1, q3, q3]); color = c, alpha = 0.5)
                plot!(q, [k - 0.3, k + 0.3], [med, med]; color = :black, lw = 2)
                plot!(q, [k, k], [minimum(v), q1]; color = c); plot!(q, [k, k], [q3, maximum(v)]; color = c)
            end
            q
        end
        savefig(plot(bp...; layout = lay, size = (1100, 800), dpi = 110), joinpath(B, "free_y_distribution.png"))
    end
    println("aggregated $(nrow(runs)) runs → $B")
    show(stdout, select(runs, :instance, :method, :incumbent, :primal_gap, :status, :runtime, :feasible,
                        :peak_rss_mb, :run_check); allrows = true)
    println()
end

# --- seed / group modes ------------------------------------------------------------------------
rank_of(z) = [count(<(v), z) + (count(==(v), z) + 1) / 2 for v in z]    # 1 = best, ties averaged

"Set the instance group: instances, seed-42 folder and reference values (read from that folder)."
function load_group!(g)
    haskey(GROUPS, g) || error("--group must be v1, v2 or v3")
    GROUP[] = g
    BASE42[] = "benchmark_large_$g"
    empty!(INSTANCES); append!(INSTANCES, GROUPS[g])
    empty!(REFS)
    for r in eachrow(CSV.read(joinpath(base(BASE42[]), "reference_values.csv"), DataFrame))
        REFS[String(r.instance)] = (Int(r.reference), String(r.source),
                                    hasproperty(r, :proven_optimal) ? r.proven_optimal : missing,
                                    hasproperty(r, :lower_bound) ? r.lower_bound : missing)
    end
end

"Seed-43 counterpart folder of the group (settings reference for the dry run)."
seed43_folder() = "benchmark_large_$(GROUP[])_seed43"

"Initial makespan used as hint / start by earlier runs of `inst` (runs.csv `initial` of a folder)."
function initial_in(folder, inst)
    f = joinpath(base(folder), "runs.csv")
    isfile(f) || return Int[]
    r = CSV.read(f, DataFrame)
    return unique(Int.(r.initial[string.(r.instance) .== inst]))
end

"CP-SAT hints (exported input/*.json) must equal the initial makespans of the folder's and the seed-42 runs."
function verify_hints(out, insts)
    for i in insts
        js = joinpath(base(out), "input", "$i.json")
        jinit = parse(Int, match(r"\"initial_makespan\":(\d+)", read(js, String))[1])
        for f in unique([out, BASE42[]])
            v = initial_in(f, i)
            isempty(v) || v == [jinit] || error("hint check FAILED for $i: exported initial makespan $jinit ≠ $v in results/$f/runs.csv")
        end
        say("hint check $i: exported initial makespan $jinit = initial makespan of results/$out and results/$(BASE42[])")
    end
end

"Print the full configuration of every planned run and the settings diff against the seed-43 counterpart."
function dry_run(out, T, insts, methods)
    println("group $(GROUP[]) → results/$out   seed $(SEED[])   reference values: results/$(BASE42[])/reference_values.csv")
    s43 = seed43_folder()
    r43 = CSV.read(joinpath(base(s43), "runs.csv"), DataFrame)
    ours43 = r43[.!startswith.(string.(r43.method), "CPSAT"), :]
    cp43f = GROUP[] == "v1" ? "benchmark_large_v2_seed43" : s43        # v1 had no seed-43 CP-SAT runs yet
    c43 = CSV.read(joinpath(base(cp43f), "runs.csv"), DataFrame)
    c43 = c43[startswith.(string.(c43.method), "CPSAT"), :]
    env = read(joinpath(base(s43), "environment.txt"), String)
    T43 = (m = match(r"([\d.]+) s each", env); m === nothing ? 1200.0 : parse(Float64, m[1]))
    chk(name, mine, theirs) = println("  ", rpad(name, 28), "$mine | $theirs → ", isequal(mine, theirs) ? "identical" : "DIFFERENT")
    println("settings (this | seed-43 runs in results/$s43", GROUP[] == "v1" ? ", CP-SAT: results/$cp43f" : "", "):")
    chk("time per run [s]", T, T43)
    chk("free-y range (before cap)", "$Y_MIN-$Y_MAX", only(unique(replace.(string.(ours43.y_range_effective), r"-\d+$" => "-4000"))))
    chk("sub-problem TimeLimit [s]", SUB_T, only(unique(skipmissing(ours43.sub_time_limit))))
    chk("Gurobi Threads", THREADS, only(unique(ours43.threads)))
    chk("CP-SAT num_workers", sort(collect(values(CPSAT))), sort(unique(c43.num_workers)))
    chk("seed (only intended change)", SEED[], only(unique(ours43.seed)))
    println("planned runs (in this order):")
    for (k, (i, m)) in enumerate(run_order(insts, methods))
        I = load_jsplib(i)
        pairs = length(machine_pairs(I)); cap = floor(Int, FREE_CAP * pairs)
        init = makespan(I, initial_schedule(I))
        prev = unique(vcat(initial_in(out, i), initial_in(BASE42[], i), initial_in(s43, i)))
        cfg = haskey(CPSAT, m) ? "CP-SAT num_workers $(CPSAT[m]), random_seed $(SEED[]), max_time $T s, hint = initial_schedule (makespan $init)" :
              m == "gurobi" ? "full model, Gurobi Threads $THREADS, Seed $(SEED[]), time $T s, warm start = initial_schedule ($init), Big-M = $init" :
              "fix-and-optimize, rng seed $(SEED[]), Gurobi Seed $(SEED[]), free-y range $(min(Y_MIN, cap))-$(min(Y_MAX, cap)), " *
              "y_floor $(m in ("PolicyA_ScoreBased_fill", "PolicyB_StructureBased_v2") ? min(Y_MIN, cap) : "–"), sub TimeLimit $SUB_T s, Threads $THREADS, time $T s, start $init"
        println("  $(lpad(k, 2)). $i/$m: $cfg; reference $(Int(REFS[i][1])); initial makespan of earlier runs $prev → ",
                prev == [init] ? "same" : "DIFFERENT", "  → results/$out/runs/$(i)__$(m)")
    end
end

"Validate an aggregated folder (seed everywhere, feasibility, run_check, free y, CP-SAT makespan)."
function check(out, T, insts, methods)
    f = joinpath(base(out), "runs.csv")
    isfile(f) || (println("CHECK FAILED: no runs.csv in $(base(out))"); return false)
    runs = CSV.read(f, DataFrame)
    col(r, c) = hasproperty(r, c) ? r[c] : missing
    bad = String[]
    for i in insts, m in methods
        is_done(out, i, m) || push!(bad, "$i $m: no DONE")
    end
    for r in eachrow(runs)
        tag = "$(r.instance) $(r.method)"
        r.feasible === true || push!(bad, "$tag: final schedule infeasible")
        r.run_check in ("full", "gurobi optimal", "cpsat optimal", "C v3 exhausted (trace carried to T)") ||
            push!(bad, "$tag: run_check = $(r.run_check)")
        if haskey(CPSAT, r.method)
            isequal(col(r, :makespan_julia), r.incumbent) || push!(bad, "$tag: CP-SAT makespan ≠ Julia makespan")
            md = CSV.read(joinpath(final_dir(out, r.instance, r.method), "cpsat_meta.csv"), DataFrame; types = String)
            sd = md.value[findfirst(==("seed"), md.key)]
            sd == string(SEED[]) || push!(bad, "$tag: CP-SAT random_seed $sd")
        else
            isequal(col(r, :seed), SEED[]) || push!(bad, "$tag: seed $(col(r, :seed))")
            isequal(col(r, :gurobi_Seed), SEED[]) || push!(bad, "$tag: Gurobi Seed $(col(r, :gurobi_Seed))")
            coalesce(col(r, :incumbents_infeasible), 0) == 0 || push!(bad, "$tag: infeasible incumbents")
            r.method == "gurobi" && continue
            coalesce(col(r, :free_y_violations), 1) == 0 || push!(bad, "$tag: $(col(r, :free_y_violations)) free-y violations")
            coalesce(col(r, :max_sub_time_limit_hit), 0.0) <= SUB_T + 0.5 ||
                push!(bad, "$tag: sub-problem took $(col(r, :max_sub_time_limit_hit)) s")
        end
    end
    if isempty(bad)
        println("CHECK OK: $(nrow(runs)) runs, all DONE, feasible, run_check passed, free y in range, seed $(SEED[]) everywhere")
        return true
    end
    println("CHECK FAILED: ", join(bad, "; "))
    return false
end

"Seed 42 (the group's seed-42 folder; v1: + benchmark_large_cpsat_v1) vs this seed: seed_comparison.csv + .md (7 methods)."
function seed_compare(out)
    new = CSV.read(joinpath(base(out), "comparison.csv"), DataFrame)
    old = seed42_comparison()
    s = SEED[]
    rows = DataFrame()
    for i in INSTANCES, m in ALL
        a = old[(old.instance .== i) .& (old.method .== m), :]
        b = new[(new.instance .== i) .& (new.method .== m), :]
        (isempty(a) || isempty(b)) && continue
        push!(rows, (instance = i, method = m,
            makespan_seed42 = a.incumbent[1], makespan_new = b.incumbent[1],
            gap_seed42 = a.primal_gap[1], gap_new = b.primal_gap[1],
            primal_integral_seed42 = a.primal_integral[1], primal_integral_new = b.primal_integral[1],
            mean_makespan = (a.incumbent[1] + b.incumbent[1]) / 2, mean_gap = (a.primal_gap[1] + b.primal_gap[1]) / 2,
            mean_primal_integral = (a.primal_integral[1] + b.primal_integral[1]) / 2,
            diff_makespan = b.incumbent[1] - a.incumbent[1], diff_gap = b.primal_gap[1] - a.primal_gap[1],
            diff_primal_integral = b.primal_integral[1] - a.primal_integral[1]); promote = true)
    end
    rows.rank_seed42 = zeros(nrow(rows)); rows.rank_new = zeros(nrow(rows))
    for i in unique(rows.instance)
        idx = findall(==(i), rows.instance)
        rows.rank_seed42[idx] = rank_of(rows.makespan_seed42[idx])
        rows.rank_new[idx] = rank_of(rows.makespan_new[idx])
    end
    CSV.write(joinpath(base(out), "seed_comparison.csv"),
              rename(rows, [c => replace(c, "_new" => "_seed$s") for c in names(rows) if endswith(c, "_new")]))
    pct(x) = string(round(100x, digits = 2), " %")
    open(joinpath(base(out), "seed_comparison.md"), "w") do io
        println(io, "# Seed comparison: seed 42 (results/$(BASE42[])$(GROUP[] == "v1" ? " + results/benchmark_large_cpsat_v1" : "")) vs seed $s\n")
        println(io, "Same configuration except the seed (fix-and-optimize RNG, Gurobi Seed, CP-SAT random_seed); 20-minute runs.")
        println(io, "Rank = by final makespan among the 7 methods per instance (1 = best, ties averaged).\n")
        println(io, "## Ranking per instance\n")
        println(io, "| instance | seed 42 (best → worst) | seed $s (best → worst) | changed |")
        println(io, "|---|---|---|---|")
        for i in unique(rows.instance)
            d = rows[rows.instance .== i, :]
            o42 = join([SHORT[m] for m in d.method[sortperm(d.rank_seed42)]], " < ")
            onew = join([SHORT[m] for m in d.method[sortperm(d.rank_new)]], " < ")
            ch = [SHORT[r.method] * " $(r.rank_seed42)→$(r.rank_new)" for r in eachrow(d) if r.rank_seed42 != r.rank_new]
            println(io, "| $i | $o42 | $onew | ", isempty(ch) ? "no" : join(ch, ", "), " |")
        end
        println(io, "\nMean rank over the instances (seed 42 → seed $s): ",
                join(["$(SHORT[m]) $(round(mean(rows.rank_seed42[rows.method .== m]), digits = 2)) → $(round(mean(rows.rank_new[rows.method .== m]), digits = 2))"
                      for m in ALL if m in rows.method], ", "), "\n")
        println(io, "## Largest primal-gap differences (seed $s − seed 42)\n")
        println(io, "| instance | method | gap seed 42 | gap seed $s | difference | makespan 42 → $s |")
        println(io, "|---|---|---|---|---|---|")
        for r in eachrow(first(sort(rows, :diff_gap; by = abs, rev = true), 8))
            println(io, "| $(r.instance) | $(SHORT[r.method]) | $(pct(r.gap_seed42)) | $(pct(r.gap_new)) | $(pct(r.diff_gap)) | $(r.makespan_seed42) → $(r.makespan_new) |")
        end
        println(io, "\nMean absolute gap difference: ", pct(mean(abs.(rows.diff_gap))), "; per method: ",
                join(["$(SHORT[m]) $(pct(mean(abs.(rows.diff_gap[rows.method .== m]))))" for m in ALL if m in rows.method], ", "))
    end
    println("seed comparison → $(joinpath(base(out), "seed_comparison.csv")) / .md")
end

"Seed-42 comparison rows of the group (v1: our methods from benchmark_large_v1 + CP-SAT from benchmark_large_cpsat_v1)."
function seed42_comparison()
    old = CSV.read(joinpath(base(BASE42[]), "comparison.csv"), DataFrame)
    if GROUP[] == "v1"
        c = CSV.read(joinpath(base("benchmark_large_cpsat_v1"), "comparison.csv"), DataFrame)
        old = vcat(old, c[startswith.(string.(c.method), "CPSAT"), :]; cols = :union)
    end
    return old
end

"Two-sided sign test (Binomial(n, 1/2)) for `np` wins vs `nm` losses (ties dropped)."
function sign_test(np, nm)
    n = np + nm
    n == 0 && return missing
    p = sum(binomial(big(n), j) for j in 0:min(np, nm)) / big(2)^n
    return Float64(min(1, 2p))
end

"Rank / wins helper: valid final makespan of (instance, seed, method) or missing."
function zlookup(rows)
    d = Dict{Tuple{String,Int,String},Float64}()
    for r in eachrow(rows)
        r.flag == "" && (d[(r.instance, r.seed, r.method)] = r.incumbent)
    end
    return (i, s, m) -> get(d, (i, s, m), missing)
end

"Read the comparison rows of the input folders with MISSING / STALLED (unrepaired) flags (as combined_13x2)."
function collect_inputs(inputs, C)
    R = joinpath(ROOT, "results")
    rows, traces, its, runsall = DataFrame(), DataFrame(), DataFrame(), DataFrame()
    refs, notes = Dict{String,Float64}(), String[]
    for (s, f, insts, meths) in inputs
        F = joinpath(R, f)
        cmpf = joinpath(F, "comparison.csv")
        cmp = isfile(cmpf) ? CSV.read(cmpf, DataFrame) : DataFrame(instance = String[], method = String[])
        isfile(cmpf) || push!(notes, "$f: no comparison.csv (folder missing or incomplete)")
        rf = joinpath(F, "reference_values.csv")
        isfile(rf) && foreach(r -> refs[String(r.instance)] = r.reference, eachrow(CSV.read(rf, DataFrame)))
        tf = joinpath(F, "traces.csv")
        if isfile(tf)
            t = select(CSV.read(tf, DataFrame), :instance, :method, :time, :incumbent)
            t.instance = string.(t.instance); t.method = string.(t.method); t.seed .= s
            append!(traces, t[in.(t.method, Ref(meths)), :]; cols = :union, promote = true)
        end
        itf = joinpath(F, "iterations.csv")
        if isfile(itf)
            it = select(CSV.read(itf, DataFrame), :instance, :method, :sub_status, :n_free_y, :sub_time)
            it.instance = string.(it.instance); it.method = string.(it.method); it.seed .= s
            append!(its, it[in.(it.method, Ref(meths)), :]; cols = :union, promote = true)
        end
        rnf = joinpath(F, "runs.csv")
        if isfile(rnf)
            rn = CSV.read(rnf, DataFrame)
            if hasproperty(rn, :median_sub_time)
                rn = select(rn, :instance, :method, :median_sub_time, :share_time_limit)
                rn.instance = string.(rn.instance); rn.method = string.(rn.method); rn.seed .= s
                append!(runsall, rn[in.(rn.method, Ref(FAO)), :]; cols = :union, promote = true)
            end
        end
        stalled = Set{Tuple{String,String}}()
        if isdir(joinpath(F, "runs"))                  # unrepaired stalls (scan only, nothing is moved)
            sd = joinpath(C, "stall_scans", f)
            run(pipeline(ignorestatus(`$PY $(joinpath(@__DIR__, "stall_check.py")) $F --scan-dir=$sd --quiet`); stdout = devnull))
            sr = joinpath(sd, "stall_runs.csv")
            isfile(sr) && foreach(r -> string(r.stalled) == "true" && push!(stalled, (String(r.instance), String(r.method))),
                                  eachrow(CSV.read(sr, DataFrame)))
        end
        for i in insts, m in meths
            r = cmp[(string.(cmp.instance) .== i) .& (string.(cmp.method) .== m), :]
            flag = isempty(r) ? "MISSING" : (i, m) in stalled ? "STALLED (unrepaired)" : ""
            push!(rows, (instance = i, seed = s, method = m, source = f,
                         incumbent = isempty(r) ? missing : Float64(r.incumbent[1]),
                         primal_gap = isempty(r) ? missing : r.primal_gap[1],
                         primal_integral = isempty(r) ? missing : r.primal_integral[1], flag = flag); promote = true)
        end
    end
    return rows, traces, its, runsall, refs, notes
end

"rank_all / rank_our5 / best_of_our_five per instance-seed over the valid (unflagged) rows."
function add_ranks!(rows, seeds)
    ok = rows.flag .== ""
    rows.rank_all = Vector{Union{Missing,Float64}}(missing, nrow(rows))
    rows.rank_our5 = Vector{Union{Missing,Float64}}(missing, nrow(rows))
    rows.best_of_our_five = Vector{Union{Missing,Bool}}(missing, nrow(rows))
    for i in unique(rows.instance), s in seeds
        idx = findall((rows.instance .== i) .& (rows.seed .== s) .& ok)
        isempty(idx) && continue
        rows.rank_all[idx] = rank_of(rows.incumbent[idx])
        o = [k for k in idx if rows.method[k] in OUR]
        isempty(o) && continue
        rows.rank_our5[o] = rank_of(rows.incumbent[o])
        best = minimum(rows.incumbent[o])
        foreach(k -> rows.best_of_our_five[k] = rows.incumbent[k] == best, o)
    end
    rows.n_methods_in_rank_all = [count((rows.instance .== r.instance) .& (rows.seed .== r.seed) .& ok) for r in eachrow(rows)]
    return rows
end

meanskip(x) = (v = collect(skipmissing(x)); isempty(v) ? missing : mean(v))
medianskip(x) = (v = collect(skipmissing(x)); isempty(v) ? missing : median(v))

"wins / losses / ties of method a vs b over the keys (instance, seed) where both are valid."
function wlt(z, keys, a, b)
    a == b && return (missing, missing, missing)
    w = l = t = 0
    for (i, s) in keys
        x, y = z(i, s, a), z(i, s, b)
        (ismissing(x) || ismissing(y)) && continue
        x < y ? (w += 1) : x > y ? (l += 1) : (t += 1)
    end
    return (w, l, t)
end

const V1_INPUTS_42 = [(42, "benchmark_large_v1", ["ta41", "ta61", "swv12", "ta71"], OUR),
                      (42, "benchmark_large_cpsat_v1", ["ta41", "ta61", "swv12", "ta71"], ["CPSAT_1w", "CPSAT_8w"])]

"All 13 instances × 2 seeds → results/benchmark_large_combined_13x2 (rebuilt with the seed-43 CP-SAT runs of v1)."
function combined_13x2(T)
    C = joinpath(ROOT, "results", "archive", "benchmark_large_combined_13x2")
    mkpath(C)
    inputs = vcat(V1_INPUTS_42, [(43, "benchmark_large_v1_seed43", GROUPS["v1"], ALL),
              (42, "benchmark_large_v2", GROUPS["v2"], ALL), (43, "benchmark_large_v2_seed43", GROUPS["v2"], ALL),
              (42, "benchmark_large_v3", GROUPS["v3"], ALL), (43, "benchmark_large_v3_seed43", GROUPS["v3"], ALL)])
    rows, traces, _, _, refs, notes = collect_inputs(inputs, C)
    add_ranks!(rows, (42, 43))
    CSV.write(joinpath(C, "comparison_all.csv"), rows)
    z = zlookup(rows)
    keys = unique([(r.instance, r.seed) for r in eachrow(rows)])
    summ = DataFrame()
    for m in ALL
        d = rows[rows.method .== m, :]; v = d[d.flag .== "", :]
        wr, lr, tr = wlt(z, keys, m, "random"); wc, lc, tc = wlt(z, keys, m, "CPSAT_1w")
        push!(summ, (method = m, instance_seed_pairs = nrow(v), missing_pairs = count(==("MISSING"), d.flag),
                     stalled_unrepaired_pairs = count(==("STALLED (unrepaired)"), d.flag),
                     mean_primal_gap = meanskip(v.primal_gap), mean_primal_integral = meanskip(v.primal_integral),
                     mean_rank_our5 = meanskip(v.rank_our5), mean_rank_all = meanskip(v.rank_all),
                     n_best_of_our_five = m in OUR ? count(isequal(true), v.best_of_our_five) : missing,
                     wins_vs_random = wr, losses_vs_random = lr, ties_vs_random = tr,
                     wins_vs_CPSAT_1w = wc, losses_vs_CPSAT_1w = lc, ties_vs_CPSAT_1w = tc); promote = true)
    end
    CSV.write(joinpath(C, "summary.csv"), summ)
    per = DataFrame()
    for i in unique(rows.instance), m in ALL
        d = rows[(rows.instance .== i) .& (rows.method .== m), :]
        isempty(d) && continue
        v = d[d.flag .== "", :]
        zs(s) = (k = findfirst(==(s), d.seed); k === nothing ? "" : d.flag[k] == "" ? string(Int(d.incumbent[k])) : d.flag[k])
        push!(per, (instance = i, method = m, n_valid_seeds = nrow(v), makespan_seed42 = zs(42), makespan_seed43 = zs(43),
                    mean_makespan = meanskip(v.incumbent), mean_primal_gap = meanskip(v.primal_gap),
                    min_primal_gap = isempty(v) ? missing : minimum(v.primal_gap), max_primal_gap = isempty(v) ? missing : maximum(v.primal_gap),
                    mean_primal_integral = meanskip(v.primal_integral), mean_rank_our5 = meanskip(v.rank_our5),
                    flags = join(unique(filter(!isempty, d.flag)), "; ")); promote = true)
    end
    CSV.write(joinpath(C, "per_instance.csv"), per)
    insts13 = unique(rows.instance)
    for s in (42, 43)
        tr = traces[traces.seed .== s, :]
        panels = [gap_panel(tr, i, ALL, refs[i], T; legend = i == insts13[1] ? :topright : false) for i in insts13 if haskey(refs, i)]
        isempty(panels) && continue
        savefig(plot(panels...; layout = length(panels), size = (2400, 1500), dpi = 90, plot_title = "seed $s",
                     left_margin = 8Plots.mm, bottom_margin = 6Plots.mm), joinpath(C, "anytime_gap_all13_seed$s.png"))
    end
    open(joinpath(C, "README.txt"), "w") do io
        println(io, "All 13 large instances × 2 seeds, rebuilt by scripts/benchmark_large_seeds.jl --combined-13x2 (inputs read only):")
        foreach(x -> println(io, "  seed $(x[1]): results/$(x[2]) ($(join(x[3], ", ")); $(length(x[4]) == 2 ? "CP-SAT" : length(x[4]) == 5 ? "our 5 methods" : "all 7 methods"))"), inputs)
        println(io, "The seed-43 CP-SAT runs of ta41/ta61/swv12/ta71 were added later to results/benchmark_large_v1_seed43")
        println(io, "(same runner, OR-Tools 9.15, hint = the same initial schedule); every method now has 26 instance-seed pairs.")
        println(io, "The previous version of this folder (22 CP-SAT pairs) is kept in pre_cpsat_backup/.")
        println(io, "comparison_all.csv: one row per instance × seed × method; flag = MISSING (no result) or")
        println(io, "  STALLED (unrepaired) (scripts/stall_check.py finds the run stalled). Flagged cells are listed but excluded")
        println(io, "  from ranks, means, wins/losses. rank_all = among all valid methods of that instance and seed")
        println(io, "  (n_methods_in_rank_all), rank_our5 = among random, gurobi, A v2, B v2, C v3 (1 = best, ties averaged).")
        println(io, "summary.csv: per method; wins/losses/ties = instance-seed pairs with a strictly smaller / larger / equal final makespan")
        println(io, "  than random resp. CPSAT_1w (pairs where both are valid).")
        println(io, "per_instance.csv: mean over the seeds, min / max primal gap over the seeds; makespan cells show the flag if flagged.")
        println(io, "reference values: from each input folder's reference_values.csv")
        isempty(notes) || println(io, "notes: ", join(notes, "; "))
        println(io, "written: $(now())")
    end
    println("combined 13×2 → $C"); show(stdout, summ; allrows = true); println()
end

const FAMILIES = ["SWV" => ["swv11", "swv12", "swv13"], "20x20" => ["ta21", "yn1"], "30 jobs" => ["ta31", "ta41", "ta42"],
                  "50 jobs" => ["ta51", "ta61", "ta62"], "100x20" => ["ta71", "ta72"]]

"All 13 instances × 3 seeds (42, 43, 44) → results/benchmark_large_combined_13x3 (inputs read only)."
function combined_13x3(T)
    C = joinpath(ROOT, "results", "benchmark_large_combined_13x3")
    mkpath(C)
    SEEDS = (42, 43, 44)
    inputs = vcat(V1_INPUTS_42, [(43, "benchmark_large_v1_seed43", GROUPS["v1"], ALL), (44, "benchmark_large_v1_seed44", GROUPS["v1"], ALL),
              (42, "benchmark_large_v2", GROUPS["v2"], ALL), (43, "benchmark_large_v2_seed43", GROUPS["v2"], ALL),
              (44, "benchmark_large_v2_seed44", GROUPS["v2"], ALL),
              (42, "benchmark_large_v3", GROUPS["v3"], ALL), (43, "benchmark_large_v3_seed43", GROUPS["v3"], ALL),
              (44, "benchmark_large_v3_seed44", GROUPS["v3"], ALL)])
    rows, traces, its, runsall, refs, notes = collect_inputs(inputs, C)
    add_ranks!(rows, SEEDS)
    insts13 = unique(rows.instance)
    CSV.write(joinpath(C, "comparison_all.csv"), rows)
    z = zlookup(rows)

    # per instance × method over the seeds
    per = DataFrame()
    for i in insts13, m in ALL
        d = rows[(rows.instance .== i) .& (rows.method .== m), :]
        isempty(d) && continue
        v = sort(d[d.flag .== "", :], :seed)
        cell(s, col) = (k = findfirst(==(s), d.seed); k === nothing ? "" : d.flag[k] != "" ? d.flag[k] :
                        col == :incumbent ? string(Int(d.incumbent[k])) : string(round(d[k, col], digits = 6)))
        medz = medianskip(v.incumbent)
        # median-seed run: the seed whose makespan is the median (odd number of valid seeds; ties → lower primal integral)
        mseed = isodd(nrow(v)) ? (c = v[v.incumbent .== medz, :]; c.seed[argmin(c.primal_integral)]) : missing
        push!(per, (instance = i, method = m, n_valid_seeds = nrow(v),
                    makespan_seed42 = cell(42, :incumbent), makespan_seed43 = cell(43, :incumbent), makespan_seed44 = cell(44, :incumbent),
                    gap_seed42 = cell(42, :primal_gap), gap_seed43 = cell(43, :primal_gap), gap_seed44 = cell(44, :primal_gap),
                    median_makespan = medz, mean_makespan = meanskip(v.incumbent),
                    min_makespan = isempty(v) ? missing : minimum(v.incumbent), max_makespan = isempty(v) ? missing : maximum(v.incumbent),
                    median_gap = medianskip(v.primal_gap), mean_gap = meanskip(v.primal_gap),
                    min_gap = isempty(v) ? missing : minimum(v.primal_gap), max_gap = isempty(v) ? missing : maximum(v.primal_gap),
                    std_gap = nrow(v) >= 2 ? std(v.primal_gap) : missing,
                    median_primal_integral = medianskip(v.primal_integral), mean_primal_integral = meanskip(v.primal_integral),
                    median_seed = mseed, mean_rank_all = meanskip(v.rank_all), mean_rank_our5 = meanskip(v.rank_our5),
                    flags = join(unique(filter(!isempty, d.flag)), "; ")); promote = true)
    end
    # ranks of the per-instance medians
    per.median_rank_all = Vector{Union{Missing,Float64}}(missing, nrow(per))
    per.median_rank_our5 = Vector{Union{Missing,Float64}}(missing, nrow(per))
    per.median_best_of_our_five = Vector{Union{Missing,Bool}}(missing, nrow(per))
    for i in insts13
        idx = findall((per.instance .== i) .& .!ismissing.(per.median_makespan))
        isempty(idx) && continue
        per.median_rank_all[idx] = rank_of(per.median_makespan[idx])
        o = [k for k in idx if per.method[k] in OUR]
        isempty(o) && continue
        per.median_rank_our5[o] = rank_of(per.median_makespan[o])
        best = minimum(per.median_makespan[o])
        foreach(k -> per.median_best_of_our_five[k] = per.median_makespan[k] == best, o)
    end
    CSV.write(joinpath(C, "per_instance.csv"), per)
    zmed = let d = Dict((r.instance, 0, r.method) => r.median_makespan for r in eachrow(per) if !ismissing(r.median_makespan))
        (i, s, m) -> get(d, (i, 0, m), missing)
    end
    keys39 = unique([(r.instance, r.seed) for r in eachrow(rows)])
    keys13 = [(i, 0) for i in insts13]

    summ = DataFrame()
    for m in ALL
        d = rows[rows.method .== m, :]; v = d[d.flag .== "", :]
        p = per[(per.method .== m) .& .!ismissing.(per.median_makespan), :]

        cols = Pair{Symbol,Any}[:method => m, :instance_seed_pairs => nrow(v), :missing_pairs => count(==("MISSING"), d.flag),
                :stalled_unrepaired_pairs => count(==("STALLED (unrepaired)"), d.flag),
                :mean_gap => meanskip(v.primal_gap), :median_gap => medianskip(v.primal_gap),
                :mean_primal_integral => meanskip(v.primal_integral),
                :mean_rank_our5 => meanskip(v.rank_our5), :mean_rank_all => meanskip(v.rank_all),
                :n_best_of_our_five => m in OUR ? count(isequal(true), v.best_of_our_five) : missing]
        for (lbl, other) in (("random", "random"), ("CPSAT_1w", "CPSAT_1w"), ("C_v3", "PolicyC_Dynamic_v3"))
            w, l, t = wlt(z, keys39, m, other)
            append!(cols, [Symbol("wins_vs_$lbl") => w, Symbol("losses_vs_$lbl") => l, Symbol("ties_vs_$lbl") => t])
        end
        append!(cols, [:med_instances => nrow(p), :med_mean_gap => meanskip(p.median_gap), :med_median_gap => medianskip(p.median_gap),
                       :med_mean_primal_integral => meanskip(p.median_primal_integral),
                       :med_mean_rank_our5 => meanskip(p.median_rank_our5), :med_mean_rank_all => meanskip(p.median_rank_all),
                       :med_n_best_of_our_five => m in OUR ? count(isequal(true), p.median_best_of_our_five) : missing])
        for (lbl, other) in (("random", "random"), ("CPSAT_1w", "CPSAT_1w"), ("C_v3", "PolicyC_Dynamic_v3"))
            w, l, t = wlt(zmed, keys13, m, other)
            append!(cols, [Symbol("med_wins_vs_$lbl") => w, Symbol("med_losses_vs_$lbl") => l, Symbol("med_ties_vs_$lbl") => t])
        end
        push!(summ, (; cols...); promote = true)
    end
    CSV.write(joinpath(C, "summary.csv"), summ)

    pw = DataFrame()
    for (ia, a) in enumerate(ALL), b in ALL[ia+1:end]
        w, l, t = wlt(z, keys39, a, b)
        mw, ml, mt = wlt(zmed, keys13, a, b)
        push!(pw, (method_a = a, method_b = b, a_wins = w, a_losses = l, ties = t, pairs = w + l + t,
                   median_a_better = mw, median_b_better = ml, median_ties = mt,
                   sign_test_p_two_sided = sign_test(mw, ml)); promote = true)
    end
    CSV.write(joinpath(C, "pairwise.csv"), pw)

    fam = DataFrame()
    for (f, insts) in FAMILIES, m in ALL
        p = per[(per.method .== m) .& in.(per.instance, Ref(insts)) .& .!ismissing.(per.median_gap), :]
        push!(fam, (family = f, instances = join(insts, " "), method = m, n_instances = nrow(p),
                    mean_of_median_gaps = meanskip(p.median_gap)); promote = true)
    end
    CSV.write(joinpath(C, "family.csv"), fam)

    # --- plots ---
    lay(n) = (ceil(Int, n / 4), 4)
    figsize = (2400, 1700)
    for s in SEEDS
        tr = traces[traces.seed .== s, :]
        panels = [gap_panel(tr, i, ALL, refs[i], T; legend = i == insts13[1] ? :topright : false) for i in insts13 if haskey(refs, i)]
        isempty(panels) || savefig(plot(panels...; layout = length(panels), size = figsize, dpi = 90, plot_title = "seed $s",
                                        left_margin = 8Plots.mm, bottom_margin = 6Plots.mm), joinpath(C, "anytime_gap_all13_seed$s.png"))
    end
    msel = DataFrame(instance = String[], method = String[], seed = Int[])
    foreach(r -> ismissing(r.median_seed) || push!(msel, (r.instance, r.method, r.median_seed)), eachrow(per))
    trm = innerjoin(traces, msel, on = [:instance, :method, :seed])
    panels = [gap_panel(trm, i, ALL, refs[i], T; legend = i == insts13[1] ? :topright : false) for i in insts13 if haskey(refs, i)]
    isempty(panels) || savefig(plot(panels...; layout = length(panels), size = figsize, dpi = 90, plot_title = "median run (seed with the median final makespan)",
                                    left_margin = 8Plots.mm, bottom_margin = 6Plots.mm), joinpath(C, "anytime_gap_all13_median.png"))
    mk = Dict(42 => :circle, 43 => :utriangle, 44 => :diamond)
    panels = map(insts13) do i
        q = plot(; title = i, ylabel = "final gap [%]", titlefontsize = 10, legend = i == insts13[1] ? :topright : false,
                 xticks = (1:length(ALL), [SHORT[m] for m in ALL]), xrotation = 45)
        for (k, m) in enumerate(ALL)
            d = rows[(rows.instance .== i) .& (rows.method .== m) .& (rows.flag .== ""), :]
            isempty(d) && continue
            c = STYLE[m][1]
            for s in SEEDS
                g = d[d.seed .== s, :primal_gap]
                isempty(g) || scatter!(q, [k + 0.12 * (s - 43)], 100 .* g; color = c, marker = mk[s], ms = 5,
                                       label = (k == 1 ? "seed $s" : ""))
            end
            g = 100 .* d.primal_gap
            plot!(q, [k - 0.3, k + 0.3], fill(median(g), 2); color = :black, lw = 2, label = "")
            plot!(q, [k, k], [minimum(g), maximum(g)]; color = c, lw = 1, label = "")
        end
        q
    end
    savefig(plot(panels...; layout = length(panels), size = figsize, dpi = 90, plot_title = "final primal gap per seed (black = median)",
                 left_margin = 8Plots.mm, bottom_margin = 10Plots.mm), joinpath(C, "final_gap_strip.png"))
    if !isempty(its)
        solved = its[its.sub_status .!= "SKIPPED_DUPLICATE", :]
        fp = map(insts13) do i
            d = solved[solved.instance .== i, :]
            q = plot(; title = i, ylabel = "free y", titlefontsize = 10, legend = false,
                     xticks = (1:length(FAO), [SHORT[m] for m in FAO]))
            for (k, m) in enumerate(FAO)
                v = d[d.method .== m, :n_free_y]
                isempty(v) && continue
                q1, med, q3 = quantile(v, [0.25, 0.5, 0.75]); c = STYLE[m][1]
                plot!(q, Shape([k - 0.3, k + 0.3, k + 0.3, k - 0.3], [q1, q1, q3, q3]); color = c, alpha = 0.5)
                plot!(q, [k - 0.3, k + 0.3], [med, med]; color = :black, lw = 2)
                plot!(q, [k, k], [minimum(v), q1]; color = c); plot!(q, [k, k], [q3, maximum(v)]; color = c)
            end
            q
        end
        savefig(plot(fp...; layout = length(fp), size = figsize, dpi = 90, plot_title = "free y per solved sub-problem (all seeds)"),
                joinpath(C, "free_y_distribution.png"))
    end
    if !isempty(runsall)
        xs = 1:length(insts13)
        for (col, file, lbl, ysc) in ((:median_sub_time, "median_sub_time.png", "median sub-problem time [s] (log), mean over seeds", :log10),
                                      (:share_time_limit, "share_time_limit.png", "share of sub-problems hitting 7.5 s, mean over seeds", :identity))
            p = plot(; xticks = (xs, insts13), xrotation = 45, ylabel = lbl, yscale = ysc, size = (1100, 520), dpi = 120,
                     legend = :outertopright, title = string(col), titlefontsize = 11)
            for m in FAO
                v = [let x = runsall[(runsall.instance .== i) .& (runsall.method .== m), col]
                         x = collect(skipmissing(x)); isempty(x) ? NaN : max(mean(x), ysc == :log10 ? 1e-4 : 0.0) end for i in insts13]
                c, ls = STYLE[m]
                plot!(p, xs, v; marker = :circle, lw = 2, color = c, ls = ls, label = m)
            end
            savefig(p, joinpath(C, file))
        end
    end
    open(joinpath(C, "README.txt"), "w") do io
        println(io, "All 13 large instances × 3 seeds (42, 43, 44), built by scripts/benchmark_large_seeds.jl --combined-13x3.")
        println(io, "Inputs (read only):")
        foreach(x -> println(io, "  seed $(x[1]): results/$(x[2]) ($(join(x[3], ", ")); $(length(x[4]) == 2 ? "CP-SAT" : length(x[4]) == 5 ? "our 5 methods" : "all 7 methods"))"), inputs)
        println(io, "Flags (comparison_all.csv, per_instance.csv): MISSING = no result; STALLED (unrepaired) = scripts/stall_check.py")
        println(io, "  finds the run stalled. Flagged cells are listed but excluded from every statistic, rank and win count.")
        println(io, "Definitions:")
        println(io, "  gap = (final makespan − reference) / reference (reference values: each folder's reference_values.csv);")
        println(io, "  primal integral = mean primal gap [%] over 0…1200 s (step function).")
        println(io, "  rank_all / rank_our5: rank by final makespan per instance-seed among all valid methods / among random, gurobi,")
        println(io, "  A v2, B v2, C v3 (1 = best, ties averaged). best_of_our_five: best (incl. ties) of our five methods.")
        println(io, "  per_instance.csv: per instance × method over the valid seeds: median / mean / min / max makespan and gap,")
        println(io, "  sample std of the gap, median / mean primal integral, median_seed = seed whose final makespan is the median")
        println(io, "  (odd number of valid seeds; ties → lower primal integral), mean ranks, and ranks of the per-instance medians.")
        println(io, "  summary.csv: per method over all instance-seed pairs (39 with complete data) and, prefixed med_, the same")
        println(io, "  statistics on the 13 per-instance medians; wins/losses/ties = strictly smaller / larger / equal final")
        println(io, "  makespan vs random, CPSAT_1w and C v3 (PolicyC_Dynamic_v3).")
        println(io, "  pairwise.csv: every pair of methods, wins/losses/ties over the instance-seed pairs, and a two-sided sign test")
        println(io, "  (Binomial(n, 1/2), ties dropped) on the 13 per-instance median makespans.")
        println(io, "  family.csv: mean of the per-instance median gaps per family: ", join(["$f = $(join(v, "/"))" for (f, v) in FAMILIES], "; "))
        println(io, "Plots: anytime_gap_all13_seed42/43/44.png, anytime_gap_all13_median.png (median-seed run per instance × method),")
        println(io, "  final_gap_strip.png (final gap per seed, black bar = median), free_y_distribution.png (all seeds),")
        println(io, "  median_sub_time.png / share_time_limit.png (mean over the seeds).")
        isempty(notes) || println(io, "notes: ", join(notes, "; "))
        println(io, "written: $(now())")
    end
    nflag = count(!=(""), rows.flag)
    write(joinpath(C, "STATUS.txt"), (nflag == 0 ? "DONE" : "DONE (with $nflag flagged cells, see README.txt)") *
          " — $(now()): $(nrow(rows)) instance × seed × method cells\n")
    println("combined 13×3 → $C ($(nflag) flagged cells)"); show(stdout, select(summ, 1:10); allrows = true); println()
end

function main(args = ARGS)
    opt(k, d) = (i = findfirst(startswith("--$k="), args); i === nothing ? d : split(args[i], '='; limit = 2)[2])
    SEED[] = parse(Int, opt("seed", "44"))
    T = parse(Float64, opt("time", "1200"))
    "--combined-13x2" in args && return combined_13x2(T)
    "--combined-13x3" in args && return combined_13x3(T)
    load_group!(String(opt("group", "")))
    out = String(opt("out", "benchmark_large_$(GROUP[])_seed$(SEED[])"))
    ENVFILE[] = String(opt("env-file", "environment.txt"))
    NOAGG[] = "--no-aggregate" in args
    insts = String.(split(opt("instances", join(INSTANCES, ",")), ','))
    methods = String.(split(opt("methods", join(ALL, ",")), ','))
    all(in(ALL), methods) || error("unknown method in $methods")
    all(in(INSTANCES), insts) || error("instances must belong to group $(GROUP[])")
    # never write into seed-42 folders or the complete seed-43 folders; v1_seed43 only gets the CP-SAT runs
    root = first(split(out, '/'))
    root == "benchmark_large_$(GROUP[])_seed$(SEED[])" || error("--out must be results/benchmark_large_$(GROUP[])_seed$(SEED[])[/…]")
    SEED[] == 42 && error("seed 42 folders are read only")
    if SEED[] == 43
        root == "benchmark_large_v1_seed43" || error("seed 43: only benchmark_large_v1_seed43 (missing CP-SAT runs) may be written")
        !("--dry-run" in args || "--check" in args || "--aggregate" in args || "--seed-compare" in args) &&
            !all(haskey.(Ref(CPSAT), methods)) && error("benchmark_large_v1_seed43: only CPSAT_1w / CPSAT_8w may be run")
    end
    if "--dry-run" in args
        dry_run(out, T, insts, methods)
    elseif "--check" in args
        check(out, T, insts, methods) || exit(1)
    elseif "--aggregate" in args
        aggregate(out, T, insts, methods)
    elseif "--seed-compare" in args
        seed_compare(out)
    else
        drive(out, T, insts, methods)
    end
end

end # module JSSPLabLargeSeeds

JSSPLabLargeSeeds.main()
