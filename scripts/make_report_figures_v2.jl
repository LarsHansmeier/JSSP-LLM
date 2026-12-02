#!/usr/bin/env julia
# =============================================================================
# make_report_figures_v2.jl — second set of report figures and tables → results/report_figures_v2/
# (extends scripts/make_report_figures.jl, which is kept unchanged for results/report_figures_v1/)
#
#   julia --project=. scripts/make_report_figures_v2.jl
#
# Part A  final large benchmark (12 instances × seeds 42/43/44, swv12 excluded): F1–F7, F2b, F3b, F4b
# Part B  development benchmark (60 s; ft10, la21, ta01, swv12): T_dev, F9
# Part C  calibration (seeds 42 + 43/44 if present): C1–C3 (swv12 excluded, see README)
# Part D  CP-SAT (discussion only): F8a, F8b, cpsat_summary.csv
#
# Inputs (read only): final benchmark folders and calibration_v1 in results/, development folders in results/development/, plus
# results/benchmark_large_combined_13x3 (cross-check) and results/calibration_v2/seed43, seed44.
# Every large-benchmark run is read from its own run folder runs/<instance>__<method>/ (repaired runs only).
# scripts/stall_check.py is applied to every large-benchmark input (scan files → stall_checks/); the
# script aborts if a used run is flagged. Final makespans, gaps, primal integrals, ranks and median seeds
# are cross-checked against benchmark_large_combined_13x3.
# =============================================================================
using CSV, DataFrames, Plots, Statistics, Printf, Dates
using Plots.PlotMeasures: mm
gr()

const ROOT = dirname(@__DIR__)
const RES = joinpath(ROOT, "results")                           # final benchmark folders, calibration_v1
const RES_DEV = joinpath(ROOT, "results", "development")       # development benchmark folders (Part B)
const COMBINED = joinpath(ROOT, "results", "benchmark_large_combined_13x3")
const CAL2 = joinpath(ROOT, "results", "calibration_v2")
const OUT = get(ENV, "REPORT_FIGURES_OUT", joinpath(ROOT, "results", "report_figures_v2"))   # env override: verification runs
const PY = joinpath(ROOT, ".venv-cpsat", "bin", "python")
const T = 1200.0
const SEEDS = [42, 43, 44]

const GROUPS = ["20×20" => ["ta21", "yn1"], "30 jobs" => ["ta31", "ta41", "ta42"], "50 jobs" => ["ta51", "ta61", "ta62"],
                "SWV" => ["swv11", "swv13"], "100×20" => ["ta71", "ta72"]]
const GNAMES = first.(GROUPS)
const INSTANCES = reduce(vcat, last.(GROUPS))
const GROUP_OF = Dict(i => g for (g, is) in GROUPS for i in is)
const SIZE = Dict("ta21" => "20×20", "yn1" => "20×20", "ta31" => "30×15", "ta41" => "30×20", "ta42" => "30×20",
                  "ta51" => "50×15", "ta61" => "50×20", "ta62" => "50×20", "swv11" => "50×10", "swv13" => "50×10",
                  "ta71" => "100×20", "ta72" => "100×20")

const OUR5 = ["gurobi", "random", "PolicyA_ScoreBased_fill", "PolicyB_StructureBased_v2", "PolicyC_Dynamic_v3"]
const CPSAT = ["CPSAT_1w", "CPSAT_8w"]
const ALL7 = vcat(OUR5, CPSAT)
const FAO4 = OUR5[2:5]
const POL3 = OUR5[3:5]
const CMP5 = ["random", "PolicyB_StructureBased_v2", "PolicyC_Dynamic_v3", "CPSAT_1w", "CPSAT_8w"]
const NAME = Dict("gurobi" => "Full model", "random" => "Random", "PolicyA_ScoreBased_fill" => "Policy A",
                  "PolicyB_StructureBased_v2" => "Policy B", "PolicyC_Dynamic_v3" => "Policy C",
                  "CPSAT_1w" => "CP-SAT 1 worker", "CPSAT_8w" => "CP-SAT 8 workers")
const COLOR = Dict("gurobi" => colorant"#8C8C8C", "random" => colorant"#000000",
                   "PolicyA_ScoreBased_fill" => colorant"#E69F00", "PolicyB_StructureBased_v2" => colorant"#0072B2",
                   "PolicyC_Dynamic_v3" => colorant"#009E73", "CPSAT_1w" => colorant"#7B3294", "CPSAT_8w" => colorant"#8B1A1A")
const LS = Dict("gurobi" => :dot, "random" => :dash, "PolicyA_ScoreBased_fill" => :dashdotdot,
                "PolicyB_StructureBased_v2" => :solid, "PolicyC_Dynamic_v3" => :dashdot,
                "CPSAT_1w" => :dot, "CPSAT_8w" => :dashdotdot)
const LW = Dict(m => (m in ("PolicyB_StructureBased_v2", "PolicyC_Dynamic_v3") ? 1.8 : 1.5) for m in ALL7)
# neighbourhood types coloured by meaning (no method colour reused)
const TYPE_KIND = Dict("BB" => "block", "CB" => "block", "TW" => "window", "M" => "machine", "MA" => "machine",
                       "J" => "job", "fallback" => "fallback")
const KIND_COLOR = Dict("block" => colorant"#88CCEE", "window" => colorant"#DDCC77", "machine" => colorant"#CC6677",
                        "job" => colorant"#332288", "fallback" => colorant"#DDDDDD")
const TYPES = Dict("PolicyB_StructureBased_v2" => ["BB", "M", "J", "TW"], "PolicyC_Dynamic_v3" => ["CB", "TW", "MA"])

const BENCH = Dict("v1" => ["ta41", "ta61", "swv12", "ta71"], "v2" => ["swv11", "ta31", "ta51", "ta72"],
                   "v3" => ["ta21", "yn1", "ta42", "ta62", "swv13"])
const BENCH_OF = Dict(i => b for (b, is) in BENCH for i in is)
folder(b, s) = s == 42 ? "benchmark_large_$b" : "benchmark_large_$(b)_seed$s"
source(inst, s, m) = (BENCH_OF[inst] == "v1" && s == 42 && m in CPSAT) ? "benchmark_large_cpsat_v1" : folder(BENCH_OF[inst], s)
const INPUTS = vcat([folder(b, s) for b in ("v1", "v2", "v3") for s in SEEDS], ["benchmark_large_cpsat_v1"])

die(msg) = (println(stderr, "\nABORTED: ", msg); exit(1))
say(x...) = (println(x...); flush(stdout))
pct(x, d) = x === missing ? "--" : @sprintf("%.*f", d, 100x)
q25(v) = quantile(v, 0.25); q75(v) = quantile(v, 0.75)

# --- stall check (as v1) --------------------------------------------------------------------------------
function stall_checks()
    sdir = joinpath(OUT, "stall_checks"); mkpath(sdir)
    used = Set("$(i)__$(m)" for i in INSTANCES for m in ALL7)
    lines = String[]
    for f in INPUTS
        scan = joinpath(sdir, f); target = joinpath(RES, f); tmp = nothing
        if f == "benchmark_large_cpsat_v1"
            # no runs/ folder: temporary run folders; `started` there is UTC, so the start is derived from the
            # raw meta file's mtime (local time), as stall_check.py does for every other CP-SAT run folder
            tmp = mktempdir(); target = joinpath(tmp, f)
            for r in eachrow(CSV.read(joinpath(RES, f, "runs.csv"), DataFrame))
                d = joinpath(target, "runs", "$(r.instance)__$(r.method)"); mkpath(d)
                CSV.write(joinpath(d, "run.csv"), select(DataFrame(r), Not(:started)))
                meta = joinpath(RES, f, "raw", "$(r.instance)_$(r.method)_meta.csv")
                cp(meta, joinpath(d, "cpsat_meta.csv")); run(`touch -r $meta $(joinpath(d, "cpsat_meta.csv"))`)
                touch(joinpath(d, "DONE"))
            end
        end
        out = IOBuffer()
        proc = run(pipeline(ignorestatus(`$PY $(joinpath(ROOT, "scripts", "stall_check.py")) $target --scan-dir=$scan`); stdout = out, stderr = out))
        txt = String(take!(out)); tmp === nothing || rm(tmp; recursive = true)
        proc.exitcode in (0, 2) || die("stall check failed on $f:\n$txt")
        m = match(r"STALLED_RUNS=(.*)$", strip(txt))
        flagged = m === nothing ? die("stall check output not understood for $f:\n$txt") : filter(!isempty, split(m[1], ","))
        bad = filter(in(used), flagged)
        isempty(bad) || die("stall check flags run(s) used in the report in $f: $(join(bad, ", "))")
        n = match(r"(\d+) runs scanned", txt)
        push!(lines, "$f: $(n === nothing ? "?" : n[1]) runs scanned, $(length(flagged)) flagged")
    end
    write(joinpath(sdir, "summary.txt"), "stall check ($(now())), scripts/stall_check.py --scan-dir (no writes into the inputs)\n" * join(lines, "\n") * "\n")
    foreach(l -> say("  ", l), lines)
end

# --- loading (as v1, plus per-run solve efficiency and type statistics) -----------------------------------
function stepfun(times, incs, initial)
    o = sortperm(times)
    t = vcat(0.0, Float64.(times[o])); z = vcat(Float64(initial), Float64.(incs[o]))
    return t, accumulate(min, z)
end
evalstep(t, z, x) = z[searchsortedlast(t, x)]
function primal_integral(times, incs, ref; horizon = T)
    area, t_prev, g_prev = 0.0, 0.0, 100 * (incs[1] - ref) / ref
    for (t, z) in zip(times, incs)
        t = min(t, horizon); area += g_prev * (t - t_prev); t_prev, g_prev = t, 100 * (z - ref) / ref
    end
    return (area + g_prev * (horizon - t_prev)) / horizon
end
# reference rule v2: best known upper bound on optimizizer.com for all 12 evaluation instances (accessed 2026-11-29;
# both pages "Last update: November 08, 2026"); (value, LB, proven optimal, page, UB citation key)
const REF_ACCESS = "2026-11-29"
const NEWREF = Dict(
    "ta21" => (1642, 1642, true, "TA.php", "Shylo2008"), "yn1" => (884, 869, false, "Extra.php", "GTA2013"),
    "ta31" => (1764, 1764, true, "TA.php", "AELS1999"), "ta41" => (2006, 1912, false, "TA.php", "Shylo2008"),
    "ta42" => (1939, 1887, false, "TA.php", "PMAEDC2019"), "ta51" => (2760, 2760, true, "TA.php", "Ta1994"),
    "ta61" => (2868, 2868, true, "TA.php", "NS1993"), "ta62" => (2869, 2869, true, "TA.php", "Ca2003"),
    "swv11" => (2983, 2983, true, "Extra.php", "GTA2013"), "swv13" => (3104, 3104, true, "Extra.php", "GTA2013"),
    "ta71" => (5464, 5464, true, "TA.php", "Ta1994"), "ta72" => (5181, 5181, true, "TA.php", "Ta1994"))
const LB_CITE = Dict("ta21" => "CPO2015", "yn1" => "YMRL2026", "ta31" => "Ta1994", "ta41" => "RL2024", "ta42" => "RL2024",
                     "ta51" => "Ta1994", "ta61" => "Ta1994", "ta62" => "Va1995", "swv11" => "", "swv13" => "",
                     "ta71" => "Ta1994", "ta72" => "Ta1994")
refs_cache = Dict{String,DataFrame}()
"Old (v1) reference value: the folder's reference_values.csv."
reference(f, inst) = (df = get!(() -> CSV.read(joinpath(RES, f == "benchmark_large_cpsat_v1" ? "benchmark_large_v1" : f,
                                                        "reference_values.csv"), DataFrame), refs_cache, f);
                      Int(only(df[df.instance .== inst, :reference])))
cpsat_v1_runs = nothing; cpsat_v1_traces = nothing

function load_run(inst, s, m)
    f = source(inst, s, m); ref_old = reference(f, inst); ref = NEWREF[inst][1]
    its = nothing; plog = nothing
    if f == "benchmark_large_cpsat_v1"
        global cpsat_v1_runs, cpsat_v1_traces
        cpsat_v1_runs === nothing && (cpsat_v1_runs = CSV.read(joinpath(RES, f, "runs.csv"), DataFrame);
                                      cpsat_v1_traces = CSV.read(joinpath(RES, f, "traces.csv"), DataFrame))
        run = only(eachrow(cpsat_v1_runs[(cpsat_v1_runs.instance .== inst) .& (cpsat_v1_runs.method .== m), :]))
        tr = cpsat_v1_traces[(cpsat_v1_traces.instance .== inst) .& (cpsat_v1_traces.method .== m), :]
    else
        dir = joinpath(RES, f, "runs", "$(inst)__$(m)")
        (isfile(joinpath(dir, "DONE")) || isfile(joinpath(dir, "done"))) || die("no complete run folder $dir")
        run = only(eachrow(CSV.read(joinpath(dir, "run.csv"), DataFrame)))
        tr = CSV.read(joinpath(dir, "trace.csv"), DataFrame)
        isfile(joinpath(dir, "iterations.csv")) && (its = CSV.read(joinpath(dir, "iterations.csv"), DataFrame))
        isfile(joinpath(dir, "policy_log.csv")) && (plog = CSV.read(joinpath(dir, "policy_log.csv"), DataFrame))
    end
    hasproperty(run, :seed) && !ismissing(run.seed) && Int(run.seed) != s && die("seed mismatch $inst $s $m")
    tr = tr[.!ismissing.(tr.incumbent), :]
    t, z = stepfun(tr.time, tr.incumbent, run.initial)
    inc = Int(run.incumbent)
    z[end] == inc || die("final trace incumbent ≠ run incumbent ($inst $s $m)")
    trs = sort(tr, :time)
    row = (instance = inst, seed = s, method = m, folder = f, reference = ref, initial = Int(run.initial), incumbent = inc,
           gap = (inc - ref) / ref, pint = primal_integral(trs.time, trs.incumbent, ref),
           reference_v1 = ref_old, gap_v1 = (inc - ref_old) / ref_old, pint_v1 = primal_integral(trs.time, trs.incumbent, ref_old),
           calls = missing, share_tl = missing,
           imp_opt = missing, time_opt = missing, n_opt = missing, imp_tl = missing, time_tl = missing, n_tl = missing)
    if its !== nothing
        sort!(its, :iteration)
        d = its[its.sub_status .!= "SKIPPED_DUPLICATE", :]
        # solve efficiency: improvement = current makespan before − after an accepted iteration (0 otherwise)
        cur = Float64(run.initial); io = to = it_ = tt = 0.0; no = nt = 0
        for r in eachrow(d)
            imp = 0.0
            if coalesce(r.accepted, false) && !ismissing(r.sub_makespan)
                imp = max(0.0, cur - r.sub_makespan); cur = min(cur, Float64(r.sub_makespan))
            end
            if r.sub_status == "OPTIMAL"
                io += imp; to += r.sub_time; no += 1
            elseif r.sub_status == "TIME_LIMIT"
                it_ += imp; tt += r.sub_time; nt += 1
            end
        end
        cur == inc || die("iteration log of $inst $s $m does not reproduce the final incumbent ($cur vs $inc)")
        row = merge(row, (calls = nrow(d), share_tl = count(==("TIME_LIMIT"), d.sub_status) / nrow(d),
                          imp_opt = io, time_opt = to, n_opt = no, imp_tl = it_, time_tl = tt, n_tl = nt))
    end
    types = DataFrame()
    if plog !== nothing
        hasproperty(plog, :skipped) && (plog = plog[.!coalesce.(plog.skipped, false), :])   # C v3: skipped = no solve
        plog = plog[.!ismissing.(plog.improved), :]        # last call not solved (time limit) carries no outcome
        for ty in unique(string.(plog.type))
            sel = string.(plog.type) .== ty
            push!(types, (instance = inst, seed = s, method = m, type = ty, iterations = count(sel),
                          improving = count(plog.improved[sel])))
        end
    end
    return row, (t, z), types
end

function load_all()
    rows = DataFrame(); traces = Dict{Tuple{String,Int,String},Tuple{Vector{Float64},Vector{Float64}}}(); types = DataFrame()
    for inst in INSTANCES, s in SEEDS, m in ALL7
        r, tz, ty = load_run(inst, s, m)
        push!(rows, r; promote = true); traces[(inst, s, m)] = tz; append!(types, ty; promote = true)
    end
    rows.rank_avg = fill(NaN, nrow(rows))
    for g in groupby(view(rows, in.(rows.method, Ref(OUR5)), :), [:instance, :seed])
        for r in eachrow(g)
            r.rank_avg = 1 + count(<(r.incumbent), g.incumbent) + (count(==(r.incumbent), g.incumbent) - 1) / 2
        end
    end
    return rows, traces, types
end

function per_instance(rows)
    med = DataFrame()
    for g in groupby(rows, [:instance, :method])
        nrow(g) == 3 || die("$(g.instance[1]) $(g.method[1]): $(nrow(g)) seeds")
        mz = median(g.incumbent); c = g[g.incumbent .== mz, :]
        push!(med, (instance = g.instance[1], method = g.method[1], median_makespan = mz, median_gap = median(g.gap),
                    median_gap_v1 = median(g.gap_v1), min_gap = minimum(g.gap), max_gap = maximum(g.gap),
                    median_seed = c.seed[argmin(c.pint)], median_seed_v1 = c.seed[argmin(c.pint_v1)],
                    mean_rank = all(isnan, g.rank_avg) ? NaN : mean(g.rank_avg)))
    end
    return med
end
mget(med, i, m, col) = only(med[(med.instance .== i) .& (med.method .== m), col])
rget(rows, i, s, m, col) = only(rows[(rows.instance .== i) .& (rows.seed .== s) .& (rows.method .== m), col])

function crosscheck(rows, med)
    c = CSV.read(joinpath(COMBINED, "comparison_all.csv"), DataFrame); c.flag = coalesce.(string.(c.flag), "")
    pi = CSV.read(joinpath(COMBINED, "per_instance.csv"), DataFrame)
    maxd = 0.0
    for r in eachrow(rows)
        x = only(eachrow(c[(c.instance .== r.instance) .& (c.seed .== r.seed) .& (c.method .== r.method), :]))
        isempty(x.flag) || die("combined_13x3 flags $(r.instance) $(r.seed) $(r.method)")
        x.source == r.folder || die("source folder differs: $(r.instance) $(r.seed) $(r.method)")
        Int(x.incumbent) == r.incumbent && abs(x.primal_gap - r.gap_v1) < 1e-12 || die("incumbent/gap differs: $(r.instance) $(r.seed) $(r.method)")
        maxd = max(maxd, abs(x.primal_integral - r.pint_v1))
        r.method in OUR5 && (abs(x.rank_our5 - r.rank_avg) < 1e-9 || die("rank differs: $(r.instance) $(r.seed) $(r.method)"))
    end
    maxd < 1e-6 || die("primal integral differs from combined_13x3 by up to $maxd")
    for r in eachrow(med)
        Int(only(pi[(pi.instance .== r.instance) .& (pi.method .== r.method), :median_seed])) == r.median_seed_v1 ||
            die("median seed differs: $(r.instance) $(r.method)")
        r.median_seed == r.median_seed_v1 || say("  note: median seed of $(r.instance) $(r.method) changes with the new reference")
    end
    say("  ranks (makespan-based) identical to combined_13x3 for all 180 non-CP-SAT runs; reference change does not affect them")
    say("  cross-check vs combined_13x3: $(nrow(rows)) runs identical (max |Δ primal integral| $(@sprintf("%.0e", maxd)))")
end

# --- plotting helpers ---------------------------------------------------------------------------------------
const W = 591; const HALF = 295               # 15 cm / 7.5 cm at 100 px/in (PNG); PDF written at 0.72 scale (pt)
cm(x) = round(Int, x / 2.54 * 100)
const BASE = (fontfamily = "Helvetica", guidefontsize = 9, tickfontsize = 9, legendfontsize = 9, titlefontsize = 9,
              framestyle = :axes, grid = true, gridalpha = 0.18, gridlinewidth = 0.5, gridstyle = :solid,
              foreground_color_legend = nothing, background_color_legend = nothing, titlelocation = :left)
const XT_TIME = ([1, 10, 100, 1000], ["1", "10", "100", "1000"])
const PCT_TICKS = (0:0.2:1, ["0", "20", "40", "60", "80", "100"])
const WRITTEN = String[]

function save(p, base, data::DataFrame)
    savefig(plot(p; dpi = 300), joinpath(OUT, base * ".png"))
    w, h = p.attr[:size]
    savefig(plot(p; size = (0.72w, 0.72h), thickness_scaling = 0.72), joinpath(OUT, base * ".pdf"))
    CSV.write(joinpath(OUT, base * ".csv"), data)
    push!(WRITTEN, base); say("  wrote $base.pdf/.png/.csv")
end

"Legend-only panel: kind :line (line style), :bar (filled box), :band (line with band)."
function legend_panel(methods; ncol = length(methods), kind = :line, extra = Tuple[])
    q = plot(; BASE..., framestyle = :none, grid = false, legend = :top, legend_column = ncol, xlims = (0, 1), ylims = (0, 1))
    for m in methods
        if kind == :bar
            plot!(q, Shape([NaN], [NaN]); fillcolor = COLOR[m], linecolor = COLOR[m], label = NAME[m])
        else
            plot!(q, [NaN], [NaN]; color = COLOR[m], ls = LS[m], lw = LW[m], label = NAME[m])
        end
    end
    for (lab, kw) in extra
        plot!(q, Shape([NaN], [NaN]); label = lab, kw...)
    end
    return q
end
with_legend(p, leg, h; frac = 0.08) = plot(p, leg; layout = grid(2, 1; heights = [1 / (1 + frac), frac / (1 + frac)]),
                                            size = (p.attr[:size][1], round(Int, p.attr[:size][2] * (1 + frac))))

rect!(p, x0, x1, y0, y1, c; kw...) = plot!(p, Shape([x0, x1, x1, x0], [y0, y0, y1, y1]); fillcolor = c, linecolor = c,
                                           lw = 0.4, label = "", kw...)
"Vertical IQR error bar with caps."
function errbar!(p, x, lo, hi; w = 0.03, c = :black)
    plot!(p, [x, x], [lo, hi]; color = c, lw = 0.8, label = "")
    plot!(p, [x - w, x + w], [lo, lo]; color = c, lw = 0.8, label = "")
    plot!(p, [x - w, x + w], [hi, hi]; color = c, lw = 0.8, label = "")
end

# --- Part A ------------------------------------------------------------------------------------------------------
"F1: heatmap of mean rank (colour) with the median gap as text; bottom row = all 36 runs."
function F1(rows, med)
    r5 = rows[in.(rows.method, Ref(OUR5)), :]
    labels = vcat(INSTANCES, ["All"]); nr = length(labels)
    Z = fill(NaN, nr, 5); txt = fill("", nr, 5); data = DataFrame()
    for (j, m) in enumerate(OUR5)
        for (i, inst) in enumerate(INSTANCES)
            Z[i, j] = mget(med, inst, m, :mean_rank); g = mget(med, inst, m, :median_gap)
            txt[i, j] = @sprintf("%.1f", 100g)
            push!(data, (row = inst, group = GROUP_OF[inst], method = NAME[m], mean_rank = Z[i, j], gap_pct = 100g, gap_stat = "median over 3 seeds"))
        end
        x = r5[r5.method .== m, :]
        Z[nr, j] = mean(x.rank_avg); txt[nr, j] = @sprintf("%.1f", 100mean(x.gap))
        push!(data, (row = "All", group = "All", method = NAME[m], mean_rank = Z[nr, j], gap_pct = 100mean(x.gap), gap_stat = "mean over 36 runs"))
    end
    ys = Float64[]; y = 0.0; centres = Tuple{String,Float64}[]; seps = Float64[]
    for (g, is) in GROUPS
        y0 = y + 1
        for _ in is; y += 1; push!(ys, y); end
        push!(centres, (g, (y0 + y) / 2)); push!(seps, y + 0.5)
    end
    y += 1.4; push!(ys, y)                            # gap before "All"
    grad = cgrad([colorant"#08306B", colorant"#4292C6", colorant"#DEEBF7"])
    p = plot(; BASE..., grid = false, framestyle = :box, foreground_color_border = :white, foreground_color_axis = :white, yflip = true, xlims = (0.5, 5.5), ylims = (0.5, y + 0.5),
             xticks = (1:5, [NAME[m] for m in OUR5]), yticks = (ys, labels), xmirror = true, legend = false,
             colorbar = true, clims = (1, 5), colorbar_title = "mean rank (1 = best)", colorbar_titlefontsize = 9,
             colorbar_tickfontsize = 9, tick_direction = :none)
    for (i, yy) in enumerate(ys), j in 1:5
        v = Z[i, j]; c = get(grad, (v - 1) / 4)
        rect!(p, j - 0.5, j + 0.5, yy - 0.5, yy + 0.5, c; linecolor = :white, lw = 1.5)
        annotate!(p, j, yy, text(txt[i, j], 9, "Helvetica", v < 2.8 ? :white : :black))
    end
    heatmap!(p, [NaN 1.0; 5.0 NaN]; c = grad, clims = (1, 5), alpha = 0)   # colour bar only
    foreach(s -> plot!(p, [0.5, 5.5], [s, s]; color = :grey25, lw = 1.2, label = ""), seps[1:end-1])
    gl = plot(; BASE..., framestyle = :none, grid = false, yflip = true, ylims = (0.5, y + 0.5), xlims = (0, 1), legend = false)
    for (g, c) in centres; annotate!(gl, 1.0, c, text(g, 9, "Helvetica", :right)); end
    annotate!(gl, 1.0, y, text("", 9))
    fig = plot(gl, p; layout = grid(1, 2; widths = [0.13, 0.87]), size = (W, cm(11)), left_margin = 0mm)
    save(fig, "F1_rank_heatmap", data)
    return data
end


"F1c: horizontal boxplots of the per-instance mean rank (12 values per method), sorted by median, best at the top."
function F1c(rows)
    ru = CSV.read(joinpath(OUT, "runs_used.csv"), DataFrame)               # rank_avg as written for this report
    ru = ru[in.(ru.method, Ref(OUR5)), :]
    any(==("swv12"), ru.instance) && die("F1c: swv12 in runs_used.csv")
    vals = Dict(m => [mean(ru[(ru.instance .== i) .& (ru.method .== m), :rank_avg]) for i in INSTANCES] for m in OUR5)
    for m in OUR5, (k, i) in enumerate(INSTANCES)                          # same as the in-memory ranks
        abs(vals[m][k] - mean(rows[(rows.instance .== i) .& (rows.method .== m), :rank_avg])) < 1e-12 || die("F1c: rank mismatch $i $m")
    end
    order = sort(OUR5; by = m -> (median(vals[m]), mean(vals[m])))
    data = DataFrame()
    for m in order
        v = vals[m]
        q1, q3 = quantile(v, 0.25), quantile(v, 0.75); iqr = q3 - q1
        inside = filter(x -> q1 - 1.5iqr - 1e-12 <= x <= q3 + 1.5iqr + 1e-12, v)       # Tukey whiskers
        push!(data, (method = NAME[m], n_instances = length(v), min = minimum(v), q1 = q1, median = median(v),
                     q3 = q3, max = maximum(v), mean = mean(v), whisker_low = minimum(inside), whisker_high = maximum(inside),
                     n_outliers = length(v) - length(inside),
                     outliers = join([@sprintf("%s %.2f", INSTANCES[k], x) for (k, x) in enumerate(v) if !(x in inside)], "; ")))
    end
    nm = length(order)
    p = plot(; BASE..., size = (W, round(Int, 150 / 0.72)), yflip = true, xlims = (0.9, 5.1), ylims = (0.4, nm + 0.6),
             xticks = (1:5, string.(1:5)), yticks = (1:nm, [NAME[m] for m in order]), grid = false, legend = false,
             xlabel = "mean rank per instance (1 = best of five)", left_margin = 2mm, bottom_margin = 1mm)
    vline!(p, 1:5; color = :grey88, lw = 0.5, label = "")
    h = 0.28
    for (j, m) in enumerate(order)
        r = data[j, :]; c = COLOR[m]
        plot!(p, [r.whisker_low, r.q1], [j, j]; color = c, lw = 1, label = "")               # whiskers: 1.5 IQR (Tukey)
        plot!(p, [r.q3, r.whisker_high], [j, j]; color = c, lw = 1, label = "")
        foreach(x -> plot!(p, [x, x], [j - h / 2, j + h / 2]; color = c, lw = 1, label = ""), (r.whisker_low, r.whisker_high))
        plot!(p, Shape([r.q1, r.q3, r.q3, r.q1], [j - h, j - h, j + h, j + h]); fillcolor = c, fillalpha = 0.22,
              linecolor = c, lw = 1, label = "")
        plot!(p, [r.median, r.median], [j - h, j + h]; color = c, lw = 2.2, label = "")
        jit = [0.8h * sin(2.4k) for k in 1:length(vals[m])]                                    # deterministic jitter
        scatter!(p, vals[m], j .+ jit; color = c, ms = 2.6, msw = 0.4, msc = :white, alpha = 0.85, label = "")
    end
    save(p, "F1c_rank_boxplot", data)
    return data
end

const TGRID = 10 .^ range(0, log10(T); length = 200)
gapclosed(rows, traces, i, s, m) = let (t, z) = traces[(i, s, m)], z0 = rget(rows, i, s, m, :initial), ref = rget(rows, i, s, m, :reference)
    [clamp((z0 - evalstep(t, z, x)) / (z0 - ref), 0.0, 1.0) for x in TGRID]
end
function anytime_stats(rows, traces, m)
    M = reduce(hcat, [gapclosed(rows, traces, i, s, m) for i in INSTANCES for s in SEEDS])
    return ([q25(M[k, :]) for k in axes(M, 1)], [median(M[k, :]) for k in axes(M, 1)], [q75(M[k, :]) for k in axes(M, 1)])
end
"Anytime panel: median line per method, 25–75 % band (alpha 0.15, thin edge) for `banded`."
function anytime_panel!(p, S, methods, banded)
    for m in methods                               # bands first, lines on top
        m in banded || continue
        lo, md, hi = S[m]
        plot!(p, TGRID, lo; fillrange = hi, fillalpha = 0.15, fillcolor = COLOR[m], lw = 0, label = "")
        plot!(p, TGRID, lo; color = COLOR[m], lw = 0.5, alpha = 0.7, label = "")
        plot!(p, TGRID, hi; color = COLOR[m], lw = 0.5, alpha = 0.7, label = "")
    end
    for m in methods
        plot!(p, TGRID, S[m][2]; color = COLOR[m], ls = LS[m], lw = LW[m], label = "")
    end
    return p
end
anytime_axes(; kw...) = plot(; BASE..., xscale = :log10, xlims = (1, T), ylims = (0, 1), legend = false, xticks = XT_TIME,
                              yticks = PCT_TICKS, xlabel = "time (s, log scale)", ylabel = "gap closed (%)", kw...)
function anytime_data(S, methods)
    d = DataFrame(time = TGRID)
    for m in methods
        d[!, "$(NAME[m]) q25"] = S[m][1]; d[!, "$(NAME[m]) median"] = S[m][2]; d[!, "$(NAME[m]) q75"] = S[m][3]
    end
    return d
end

function F2(S)
    p = anytime_panel!(anytime_axes(; size = (W, cm(7.5)), left_margin = 2mm), S, OUR5, FAO4[[1, 3, 4]])
    save(with_legend(p, legend_panel(OUR5), 1; frac = 0.1), "F2_anytime_aggregated", anytime_data(S, OUR5))
    a = anytime_panel!(anytime_axes(; title = "Random and Policies A-C"), S, FAO4, FAO4)
    b = anytime_panel!(anytime_axes(; title = "Policy B vs. Random vs. Full model", ylabel = ""), S,
                       ["gurobi", "random", "PolicyB_StructureBased_v2"], ["gurobi", "random", "PolicyB_StructureBased_v2"])
    pair = plot(a, b; layout = (1, 2), size = (W, cm(7)), left_margin = 2mm, bottom_margin = 1mm)
    save(with_legend(pair, legend_panel(OUR5), 1; frac = 0.11), "F2b_anytime_aggregated_panels", anytime_data(S, OUR5))
end

"Grouped bars: per instance group and method the median and IQR of `vals(group, m)`."
function groupbars(stat, methods; ylabel, yscale = :identity, ylims = nothing, annotate = false, fmt = x -> @sprintf("%.1f", x),
                   size = (W, cm(7)), floor = 0.0, kw...)
    nm = length(methods); bw = 0.8 / nm
    p = plot(; BASE..., size = size, xticks = (1:5, GNAMES), xlims = (0.45, 5.55), ylabel = ylabel, legend = false,
             yscale = yscale, grid = false, kw...)
    hline!(p, [floor]; color = :grey70, lw = 0.4, label = "")
    data = DataFrame(); top = 0.0
    for (gi, g) in enumerate(GNAMES), (k, m) in enumerate(methods)
        v = stat(g, m); isempty(v) && continue
        md, lo, hi = median(v), q25(v), q75(v)
        x = gi - 0.4 + (k - 0.5) * bw
        rect!(p, x - 0.45bw, x + 0.45bw, floor, max(md, floor), COLOR[m])
        errbar!(p, x, max(lo, floor), max(hi, floor); w = 0.18bw)
        top = max(top, hi)
        annotate && annotate!(p, x, hi, text(" " * fmt(md), 7, "Helvetica", :left, :black, rotation = 90))
        push!(data, (group = g, method = NAME[m], n_runs = length(v), median = md, q25 = lo, q75 = hi))
    end
    ylims === nothing ? plot!(p; ylims = (floor, annotate ? 1.22top : 1.05top)) : plot!(p; ylims = ylims)
    return p, data
end
runs_of(rows, g, m) = rows[in.(rows.instance, Ref(last(GROUPS[findfirst(==(g), GNAMES)]))) .& (rows.method .== m), :]


"F2 variants: lines only (main text), bands for all five methods (appendix), and one panel per method."
function F2_variants(S)
    # lines only, total height ≈ 160 pt
    p = anytime_panel!(anytime_axes(; size = (W, round(Int, 160 / 0.72 / 1.14)), left_margin = 2mm, bottom_margin = 1mm), S, OUR5, String[])
    save(with_legend(p, legend_panel(OUR5), 1; frac = 0.14), "F2_anytime_lines", anytime_data(S, OUR5))
    # one panel, bands for all five (fill 0.15, thin outlines, medians on top)
    q = anytime_panel!(anytime_axes(; size = (W, cm(8)), left_margin = 2mm), S, OUR5, OUR5)
    save(with_legend(q, legend_panel(OUR5), 1; frac = 0.1), "F2_anytime_all_bands", anytime_data(S, OUR5))
    # five small panels: own median + band in colour, the other medians thin grey
    panels = Any[]
    for (k, m) in enumerate(OUR5)
        r = plot(; BASE..., xscale = :log10, xlims = (1, T), ylims = (0, 1), legend = false, title = NAME[m],
                 xticks = XT_TIME, yticks = PCT_TICKS, xlabel = k >= 4 ? "time (s, log scale)" : "",
                 ylabel = k in (1, 4) ? "gap closed (%)" : "")
        lo, md, hi = S[m]                                   # own band, then reference medians, then own median on top
        plot!(r, TGRID, lo; fillrange = hi, fillalpha = 0.15, fillcolor = COLOR[m], lw = 0, label = "")
        plot!(r, TGRID, lo; color = COLOR[m], lw = 0.5, alpha = 0.7, label = "")
        plot!(r, TGRID, hi; color = COLOR[m], lw = 0.5, alpha = 0.7, label = "")
        for o in OUR5
            o == m || plot!(r, TGRID, S[o][2]; color = colorant"#BDBDBD", lw = 0.6, label = "")
        end
        plot!(r, TGRID, md; color = COLOR[m], ls = LS[m], lw = LW[m], label = "")
        push!(panels, r)
    end
    key = plot(; BASE..., framestyle = :none, grid = false, legend = :left, xlims = (0, 1), ylims = (0, 1))
    plot!(key, [NaN], [NaN]; color = :black, lw = 1.6, label = " median")
    plot!(key, Shape([NaN], [NaN]); fillcolor = :grey40, fillalpha = 0.15, linecolor = :grey40, lw = 0.5, label = " 25-75 % band")
    plot!(key, [NaN], [NaN]; color = colorant"#BDBDBD", lw = 0.6, label = " other medians")
    fig = plot(panels..., key; layout = (2, 3), size = (W, round(Int, 300 / 0.72)), left_margin = 2mm, bottom_margin = 1mm)
    save(fig, "F2_anytime_bands_panels", anytime_data(S, OUR5))
end

function F3(rows)
    st(g, m) = 100 .* runs_of(rows, g, m).gap
    for (base, ms) in (("F3_gap_by_group", OUR5), ("F3b_gap_by_group_policies", FAO4))
        p, d = groupbars(st, ms; ylabel = "final primal gap (%)", annotate = true, left_margin = 2mm)
        save(with_legend(p, legend_panel(ms; kind = :bar), 1; frac = 0.1), base, d)
    end
end

function anytime_examples(rows, traces, med, methods, base)
    panels = Any[]; data = DataFrame()
    for i in ("ta21", "ta41", "ta51", "swv13")
        ref = rget(rows, i, 42, "random", :reference)
        g(s, m) = let (t, z) = traces[(i, s, m)]; [100 * (evalstep(t, z, x) - ref) / ref for x in TGRID] end
        q = plot(; BASE..., xscale = :log10, xlims = (1, T), legend = false, title = "$i ($(SIZE[i]))", xticks = XT_TIME,
                 xlabel = "time (s, log scale)", ylabel = "primal gap (%)")
        ymax = 0.0
        for m in methods
            G = reduce(hcat, [g(s, m) for s in SEEDS]); lo = vec(minimum(G; dims = 2)); hi = vec(maximum(G; dims = 2))
            plot!(q, TGRID, lo; fillrange = hi, fillalpha = 0.13, fillcolor = COLOR[m], lw = 0, label = "")
            ymax = max(ymax, maximum(hi))
            ms = mget(med, i, m, :median_seed)
            append!(data, DataFrame(instance = i, method = NAME[m], median_seed = ms, time = TGRID, gap_median_run = g(ms, m),
                                    gap_best_seed = lo, gap_worst_seed = hi))
        end
        for m in methods
            ms = mget(med, i, m, :median_seed); (t, z) = traces[(i, ms, m)]
            tt = vcat(1.0, t[t .> 1.0], T); zz = vcat(evalstep(t, z, 1.0), z[t .> 1.0], z[end])
            plot!(q, tt, 100 .* (zz .- ref) ./ ref; seriestype = :steppost, color = COLOR[m], ls = LS[m], lw = LW[m] - 0.2, label = "")
        end
        plot!(q; ylims = (0, 1.04ymax)); push!(panels, q)
    end
    grid4 = plot(panels...; layout = (2, 2), size = (W, cm(11)), left_margin = 1mm, bottom_margin = 1mm)
    save(with_legend(grid4, legend_panel(methods), 1; frac = 0.07), base, data)
end

function F5(types)
    # per run: share of the run's improving iterations by type, success rate per type; then mean over runs
    per = DataFrame()
    for g in groupby(types, [:instance, :seed, :method])
        totimp = sum(g.improving)
        for r in eachrow(g)
            push!(per, (instance = r.instance, seed = r.seed, method = r.method, type = r.type, iterations = r.iterations,
                        improving = r.improving, success = r.improving / r.iterations,
                        share = totimp > 0 ? r.improving / totimp : missing))
        end
    end
    CSV.write(joinpath(OUT, "F5_neighbourhood_types_per_run.csv"), per)
    data = DataFrame(); pooled = DataFrame(); norun = Dict{String,Int}()
    for m in ("PolicyB_StructureBased_v2", "PolicyC_Dynamic_v3")
        x = per[per.method .== m, :]
        runs = unique(x[:, [:instance, :seed]]); nrow(runs) == 36 || die("F5: $(nrow(runs)) runs for $m")
        noimp = [r for r in eachrow(runs) if sum(x[(x.instance .== r.instance) .& (x.seed .== r.seed), :improving]) == 0]
        norun[m] = length(noimp)
        for ty in TYPES[m]
            y = x[x.type .== ty, :]
            # a run without iterations of this type has no success rate (not averaged); share counts as 0
            sh = [let z = y[(y.instance .== r.instance) .& (y.seed .== r.seed), :]; isempty(z) ? 0.0 : coalesce(z.share[1], NaN) end
                  for r in eachrow(runs)]
            sh = filter(!isnan, sh)
            push!(data, (policy = NAME[m], type = ty, kind = TYPE_KIND[ty], runs_for_share = length(sh), mean_share = mean(sh),
                         runs_for_success = nrow(y), mean_success_rate = mean(y.success),
                         median_success_rate = median(y.success)))
            push!(pooled, (policy = NAME[m], type = ty, iterations = sum(y.iterations), improving = sum(y.improving),
                           success_rate = sum(y.improving) / sum(y.iterations), share_of_improvements = sum(y.improving) / sum(x.improving)))
        end
    end
    CSV.write(joinpath(OUT, "F5_neighbourhood_types_pooled.csv"), pooled)
    pols = ["Policy B", "Policy C"]
    a = plot(; BASE..., yflip = true, xlims = (0, 1), ylims = (0.4, 2.6), yticks = (1:2, pols), grid = false,
             xticks = PCT_TICKS, xlabel = "share of improving iterations (%)", legend = false)
    for (j, pn) in enumerate(pols)
        x0 = 0.0
        for r in eachrow(data[data.policy .== pn, :])
            c = KIND_COLOR[r.kind]
            rect!(a, x0, x0 + r.mean_share, j - 0.32, j + 0.32, c; linecolor = :white, lw = 0.8)
            r.mean_share >= 0.06 && annotate!(a, x0 + r.mean_share / 2, j, text(r.type, 9, "Helvetica", r.kind == "job" ? :white : :black))
            x0 += r.mean_share
        end
    end
    ys = Float64[]; labs = String[]; y = 0.0
    for pn in pols
        for r in eachrow(data[data.policy .== pn, :]); y += 1; push!(ys, y); push!(labs, "$(pn[end]): $(r.type)"); end
        y += 0.5
    end
    mx = maximum(data.mean_success_rate)
    b = plot(; BASE..., yflip = true, ylims = (0.4, y + 0.1), yticks = (ys, labs), grid = false, legend = false,
             xlabel = "success rate (%)", xlims = (0, 1.3mx), xticks = (0:0.1:1.3mx, string.(0:10:round(Int, 130mx))))
    for (k, r) in enumerate(eachrow(data))
        rect!(b, 0, r.mean_success_rate, ys[k] - 0.36, ys[k] + 0.36, KIND_COLOR[r.kind])
        annotate!(b, r.mean_success_rate + 0.02mx, ys[k], text(@sprintf("%.1f", 100r.mean_success_rate), 9, "Helvetica", :left))
    end
    leg = plot(; BASE..., framestyle = :none, grid = false, legend = :top, legend_column = 4, xlims = (0, 1), ylims = (0, 1))
    for (k, lab) in (("block", "block (BB, CB)"), ("window", "window (TW)"), ("machine", "machine (M, MA)"), ("job", "job (J)"))
        plot!(leg, Shape([NaN], [NaN]); fillcolor = KIND_COLOR[k], linecolor = KIND_COLOR[k], label = lab)
    end
    pair = plot(a, b; layout = grid(1, 2; widths = [0.56, 0.44]), size = (W, cm(5.6)), bottom_margin = 2mm, left_margin = 1mm)
    save(plot(pair, leg; layout = @layout([a; b{0.13h}]), size = (W, cm(6.4))), "F5_neighbourhood_types", data)
    return data, pooled, norun
end

function F6(rows)
    st_tl(g, m) = 100 .* Float64.(runs_of(rows, g, m).share_tl)
    st_c(g, m) = Float64.(runs_of(rows, g, m).calls)
    a, da = groupbars(st_tl, FAO4; ylabel = "time-limited (%)", size = (HALF, cm(6.5)), xrotation = 30)
    b, db = groupbars(st_c, FAO4; ylabel = "Gurobi calls in 20 min", yscale = :log10, floor = 100.0, ylims = (100, 10000),
                      size = (HALF, cm(6.5)), xrotation = 30, yticks = ([100, 1000, 10000], ["100", "1000", "10000"]))
    da.metric .= "share_time_limited_pct"; db.metric .= "gurobi_calls"
    pair = plot(a, b; layout = (1, 2), size = (W, cm(6.5)), left_margin = 2mm, bottom_margin = 2mm)
    save(with_legend(pair, legend_panel(FAO4; kind = :bar), 1; frac = 0.1), "F6_subproblems", vcat(da, db))
    return vcat(da, db)
end

function F7(rows)
    ms = FAO4
    per = rows[in.(rows.method, Ref(ms)), [:instance, :seed, :method, :imp_opt, :time_opt, :n_opt, :imp_tl, :time_tl, :n_tl]]
    per.group = [GROUP_OF[i] for i in per.instance]
    per.rate_opt = [r.time_opt > 0 ? r.imp_opt / r.time_opt : missing for r in eachrow(per)]
    per.rate_tl = [r.time_tl > 0 ? r.imp_tl / r.time_tl : missing for r in eachrow(per)]
    CSV.write(joinpath(OUT, "F7_solve_efficiency_per_run.csv"), per)
    data = DataFrame(); overall = DataFrame()
    for g in GNAMES, m in ms, (cls, col) in (("optimal", :rate_opt), ("time-limited", :rate_tl))
        v = collect(skipmissing(per[(per.group .== g) .& (per.method .== m), col]))
        push!(data, (group = g, method = NAME[m], class = cls, n_runs = length(v),
                     median = isempty(v) ? missing : median(v), q25 = isempty(v) ? missing : q25(v), q75 = isempty(v) ? missing : q75(v)))
    end
    for m in ms
        x = per[per.method .== m, :]
        ro = sum(x.imp_opt) / sum(x.time_opt); rt = sum(x.imp_tl) / sum(x.time_tl)
        both = [r.rate_opt / r.rate_tl for r in eachrow(x) if !ismissing(r.rate_opt) && !ismissing(r.rate_tl) && r.rate_tl > 0]
        push!(overall, (method = NAME[m], pooled_rate_optimal = ro, pooled_rate_time_limited = rt, pooled_ratio = ro / rt,
                        share_improvement_from_optimal = sum(x.imp_opt) / (sum(x.imp_opt) + sum(x.imp_tl)),
                        share_solve_time_in_time_limited = sum(x.time_tl) / (sum(x.time_opt) + sum(x.time_tl)),
                        runs_with_both_rates_positive = length(both), median_per_run_ratio = isempty(both) ? missing : median(both),
                        runs_without_time_limited_gain = count(r -> !ismissing(r.rate_tl) && r.rate_tl == 0, eachrow(x)),
                        runs_without_time_limited_subproblems = count(ismissing, x.rate_tl)))
    end
    CSV.write(joinpath(OUT, "F7_solve_efficiency_overall.csv"), overall)
    # chart: log axis; zero medians drawn as a short stub at the floor and marked "0"
    FLOOR = 0.01
    nm = length(ms); bw = 0.8 / (2nm)
    p = plot(; BASE..., size = (W, cm(7.5)), xticks = (1:5, GNAMES), xlims = (0.45, 5.55), yscale = :log10, legend = false,
             ylabel = "makespan reduction per solve second", grid = false, left_margin = 2mm,
             ylims = (FLOOR, 10), yticks = ([0.01, 0.1, 1, 10], ["0.01", "0.1", "1", "10"]))
    for (gi, g) in enumerate(GNAMES), (k, m) in enumerate(ms), (c, cls) in enumerate(("optimal", "time-limited"))
        r = only(eachrow(data[(data.group .== g) .& (data.method .== NAME[m]) .& (data.class .== cls), :]))
        x = gi - 0.4 + (2(k - 1) + c - 0.5) * bw
        if r.median === missing
            annotate!(p, x, 1.6FLOOR, text("n/a", 6, "Helvetica", :black, rotation = 90))
            continue
        end
        top = max(r.median, FLOOR)
        rect!(p, x - 0.45bw, x + 0.45bw, FLOOR, top, c == 1 ? COLOR[m] : :white; linecolor = COLOR[m], lw = 0.8,
              fillstyle = c == 1 ? nothing : :/, fillcolor = COLOR[m])
        r.median <= FLOOR && annotate!(p, x, 1.6FLOOR, text("0", 7, "Helvetica", :black))
        r.q75 > FLOOR && errbar!(p, x, max(r.q25, FLOOR), r.q75; w = 0.3bw)
    end
    leg = legend_panel(ms; kind = :bar, ncol = 3,
                       extra = [("solid: optimal", (fillcolor = :grey60, linecolor = :grey60)),
                                ("hatched: time limit", (fillcolor = :white, linecolor = :grey30, fillstyle = :/))])
    save(with_legend(p, leg, 1; frac = 0.18), "F7_solve_efficiency", data)
    return data, overall
end

# --- Part D (CP-SAT) ----------------------------------------------------------------------------------------------
function F8(rows, S)
    p = anytime_panel!(anytime_axes(; size = (W, cm(7.5)), left_margin = 2mm), S, CMP5, CMP5)
    save(with_legend(p, legend_panel(CMP5; ncol = 3), 1; frac = 0.15), "F8a_cpsat_anytime", anytime_data(S, CMP5))
    st(g, m) = 100 .* runs_of(rows, g, m).gap
    q, d = groupbars(st, CMP5; ylabel = "final primal gap (%)", annotate = true, left_margin = 2mm)
    save(with_legend(q, legend_panel(CMP5; kind = :bar, ncol = 3), 1; frac = 0.15), "F8b_cpsat_by_group", d)
    summ = DataFrame()
    for g in vcat(GNAMES, ["All"])
        sel = g == "All" ? rows : rows[[GROUP_OF[i] == g for i in rows.instance], :]
        b = sel[sel.method .== "PolicyB_StructureBased_v2", :]; c1 = sel[sel.method .== "CPSAT_1w", :]
        zb = Dict((r.instance, r.seed) => r.incumbent for r in eachrow(b)); zc = Dict((r.instance, r.seed) => r.incumbent for r in eachrow(c1))
        w = count(k -> zb[k] < zc[k], keys(zb)); l = count(k -> zb[k] > zc[k], keys(zb))
        push!(summ, merge((group = g, n_runs = nrow(b)),
                          NamedTuple(Symbol("median_gap_pct_" * replace(NAME[m], " " => "_")) => 100median(sel[sel.method .== m, :gap]) for m in CMP5),
                          (policyB_wins_vs_cpsat1w = w, policyB_losses_vs_cpsat1w = l, ties = nrow(b) - w - l)))
    end
    CSV.write(joinpath(OUT, "cpsat_summary.csv"), summ)
    return summ
end

# --- Part B: development benchmark -------------------------------------------------------------------------------------
const DEV_INST = ["ft10", "la21", "ta01", "swv12"]
const DEV_ROWS = [("Full model", "benchmark_prev", "gurobi"), ("Random", "benchmark_prev", "random"),
                  ("Window", "benchmark_prev", "window"),
                  ("Policy A v1: age term, top-k", "benchmark_policyA_v1", "PolicyA_ScoreBased"),
                  ("Policy A v2: frequency term, top-k", "benchmark_policyA_v2", "PolicyA_ScoreBased"),
                  ("Policy A v3: frequency term, budget fill*", "benchmark_policyA_v3", "PolicyA_ScoreBased"),
                  ("Policy B v1: CB/M/J/TW round robin, k ops", "benchmark_policyB", "PolicyB_StructureBased"),
                  ("Policy B v1 fill: budget fill", "benchmark_policyB_fill", "PolicyB_StructureBased_fill"),
                  ("Policy B v2: block borders, weighted rotation*", "benchmark_policyB_v2", "PolicyB_StructureBased_v2"),
                  ("Policy B v3: diverse BB candidates (rejected)", "benchmark_policyB_v3", "PolicyB_StructureBased_v3"),
                  ("Policy C v1: k in operations, fixed restart", "benchmark_policyC_v1", "PolicyC_Dynamic"),
                  ("Policy C v2: free-y target, duplicate skip", "benchmark_policyC_v2", "PolicyC_Dynamic_v2"),
                  ("Policy C v3: epsilon switch, schedule-keyed duplicates*", "benchmark_policyC_v3", "PolicyC_Dynamic_v3")]

function T_dev()
    tab = DataFrame()
    for (lab, f, m) in DEV_ROWS
        r = CSV.read(joinpath(RES_DEV, f, "runs.csv"), DataFrame)
        vals = Float64[]; early = String[]
        for i in DEV_INST
            x = r[(r.instance .== i) .& (r.method .== m), :]
            nrow(x) == 1 || die("T_dev: $(nrow(x)) rows for $i $m in $f")
            x = only(eachrow(x))
            # early end allowed: optimal (full model) or stopped by the policy (C v2 "exhausted"); runtime recorded
            push!(early, x.runtime > 59 ? "" : "$i: $(round(x.runtime, digits = 1)) s")
            push!(vals, (x.incumbent - x.reference) / x.reference)
            c = CSV.read(joinpath(RES_DEV, f, "comparison.csv"), DataFrame)
            abs(only(c[c.instance .== i, Symbol("primal_gap_$m")]) - vals[end]) < 1e-12 || die("T_dev: comparison.csv differs ($f $i $m)")
        end
        push!(tab, merge((version = lab, folder = "results/development/$f", method = m),
                         NamedTuple(Symbol(i) => v for (i, v) in zip(DEV_INST, vals)), (mean = mean(vals),
                         ended_before_60s = join(filter(!isempty, early), "; "))))
    end
    CSV.write(joinpath(OUT, "T_dev.csv"), tab)
    best = Dict(c => minimum(round.(100 .* tab[!, c]; digits = 2)) for c in vcat(Symbol.(DEV_INST), [:mean]))
    cell(v, c) = (s = pct(v, 2); round(100v; digits = 2) == best[c] ? "\\textbf{$s}" : s)
    body = String[]
    for (k, r) in enumerate(eachrow(tab))
        k in (4, 7, 11) && push!(body, "\\addlinespace")
        push!(body, join(vcat([r.version], [cell(r[Symbol(i)], Symbol(i)) for i in DEV_INST], [cell(r.mean, :mean)]), " & ") * " \\\\")
    end
    io = IOBuffer()
    println(io, "% generated by scripts/make_report_figures_v2.jl ($(Date(now()))) — requires \\usepackage{booktabs}")
    println(io, "\\begin{table}[tbp]\n\\centering\n\\small")
    println(io, "\\caption{Development benchmark: primal gap (\\%) after 60\\,s (one run per instance, seed 42) for every developed version of Policy A, Policy B and Policy C and the baselines. Best value per column in bold; * = version used in the final benchmark.}")
    println(io, "\\label{tab:dev}\n\\begin{tabular}{lrrrrr}\n\\toprule")
    println(io, "Version & ft10 & la21 & ta01 & swv12 & Mean \\\\\n\\midrule")
    foreach(b -> println(io, b), body)
    println(io, "\\bottomrule\n\\end{tabular}\n\\end{table}")
    write(joinpath(OUT, "T_dev.tex"), String(take!(io)))
    say("  wrote T_dev.tex/.csv")
    return tab
end


# --- T_dev_pi: primal integral of the development benchmark -----------------------------------------------
const DEV_T = 60.0
"Average ranks (1 = smallest, ties averaged)."
avg_ranks(v) = [1 + count(<(x), v) + (count(==(x), v) - 1) / 2 for x in v]

"""
Primal integral over 0–60 s of the twelve rows of the report's development table (DEV_ROWS without Policy B v1),
same definition as `primal_integral` (large benchmark) with horizon 60 s. Writes only T_dev_pi.csv and T_dev_pi.tex.
"""
function T_dev_pi()
    sel = [r for r in DEV_ROWS if r[2] != "benchmark_policyB"]
    length(sel) == 12 || die("T_dev_pi: $(length(sel)) rows")
    refs = Dict("ft10" => 930, "la21" => 1046, "ta01" => 1231, "swv12" => 3003)
    td = CSV.read(joinpath(OUT, "T_dev.csv"), DataFrame)
    runs = Dict(); missing_traces = String[]
    for (lab, f, m) in sel, i in DEV_INST
        path = joinpath(RES_DEV, f, "traces.csv")
        tr = isfile(path) ? CSV.read(path, DataFrame) : DataFrame(instance = String[], method = String[], time = Float64[], incumbent = Int[])
        tr = tr[(tr.instance .== i) .& (tr.method .== m), :]
        if nrow(tr) == 0 || any(ismissing, tr.time) || any(ismissing, tr.incumbent)
            push!(missing_traces, "$f/$i/$m")
        else
            runs[(lab, i)] = (sort(tr, :time), only(eachrow(filter(r -> r.instance == i && r.method == m, CSV.read(joinpath(RES_DEV, f, "runs.csv"), DataFrame)))))
        end
    end
    isempty(missing_traces) || die("T_dev_pi: no usable trace for $(join(missing_traces, ", "))")
    n = length(sel); P = zeros(n, 4); G = zeros(n, 4); late = String[]
    for (a, (lab, _, _)) in enumerate(sel), (b, i) in enumerate(DEV_INST)
        tr, r = runs[(lab, i)]
        Int(r.reference) == refs[i] || die("T_dev_pi: reference of $i")
        tr.incumbent[1] == r.initial || die("T_dev_pi: $lab $i does not start at the initial solution")
        P[a, b] = primal_integral(tr.time, tr.incumbent, refs[i]; horizon = DEV_T)
        t, z = stepfun(tr.time, tr.incumbent, r.initial)
        G[a, b] = (evalstep(t, z, DEV_T) - refs[i]) / refs[i]
        g = only(td[td.version .== lab, Symbol(i)])
        abs(G[a, b] - g) < 1e-12 || push!(late, "$lab $i: gap at 60 s from trace $(G[a, b]) vs T_dev $g")
    end
    isempty(late) ? say("  final gaps at 60 s from the traces equal T_dev.csv for all 48 runs") : foreach(x -> say("  DEVIATION ", x), late)
    tdg = [only(td[td.version .== lab, Symbol(i)]) for (lab, _, _) in sel, i in DEV_INST]
    meanrank(M) = vec(mean(reduce(hcat, [avg_ranks(M[:, b]) for b in 1:4]); dims = 2))
    rp, rpr, rg = meanrank(P), meanrank(round.(P; digits = 2)), meanrank(tdg)
    cols(pre, M) = [Symbol(pre * i) => M[:, b] for (b, i) in enumerate(DEV_INST)]
    tab = DataFrame(vcat([:version => first.(sel), :folder => ["results/development/$(r[2])" for r in sel], :method => last.(sel)],
                         cols("pi_pct_", P), [:mean_rank_pi => rp, :mean_rank_pi_rounded_2dec => rpr],
                         cols("gap_", tdg), [:mean_rank_gap => rg]))
    CSV.write(joinpath(OUT, "T_dev_pi.csv"), tab)
    fmt(v) = @sprintf("%.2f", v)
    best(v) = minimum(round.(v; digits = 2))
    cell(v, b) = round(v; digits = 2) == b ? "\\textbf{$(fmt(v))}" : fmt(v)
    body = String[]
    for a in 1:n
        a in (4, 7, 10) && push!(body, "\\addlinespace")
        push!(body, join(vcat([sel[a][1]], [cell(P[a, b], best(P[:, b])) for b in 1:4], [cell(rp[a], best(rp))]), " & ") * " \\\\")
    end
    io = IOBuffer()
    println(io, "% generated by scripts/make_report_figures_v2.jl ($(Date(now()))) — requires \\usepackage{booktabs}")
    println(io, "\\begin{table}[tbp]\n\\centering\n\\small")
    println(io, "\\caption{Development benchmark: primal integral (mean primal gap over 0--60\\,s, \\%; one run per instance, seed 42) for the developed versions of Policy A, Policy B and Policy C and the baselines, and mean rank by primal integral over the four instances (twelve rows). Best value per column in bold; * = version used in the final benchmark.}")
    println(io, "\\label{tab:dev_pi}\n\\begin{tabular}{lrrrrr}\n\\toprule")
    println(io, "Version & ft10 & la21 & ta01 & swv12 & Mean rank \\\\\n\\midrule")
    foreach(b -> println(io, b), body)
    println(io, "\\bottomrule\n\\end{tabular}\n\\end{table}")
    write(joinpath(OUT, "T_dev_pi.tex"), String(take!(io)))
    say("  wrote T_dev_pi.tex/.csv")
    return tab
end

"Policy B Version 1 and its fill variant (dev benchmark): per instance × type iterations, improvements, success rate,
share of improvements, and how often the type's own first candidate had fewer than k operations."
function T_dev_policyB_v1_types()
    nj = Dict("ft10" => 10, "la21" => 15, "ta01" => 15, "swv12" => 50)      # jobs = operations per machine
    nm = Dict("ft10" => 10, "la21" => 10, "ta01" => 15, "swv12" => 10)      # machines = operations per job
    cyc = ["CB", "M", "J", "TW"]
    out = DataFrame()
    for (var, f, m) in (("Version 1", "benchmark_policyB", "PolicyB_StructureBased"),
                        ("Version 1 fill", "benchmark_policyB_fill", "PolicyB_StructureBased_fill"))
        lg = CSV.read(joinpath(RES_DEV, f, "policyB_log.csv"), DataFrame)
        lg = lg[(lg.method .== m), :]
        for i in DEV_INST
            x = lg[(lg.instance .== i) .& .!ismissing.(lg.improved), :]      # last call without a solve dropped
            any(x.n_released .< x.k) && die("Policy B $var $i: released set smaller than k")
            totimp = count(x.improved)
            due = [cyc[mod(it - 1, 4) + 1] for it in x.iteration]
            for ty in ("CB", "M", "J", "TW", "fallback")
                y = x[string.(x.type) .== ty, :]
                n = nrow(y); imp = count(y.improved)
                own = ty in ("CB", "M") ? nj[i] : ty == "J" ? nm[i] : typemax(Int)
                push!(out, (variant = var, folder = "results/development/$f", instance = i, type = ty, iterations = n,
                            improving = imp, success_rate = n == 0 ? missing : imp / n,
                            share_of_improvements = totimp == 0 ? missing : imp / totimp,
                            share_of_iterations = n / nrow(x),
                            iterations_due = ty == "fallback" ? missing : count(==(ty), due),
                            due_but_other_type_used = ty == "fallback" ? missing : count(k -> due[k] == ty && string(x.type[k]) != ty, 1:nrow(x)),
                            own_candidate_shorter_than_released = ty == "fallback" ? 0 :
                                ty == "TW" ? count(r -> parse(Int, match(r"window (\d+)", r.candidate)[1]) + r.n_released - 1 > nj[i] * nm[i], eachrow(y)) :
                                count(>(own), y.n_released),
                            completed_by = ty == "CB" ? "block's machine neighbours, then smallest-slack operations (any machine)" :
                                           ty == "M" ? "next-ranked machines" : ty == "J" ? "next-ranked jobs" :
                                           ty == "TW" ? "Version 1: never short; fill: window cut at the end of the start order, padded by smallest slack" :
                                           "is the slack order",
                            released_below_k = count(y.n_released .< y.k)); promote = true)
            end
        end
    end
    CSV.write(joinpath(OUT, "T_dev_policyB_v1_types.csv"), out)
    say("  wrote T_dev_policyB_v1_types.csv")
    return out
end

const B_CYCLE = ["BB", "M", "BB", "TW", "BB", "J"]
function F9()
    data = DataFrame(); lost = DataFrame()
    for (lab, f, m) in (("Policy B v2", "benchmark_policyB_v2", "PolicyB_StructureBased_v2"),
                        ("Policy B v3", "benchmark_policyB_v3", "PolicyB_StructureBased_v3"))
        lg = CSV.read(joinpath(RES_DEV, f, "policyB_log.csv"), DataFrame)
        lg = lg[lg.method .== m, :]
        for i in DEV_INST
            x = lg[lg.instance .== i, :]; n = nrow(x)
            due = [B_CYCLE[mod(it - 1, 6) + 1] for it in x.iteration]
            used = string.(x.type)
            passed = if hasproperty(x, :bb_candidate_index)
                sum(coalesce.(x.bb_candidate_index[used .== "BB"], 0))
            else
                sum(parse(Int, match(r"block (\d+)", c)[1]) - 1 for c in x.candidate[used .== "BB"]; init = 0)
            end
            for ty in ("BB", "M", "J", "TW", "fallback")
                push!(data, (policy = lab, instance = i, type = ty, iterations = count(==(ty), used), share = count(==(ty), used) / n))
            end
            push!(lost, (policy = lab, instance = i, iterations = n, bb_due = count(==("BB"), due), bb_used = count(==("BB"), used),
                         bb_share = count(==("BB"), used) / n,
                         bb_turns_lost = count(k -> due[k] == "BB" && used[k] != "BB", 1:n),
                         bb_candidates_passed_over = passed))
        end
    end
    CSV.write(joinpath(OUT, "F9_policyB_types_dev_tabu.csv"), lost)
    panels = Any[]
    for (pi, lab) in enumerate(("Policy B v2", "Policy B v3"))
        p = plot(; BASE..., yflip = true, xlims = (0, 1), ylims = (0.45, 4.45), yticks = (1:4, pi == 1 ? DEV_INST : fill("", 4)),
                 xticks = PCT_TICKS, xlabel = "share of iterations (%)", legend = false, grid = false, title = lab)
        for (j, i) in enumerate(DEV_INST)
            bbs = only(data[(data.policy .== lab) .& (data.instance .== i) .& (data.type .== "BB"), :share])
            annotate!(p, 0.005, j - 0.24, text(@sprintf("BB %.1f %%", 100bbs), 7, "Helvetica", :left, :bottom))
            x0 = 0.0
            for r in eachrow(data[(data.policy .== lab) .& (data.instance .== i), :])
                r.share > 0 || continue
                rect!(p, x0, x0 + r.share, j - 0.2, j + 0.32, KIND_COLOR[TYPE_KIND[r.type]]; linecolor = :white, lw = 0.8)
                r.share >= 0.07 && annotate!(p, x0 + r.share / 2, j, text(@sprintf("%.0f", 100r.share), 8, "Helvetica",
                                                                       r.type == "J" ? :white : :black))
                x0 += r.share
            end
        end
        push!(panels, p)
    end
    leg = plot(; BASE..., framestyle = :none, grid = false, legend = :top, legend_column = 5, xlims = (0, 1), ylims = (0, 1))
    for (t, lab) in (("BB", "BB"), ("M", "M"), ("TW", "TW"), ("J", "J"), ("fallback", "fallback"))
        plot!(leg, Shape([NaN], [NaN]); fillcolor = KIND_COLOR[TYPE_KIND[t]], linecolor = KIND_COLOR[TYPE_KIND[t]], label = lab)
    end
    pair = plot(panels...; layout = (1, 2), size = (W, cm(5.5)), left_margin = 1mm, bottom_margin = 1mm)
    save(plot(pair, leg; layout = @layout([a; b{0.13h}]), size = (W, cm(6.3))), "F9_policyB_types_dev", data)
    return data, lost
end

# --- Part C: calibration ------------------------------------------------------------------------------------------------
const CAL_INST = ["ta21", "ta41", "ta51", "ta61", "swv12", "ta71"]   # all calibration instances (incl. swv12)
const CAL_T = [0.5, 1.0, 2.0, 5.0, 7.5, 10.0, 15.0]
const T_CAP = 15.0
const CAL_COLOR = Dict("ta21" => colorant"#332288", "ta41" => colorant"#88CCEE", "ta51" => colorant"#44AA99",
                       "ta61" => colorant"#DDCC77", "swv12" => colorant"#AA4499", "ta71" => colorant"#CC6677")
cal_dirs() = filter(p -> isfile(joinpath(p[2], "samples.csv")),
                    [42 => joinpath(RES, "calibration_v1"), 43 => joinpath(CAL2, "seed43"), 44 => joinpath(CAL2, "seed44")])

"Same definitions as `metrics` in scripts/calibrate_subproblems.jl (generator \"all\")."
function cal_metrics(sub, incs, Tl)
    topt = [ismissing(x) ? Inf : x for x in sub.time_opt]
    used = min.(Tl, topt)
    dT = map(eachrow(sub)) do s
        r = incs[(incs.sample .== s.sample) .& (incs.time .<= Tl), :]
        isempty(r) ? 0 : max(0, s.reference_makespan - minimum(r.makespan))
    end
    fi = [ismissing(x) ? Inf : x for x in sub.t_first_imp]
    return (n = nrow(sub), p_opt = mean(topt .<= Tl), p_imp = mean(fi .<= Tl), E_delta = mean(dT), E_used = mean(used),
            rate = mean(dT) / mean(used), median_t_opt = median(topt))
end

function calibration()
    dirs = cal_dirs(); seeds = first.(dirs)
    M = DataFrame()
    for (s, d) in dirs
        smp = CSV.read(joinpath(d, "samples.csv"), DataFrame); inc = CSV.read(joinpath(d, "incumbents.csv"), DataFrame)
        summ = CSV.read(joinpath(d, "summary.csv"), DataFrame)
        for g in groupby(smp, [:instance, :level]), Tl in CAL_T
            g.instance[1] in CAL_INST || continue
            m = cal_metrics(DataFrame(g), inc, Tl)
            push!(M, merge((seed = s, instance = g.instance[1], level = g.level[1], T = Tl), m))
            # cross-check with the script's own summary where T is on its grid
            ref = summ[(summ.instance .== g.instance[1]) .& (summ.level .== g.level[1]) .& (summ.generator .== "all") .& (summ.T .== Tl), :]
            if nrow(ref) == 1
                for c in (:p_opt, :p_imp, :rate)
                    a, b = ref[1, c], m[c]
                    (isnan(a) && isnan(b)) || abs(a - b) < 1e-9 || die("calibration seed $s $(g.instance[1]) $(g.level[1]) T=$Tl: $c $a vs $b")
                end
            end
        end
    end
    CSV.write(joinpath(OUT, "C_calibration_per_seed.csv"), M)
    agg = combine(groupby(M, [:instance, :level, :T]), :seed => length => :n_seeds,
                  [c => (v -> median(clamp.(v, 0, c == :median_t_opt ? T_CAP : Inf))) => Symbol("$(c)_median") for c in (:median_t_opt, :p_imp, :rate)]...,
                  [c => (v -> minimum(clamp.(v, 0, c == :median_t_opt ? T_CAP : Inf))) => Symbol("$(c)_min") for c in (:median_t_opt, :p_imp, :rate)]...,
                  [c => (v -> maximum(clamp.(v, 0, c == :median_t_opt ? T_CAP : Inf))) => Symbol("$(c)_max") for c in (:median_t_opt, :p_imp, :rate)]...)
    sort!(agg, [:instance, :T, :level])
    rng_lines!(p, ytop; lab = true) = begin
        vline!(p, [250, 4000]; color = :black, ls = :dash, lw = 0.8, label = "")
        lab && annotate!(p, 270, ytop, text("250", 8, "Helvetica", :left, :top))
        lab && annotate!(p, 3700, ytop, text("4000", 8, "Helvetica", :right, :top))
    end
    xt = ([250, 500, 1000, 2000, 4000, 8000], ["250", "500", "1000", "2000", "4000", "8000"])
    # C1 time to optimality
    tt = agg[agg.T .== T_CAP, :]
    p = plot(; BASE..., size = (W, cm(8)), xscale = :log10, yscale = :log10, xticks = xt, xlims = (200, 10000), ylims = (0.005, 25),
             yticks = ([0.01, 0.1, 1, 7.5, 15], ["0.01", "0.1", "1", "7.5", "15"]), xlabel = "free y (log scale)",
             ylabel = "median time to optimality (s)", legend = :outerright, left_margin = 2mm)
    hline!(p, [7.5]; color = :black, ls = :dash, lw = 0.8, label = "7.5 s sub-problem limit")
    hline!(p, [T_CAP]; color = :grey50, ls = :dot, lw = 0.8, label = "15 s cap (censored)")
    vline!(p, [250, 4000]; color = :black, ls = :dashdot, lw = 0.8, label = "benchmark range 250-4000")
    for i in CAL_INST
        d = tt[tt.instance .== i, :]; isempty(d) && continue
        lo = clamp.(d.median_t_opt_min, 0.005, T_CAP); hi = clamp.(d.median_t_opt_max, 0.005, T_CAP); md = clamp.(d.median_t_opt_median, 0.005, T_CAP)
        length(seeds) > 1 && plot!(p, d.level, lo; fillrange = hi, fillalpha = 0.18, fillcolor = CAL_COLOR[i], lw = 0, label = "")
        plot!(p, d.level, md; color = CAL_COLOR[i], lw = 1.6, marker = :circle, ms = 3, msw = 0, label = i)
    end
    save(p, "C1_calibration_time_to_opt", tt[:, [:instance, :level, :n_seeds, :median_t_opt_median, :median_t_opt_min, :median_t_opt_max]])
    # C2 / C3: one panel per instance, one line per T; T = 7.5 s dashed with the seed band
    tgrey = Dict(0.5 => colorant"#DADADA", 1.0 => colorant"#BDBDBD", 2.0 => colorant"#969696", 5.0 => colorant"#737373",
                 10.0 => colorant"#525252", 15.0 => colorant"#252525")
    for (col, base, ylab) in ((:p_imp, "C2_calibration_p_improve", "share improving (%)"),
                              (:rate, "C3_calibration_rate", "makespan reduction per s"))
        panels = Any[]
        ymax = maximum(agg[!, Symbol("$(col)_max")])
        for (k, i) in enumerate(CAL_INST)
            q = plot(; BASE..., xscale = :log10, xticks = ([250, 1000, 4000], ["250", "1000", "4000"]), xlims = (200, 10000),
                     title = i, legend = false, ylabel = k in (1, 5) ? ylab : "", xlabel = k >= 5 ? "free y" : "",
                     ylims = (0, 1.08ymax), yticks = col == :p_imp ? PCT_TICKS : :auto)
            vline!(q, [250, 4000]; color = :black, ls = :dashdot, lw = 0.7, label = "")
            col == :rate && plot!(q; ylims = (0, 1.08 * maximum(agg[agg.instance .== i, Symbol("$(col)_max")]) + 1e-9), yticks = :auto)
            for Tl in [0.5, 1.0, 2.0, 5.0, 10.0, 15.0, 7.5]          # T = 7.5 s drawn last (on top)
                d = agg[(agg.instance .== i) .& (agg.T .== Tl), :]; isempty(d) && continue
                if Tl == 7.5
                    length(seeds) > 1 && plot!(q, d.level, d[!, Symbol("$(col)_min")]; fillrange = d[!, Symbol("$(col)_max")],
                                               fillalpha = 0.25, fillcolor = colorant"#CC6677", lw = 0, label = "")
                    plot!(q, d.level, d[!, Symbol("$(col)_median")]; color = colorant"#CC6677", ls = :dash, lw = 2, label = "")
                else
                    plot!(q, d.level, d[!, Symbol("$(col)_median")]; color = tgrey[Tl], lw = 1, label = "")
                end
            end
            push!(panels, q)
        end
        lg = plot(; BASE..., framestyle = :none, grid = false, legend = :left, xlims = (0, 1), ylims = (0, 1), legendfontsize = 8)
        for Tl in (0.5, 1.0, 2.0, 5.0, 10.0, 15.0)
            plot!(lg, [NaN], [NaN]; color = tgrey[Tl], lw = 1, label = "T = $(Tl) s")
        end
        plot!(lg, [NaN], [NaN]; color = colorant"#CC6677", ls = :dash, lw = 2, label = "T = 7.5 s" * (length(seeds) > 1 ? " (band: seeds)" : ""))
        plot!(lg, [NaN], [NaN]; color = :black, ls = :dashdot, lw = 0.7, label = "250 / 4000 free y")
        fig = plot(panels..., lg, plot(; framestyle = :none, grid = false); layout = (2, 4), size = (W, cm(10)), left_margin = 1mm, bottom_margin = 1mm)
        save(fig, base, agg[:, vcat([:instance, :level, :T, :n_seeds], [Symbol("$(col)_$s") for s in ("median", "min", "max")])])
    end
    return seeds, agg
end

function write_refs()
    old = Dict{String,Int}()
    for i in INSTANCES; old[i] = reference(folder(BENCH_OF[i], 42), i); end
    df = DataFrame(instance = INSTANCES, old_value = [old[i] for i in INSTANCES], new_value = [NEWREF[i][1] for i in INSTANCES],
                   changed = [old[i] != NEWREF[i][1] for i in INSTANCES], lower_bound = [NEWREF[i][2] for i in INSTANCES],
                   proven_optimal = [NEWREF[i][3] ? "yes" : "no" for i in INSTANCES],
                   source = ["optimizizer.com/$(NEWREF[i][4]) (UB [$(NEWREF[i][5])]" * (isempty(LB_CITE[i]) ? "; LB no citation key on the page" : ", LB [$(LB_CITE[i])]") * "; page last update 2026-11-08)" for i in INSTANCES],
                   access_date = fill(REF_ACCESS, length(INSTANCES)))
    CSV.write(joinpath(OUT, "reference_values_v2.csv"), df)
    say("  reference changes: ", join(["$(r.instance) $(r.old_value)→$(r.new_value)" for r in eachrow(df) if r.changed], ", "))
    return df
end

tex(s) = replace(s, "%" => "\\%", "×" => "\$\\times\$")
function write_table(base, caption, label, header, body; align)
    io = IOBuffer()
    println(io, "% generated by scripts/make_report_figures_v2.jl ($(Date(now()))) — requires \\usepackage{booktabs}")
    println(io, "\\begin{table}[tbp]\n\\centering\n\\small\n\\caption{$caption}\n\\label{$label}")
    println(io, "\\begin{tabular}{$align}\n\\toprule"); foreach(h -> println(io, h), header); println(io, "\\midrule")
    foreach(b -> println(io, b), body); println(io, "\\bottomrule\n\\end{tabular}\n\\end{table}")
    write(joinpath(OUT, base * ".tex"), String(take!(io)))
end
function sign_test(w, l)
    n = w + l; n == 0 && return 1.0
    return Float64(min(1.0, 2 * sum(binomial(big(n), j) for j in 0:min(w, l)) / big(2)^n))
end
const T1_ORDER = ["random", "PolicyA_ScoreBased_fill", "PolicyB_StructureBased_v2", "PolicyC_Dynamic_v3", "gurobi"]
function tables(rows, med)
    r5 = rows[in.(rows.method, Ref(OUR5)), :]
    rank_min = Dict((r.instance, r.seed, r.method) => 1 + count(<(r.incumbent), r5[(r5.instance .== r.instance) .& (r5.seed .== r.seed), :incumbent]) for r in eachrow(r5))
    t1 = DataFrame()
    for m in T1_ORDER
        x = r5[r5.method .== m, :]
        w = l = t = 0
        for r in eachrow(x)
            zr = rget(rows, r.instance, r.seed, "random", :incumbent)
            r.incumbent < zr ? (w += 1) : r.incumbent > zr ? (l += 1) : (t += 1)
        end
        push!(t1, (method = NAME[m], n_runs = nrow(x), mean_gap = mean(x.gap), median_gap = median(x.gap),
                   mean_primal_integral = mean(x.pint), mean_rank = mean(x.rank_avg),
                   best_of_five = count(r -> rank_min[(r.instance, r.seed, m)] == 1, eachrow(x)),
                   wins_vs_random = m == "random" ? missing : w, losses_vs_random = m == "random" ? missing : l,
                   ties_vs_random = m == "random" ? missing : t); promote = true)
    end
    CSV.write(joinpath(OUT, "T1_overall.csv"), t1)
    write_table("T1_overall", "Overall results of Random, Policy A, Policy B, Policy C and the full model over the 36 runs per method (12 instances \$\\times\$ 3 seeds; reference values: best known upper bounds from optimizizer.com, accessed $REF_ACCESS). Gaps and primal integral in \\%; rank among the five methods (1 = best, ties averaged); best = runs in which the method is best of the five (ties count for all tied methods); W/L/T = runs with a strictly smaller / larger / equal final makespan than Random on the same instance and seed.",
        "tab:overall", ["Method & Mean gap & Median gap & Mean primal integral & Mean rank & Best & W/L/T vs.\\ Random \\\\"],
        [join([r.method, pct(r.mean_gap, 1), pct(r.median_gap, 1), @sprintf("%.1f", r.mean_primal_integral), @sprintf("%.2f", r.mean_rank),
               string(r.best_of_five), r.method == "Random" ? "--" : "$(r.wins_vs_random)/$(r.losses_vs_random)/$(r.ties_vs_random)"], " & ") * " \\\\"
         for r in eachrow(t1)]; align = "lrrrrrc")
    st = DataFrame()
    for (a, b) in (("PolicyB_StructureBased_v2", "random"), ("PolicyC_Dynamic_v3", "random"), ("PolicyA_ScoreBased_fill", "random"),
                   ("PolicyB_StructureBased_v2", "PolicyC_Dynamic_v3"))
        za = [rget(rows, i, s, a, :incumbent) for i in INSTANCES for s in SEEDS]; zb = [rget(rows, i, s, b, :incumbent) for i in INSTANCES for s in SEEDS]
        ma = [mget(med, i, a, :median_makespan) for i in INSTANCES]; mb = [mget(med, i, b, :median_makespan) for i in INSTANCES]
        for (lvl, xa, xb) in (("per run", za, zb), ("per instance median", ma, mb))
            w = count(xa .< xb); l = count(xa .> xb)
            push!(st, (comparison = "$(NAME[a]) vs. $(NAME[b])", level = lvl, n = length(xa), wins = w, losses = l,
                       ties = length(xa) - w - l, p_two_sided = sign_test(w, l)))
        end
    end
    CSV.write(joinpath(OUT, "T1_sign_tests.csv"), st)
    ms = T1_ORDER
    t2 = DataFrame()
    for i in INSTANCES
        push!(t2, merge((instance = i, group = GROUP_OF[i], size = SIZE[i], reference = NEWREF[i][1]),
                        NamedTuple(Symbol(NAME[m]) => mget(med, i, m, :median_gap) for m in ms)))
    end
    CSV.write(joinpath(OUT, "T2_per_instance.csv"), t2)
    body = String[]
    for (gi, (g, is)) in enumerate(GROUPS)
        gi > 1 && push!(body, "\\addlinespace")
        for i in is
            gs = [mget(med, i, m, :median_gap) for m in ms]; b = round(100minimum(gs); digits = 2)
            push!(body, join(vcat([i, tex(SIZE[i]), string(NEWREF[i][1])],
                                  [round(100x; digits = 2) == b ? "\\textbf{$(pct(x, 2))}" : pct(x, 2) for x in gs]), " & ") * " \\\\")
        end
    end
    write_table("T2_per_instance", "Median primal gap (\\%) over the three seeds per instance for Random, Policy A, Policy B, Policy C and the full model. Ref. = best known upper bound on optimizizer.com (accessed $REF_ACCESS). Best of the five methods in bold.",
        "tab:per_instance", ["Instance & Size & Ref. & " * join([NAME[m] for m in ms], " & ") * " \\\\"], body; align = "llrrrrrr")
    say("  wrote T1_overall, T1_sign_tests, T2_per_instance")
    return t1, st, t2
end

# --- main ------------------------------------------------------------------------------------------------------------------
function main()
    mkpath(OUT)
    say("stall check:"); stall_checks()
    say("reference values v2:"); write_refs()
    say("loading the final benchmark (252 runs)")
    rows, traces, types = load_all()
    nrow(rows) == 252 || die("expected 252 runs")
    med = per_instance(rows); crosscheck(rows, med)
    CSV.write(joinpath(OUT, "runs_used.csv"), rows)
    say("tables:"); t1, st, t2 = tables(rows, med)
    say("Part A:")
    F1(rows, med)
    f1c = F1c(rows)
    S = Dict(m => anytime_stats(rows, traces, m) for m in ALL7)
    F2(S); F2_variants(S); F3(rows)
    anytime_examples(rows, traces, med, OUR5, "F4_anytime_examples")
    anytime_examples(rows, traces, med, POL3, "F4b_anytime_examples_policies")
    f5, f5p, f5no = F5(types); F6(rows); f7, f7o = F7(rows)
    say("Part D:"); summ = F8(rows, S)
    say("Part B:"); td = T_dev(); f9, f9l = F9(); tb1 = T_dev_policyB_v1_types(); T_dev_pi()
    say("Part C:"); seeds, agg = calibration()
    say("\nT1:"); show(stdout, t1; allcols = true); say("\nsign tests:"); show(stdout, st; allcols = true)
    say("\nF5 (mean over runs):"); show(stdout, f5; allcols = true); say("\nruns without improvement: ", f5no)
    say("\nF5 pooled:"); show(stdout, f5p; allcols = true)
    say("\nF7 overall:"); show(stdout, f7o; allcols = true)
    say("\nCP-SAT summary:"); show(stdout, summ; allcols = true)
    say("\nT_dev:"); show(stdout, td[:, Not(:folder)]; allcols = true)
    say("\nF9:"); show(stdout, f9l; allcols = true)
    say("\nPolicy B V1 types:"); show(stdout, tb1[:, Not([:folder, :completed_by])]; allrows = true, allcols = true)
    say("\nF1c:"); show(stdout, f1c; allcols = true); say()
    say("\ncalibration seeds: ", seeds)
    write(joinpath(OUT, "STATUS.txt"), "DONE — $(now()): scripts/make_report_figures_v2.jl\n")
end

"--dev-pi" in ARGS ? T_dev_pi() : main()      # --dev-pi: only T_dev_pi.csv/.tex (needs T_dev.csv), nothing else is written
