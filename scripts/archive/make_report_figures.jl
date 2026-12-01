#!/usr/bin/env julia
# =============================================================================
# make_report_figures.jl — report-ready figures (F1–F7) and tables (T1–T7) from the completed large
# benchmark (12 evaluation instances × seeds 42/43/44) → results/report_figures_v1/
#
#   julia --project=. scripts/make_report_figures.jl
#
# Reads only (never writes into) results/benchmark_large_{v1,v2,v3}{,_seed43,_seed44},
# results/benchmark_large_cpsat_v1 and results/benchmark_large_combined_13x3. Every run is read from its own
# run folder runs/<instance>__<method>/ (repaired runs only; runs_invalidated/ is never read).
# Before anything is computed, scripts/stall_check.py is applied to every input folder (scan files go to
# results/report_figures_v1/stall_checks/); the script aborts if any run that is used is flagged.
# Final makespans, primal integrals, ranks and median seeds are cross-checked against combined_13x3.
# swv12 (development instance) is excluded everywhere. CP-SAT appears only in F7 and T3 (and the appendix
# makespan table T4, which lists all seven methods as specified).
# =============================================================================
using CSV, DataFrames, Plots, Statistics, Printf, Dates
using Plots.PlotMeasures: mm
gr()

const ROOT = dirname(dirname(@__DIR__))
const RES = joinpath(ROOT, "results")
const OUT = joinpath(RES, "archive", "report_figures_v1")
const PY = joinpath(ROOT, ".venv-cpsat", "bin", "python")
const T = 1200.0
const SEEDS = [42, 43, 44]

const GROUPS = ["20×20" => ["ta21", "yn1"], "30 jobs" => ["ta31", "ta41", "ta42"], "50 jobs" => ["ta51", "ta61", "ta62"],
                "SWV" => ["swv11", "swv13"], "100×20" => ["ta71", "ta72"]]
const INSTANCES = reduce(vcat, last.(GROUPS))
const GROUP_OF = Dict(i => g for (g, is) in GROUPS for i in is)
const SIZE = Dict("ta21" => "20×20", "yn1" => "20×20", "ta31" => "30×15", "ta41" => "30×20", "ta42" => "30×20",
                  "ta51" => "50×15", "ta61" => "50×20", "ta62" => "50×20", "swv11" => "50×10", "swv13" => "50×10",
                  "ta71" => "100×20", "ta72" => "100×20")
const EXCLUDED = ["swv12"]

const OUR5 = ["gurobi", "random", "PolicyA_ScoreBased_fill", "PolicyB_StructureBased_v2", "PolicyC_Dynamic_v3"]
const CPSAT = ["CPSAT_1w", "CPSAT_8w"]
const ALL7 = vcat(OUR5, CPSAT)
const FAO4 = OUR5[2:5]
const NAME = Dict("gurobi" => "Full model", "random" => "Random", "PolicyA_ScoreBased_fill" => "A",
                  "PolicyB_StructureBased_v2" => "B", "PolicyC_Dynamic_v3" => "C",
                  "CPSAT_1w" => "CP-SAT 1 worker", "CPSAT_8w" => "CP-SAT 8 workers")
const SHORT = merge(NAME, Dict("CPSAT_1w" => "CP-SAT 1w", "CPSAT_8w" => "CP-SAT 8w"))
# fixed colours (Okabe–Ito for A/B/C; CP-SAT: two muted colours, F7 only)
const COLOR = Dict("gurobi" => colorant"#8C8C8C", "random" => colorant"#000000",
                   "PolicyA_ScoreBased_fill" => colorant"#E69F00", "PolicyB_StructureBased_v2" => colorant"#0072B2",
                   "PolicyC_Dynamic_v3" => colorant"#009E73", "CPSAT_1w" => colorant"#CC79A7", "CPSAT_8w" => colorant"#999933")
const LS = Dict(m => (m == "random" ? :dash : :solid) for m in ALL7)
const MARKER = Dict("gurobi" => :rect, "random" => :circle, "PolicyA_ScoreBased_fill" => :utriangle,
                    "PolicyB_StructureBased_v2" => :circle, "PolicyC_Dynamic_v3" => :diamond,
                    "CPSAT_1w" => :dtriangle, "CPSAT_8w" => :hexagon)
const TYPES = Dict("PolicyB_StructureBased_v2" => ["BB", "M", "J", "TW"], "PolicyC_Dynamic_v3" => ["CB", "TW", "MA"])
const TYPE_COLOR = Dict("BB" => colorant"#4477AA", "M" => colorant"#66CCEE", "J" => colorant"#228833",
                        "TW" => colorant"#CCBB44", "CB" => colorant"#EE6677", "MA" => colorant"#AA3377")

# input folders: (instance group, seed) → folder; v1 seed-42 CP-SAT runs live in benchmark_large_cpsat_v1
const BENCH = Dict("v1" => ["ta41", "ta61", "swv12", "ta71"], "v2" => ["swv11", "ta31", "ta51", "ta72"],
                   "v3" => ["ta21", "yn1", "ta42", "ta62", "swv13"])
const BENCH_OF = Dict(i => b for (b, is) in BENCH for i in is)
folder(b, s) = s == 42 ? "benchmark_large_$b" : "benchmark_large_$(b)_seed$s"
source(inst, s, m) = (BENCH_OF[inst] == "v1" && s == 42 && m in CPSAT) ? "benchmark_large_cpsat_v1" : folder(BENCH_OF[inst], s)
const INPUTS = vcat([folder(b, s) for b in ("v1", "v2", "v3") for s in SEEDS], ["benchmark_large_cpsat_v1"])

die(msg) = (println(stderr, "\nABORTED: ", msg); exit(1))
say(x...) = (println(x...); flush(stdout))
pct(x, d) = x === missing ? "--" : @sprintf("%.*f", d, 100x)

# --- stall check on every input --------------------------------------------------------------------------
function stall_checks()
    sdir = joinpath(OUT, "stall_checks"); mkpath(sdir)
    used = Set("$(i)__$(m)" for i in INSTANCES for m in ALL7)
    lines = String[]
    for f in INPUTS
        scan = joinpath(sdir, f)
        target = joinpath(RES, f)
        tmp = nothing
        if f == "benchmark_large_cpsat_v1"
            # No runs/ folder: one temporary run folder per runs.csv row. Its `started` column is UTC
            # (benchmark_cpsat.jl: unix2datetime(mtime − runtime)), while pmset logs local time, so it is dropped
            # and the raw meta file is copied with its mtime: stall_check.py then derives the start itself
            # (local mtime − runtime), exactly as for every other CP-SAT run folder.
            tmp = mktempdir()
            target = joinpath(tmp, f)
            for r in eachrow(CSV.read(joinpath(RES, f, "runs.csv"), DataFrame))
                d = joinpath(target, "runs", "$(r.instance)__$(r.method)"); mkpath(d)
                CSV.write(joinpath(d, "run.csv"), select(DataFrame(r), Not(:started)))
                cp(joinpath(RES, f, "raw", "$(r.instance)_$(r.method)_meta.csv"), joinpath(d, "cpsat_meta.csv"))
                run(`touch -r $(joinpath(RES, f, "raw", "$(r.instance)_$(r.method)_meta.csv")) $(joinpath(d, "cpsat_meta.csv"))`)
                touch(joinpath(d, "DONE"))
            end
        end
        out = IOBuffer()
        proc = run(pipeline(ignorestatus(`$PY $(joinpath(ROOT, "scripts", "stall_check.py")) $target --scan-dir=$scan`); stdout = out, stderr = out))
        txt = String(take!(out))
        tmp === nothing || rm(tmp; recursive = true)
        proc.exitcode in (0, 2) || die("stall check failed on $f:\n$txt")
        m = match(r"STALLED_RUNS=(.*)$", strip(txt))
        flagged = m === nothing ? die("stall check output not understood for $f:\n$txt") : filter(!isempty, split(m[1], ","))
        bad = filter(in(used), flagged)
        isempty(bad) || die("stall check flags run(s) used in the report in results/$f: $(join(bad, ", ")) — see $scan")
        n = match(r"(\d+) runs scanned", txt)
        push!(lines, "$f: $(n === nothing ? "?" : n[1]) runs scanned, $(length(flagged)) flagged" *
                     (isempty(flagged) ? "" : " (not used: $(join(flagged, ", ")))"))
    end
    write(joinpath(sdir, "summary.txt"), "stall check ($(now())), scripts/stall_check.py with --scan-dir (no writes into the inputs)\n" *
          join(lines, "\n") * "\n")
    foreach(l -> say("  ", l), lines)
end

# --- loading -----------------------------------------------------------------------------------------------------
"Incumbent step function as sorted (times, running-min incumbents), starting with the initial makespan at t = 0."
function stepfun(times, incs, initial)
    o = sortperm(times)
    t = vcat(0.0, Float64.(times[o])); z = vcat(Float64(initial), Float64.(incs[o]))
    return t, accumulate(min, z)
end
evalstep(t, z, x) = z[searchsortedlast(t, x)]

"Same formula as scripts/benchmark_large_seeds.jl: step-function mean gap (%) over [0, T] (from the first trace point)."
function primal_integral(times, incs, ref)
    area, t_prev, g_prev = 0.0, 0.0, 100 * (incs[1] - ref) / ref
    for (t, z) in zip(times, incs)
        t = min(t, T); area += g_prev * (t - t_prev); t_prev, g_prev = t, 100 * (z - ref) / ref
    end
    return (area + g_prev * (T - t_prev)) / T
end

refs_cache = Dict{String,DataFrame}()
reference(f, inst) = (df = get!(() -> CSV.read(joinpath(RES, f == "benchmark_large_cpsat_v1" ? "benchmark_large_v1" : f,
                                                        "reference_values.csv"), DataFrame), refs_cache, f);
                      Int(only(df[df.instance .== inst, :reference])))
cpsat_v1_runs = nothing; cpsat_v1_traces = nothing

function load_run(inst, s, m)
    f = source(inst, s, m)
    ref = reference(f, inst)
    its = nothing; plog = nothing
    if f == "benchmark_large_cpsat_v1"
        global cpsat_v1_runs, cpsat_v1_traces
        cpsat_v1_runs === nothing && (cpsat_v1_runs = CSV.read(joinpath(RES, f, "runs.csv"), DataFrame);
                                      cpsat_v1_traces = CSV.read(joinpath(RES, f, "traces.csv"), DataFrame))
        run = only(eachrow(cpsat_v1_runs[(cpsat_v1_runs.instance .== inst) .& (cpsat_v1_runs.method .== m), :]))
        tr = cpsat_v1_traces[(cpsat_v1_traces.instance .== inst) .& (cpsat_v1_traces.method .== m), :]
        dir = joinpath(RES, f, "raw")
    else
        dir = joinpath(RES, f, "runs", "$(inst)__$(m)")
        (isfile(joinpath(dir, "DONE")) || isfile(joinpath(dir, "done"))) || die("no complete run folder $dir")
        run = only(eachrow(CSV.read(joinpath(dir, "run.csv"), DataFrame)))
        tr = CSV.read(joinpath(dir, "trace.csv"), DataFrame)
        isfile(joinpath(dir, "iterations.csv")) && (its = CSV.read(joinpath(dir, "iterations.csv"), DataFrame))
        isfile(joinpath(dir, "policy_log.csv")) && (plog = CSV.read(joinpath(dir, "policy_log.csv"), DataFrame))
    end
    hasproperty(run, :seed) && !ismissing(run.seed) && Int(run.seed) != s && die("seed mismatch in $dir")
    tr = tr[.!ismissing.(tr.incumbent), :]
    t, z = stepfun(tr.time, tr.incumbent, run.initial)
    inc = Int(run.incumbent)
    z[end] == inc || die("final trace incumbent $(z[end]) ≠ run incumbent $inc ($inst $s $m)")
    trs = sort(tr, :time)
    row = (instance = inst, seed = s, method = m, folder = f, reference = ref, initial = Int(run.initial), incumbent = inc,
           gap = (inc - ref) / ref, pint = primal_integral(trs.time, trs.incumbent, ref),
           runtime = Float64(run.runtime),
           bound = hasproperty(run, :bound) && !ismissing(run.bound) ? Float64(run.bound) : missing,
           t_last = hasproperty(run, :time_last_improvement) && !ismissing(run.time_last_improvement) ? Float64(run.time_last_improvement) : missing,
           status = string(run.status),
           calls = missing, share_tl = missing)
    if its !== nothing
        d = its[its.sub_status .!= "SKIPPED_DUPLICATE", :]
        row = merge(row, (calls = nrow(d), share_tl = count(==("TIME_LIMIT"), d.sub_status) / nrow(d)))
    end
    types = DataFrame()
    if plog !== nothing
        hasproperty(plog, :skipped) && (plog = plog[.!coalesce.(plog.skipped, false), :])   # C v3: skipped = no solve
        for ty in unique(string.(plog.type))
            sel = string.(plog.type) .== ty
            push!(types, (instance = inst, seed = s, method = m, type = ty, iterations = count(sel),
                          improving = count(coalesce.(plog.improved[sel], false))))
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
    # ranks among the five non-CP-SAT methods per instance × seed: averaged ties and "better rank" ties
    rows.rank_avg = fill(NaN, nrow(rows)); rows.rank_min = zeros(Int, nrow(rows))
    for g in groupby(view(rows, in.(rows.method, Ref(OUR5)), :), [:instance, :seed])
        for r in eachrow(g)
            r.rank_avg = 1 + count(<(r.incumbent), g.incumbent) + (count(==(r.incumbent), g.incumbent) - 1) / 2
            r.rank_min = 1 + count(<(r.incumbent), g.incumbent)
        end
    end
    return rows, traces, types
end

"Cross-check against results/benchmark_large_combined_13x3 (incumbents, primal integrals, ranks, median seeds)."
function crosscheck(rows, med)
    c = CSV.read(joinpath(RES, "benchmark_large_combined_13x3", "comparison_all.csv"), DataFrame)
    c.flag = coalesce.(string.(c.flag), "")
    pi = CSV.read(joinpath(RES, "benchmark_large_combined_13x3", "per_instance.csv"), DataFrame)
    maxd = 0.0
    for r in eachrow(rows)
        x = c[(c.instance .== r.instance) .& (c.seed .== r.seed) .& (c.method .== r.method), :]
        nrow(x) == 1 || die("combined_13x3 has $(nrow(x)) rows for $(r.instance) $(r.seed) $(r.method)")
        x = only(eachrow(x))
        isempty(x.flag) || die("combined_13x3 flags $(r.instance) $(r.seed) $(r.method): $(x.flag)")
        x.source == r.folder || die("source folder differs for $(r.instance) $(r.seed) $(r.method): $(x.source) vs $(r.folder)")
        Int(x.incumbent) == r.incumbent || die("incumbent differs from combined_13x3: $(r.instance) $(r.seed) $(r.method)")
        abs(x.primal_gap - r.gap) < 1e-12 || die("gap differs from combined_13x3: $(r.instance) $(r.seed) $(r.method)")
        maxd = max(maxd, abs(x.primal_integral - r.pint))
        r.method in OUR5 && (abs(x.rank_our5 - r.rank_avg) < 1e-9 || die("rank differs: $(r.instance) $(r.seed) $(r.method)"))
    end
    maxd < 1e-6 || die("primal integral differs from combined_13x3 by up to $maxd")
    for r in eachrow(med)
        y = pi[(pi.instance .== r.instance) .& (pi.method .== r.method), :]
        Int(only(y.median_seed)) == r.median_seed || die("median seed differs: $(r.instance) $(r.method)")
    end
    say("  cross-check vs combined_13x3: $(nrow(rows)) runs, incumbents/gaps/ranks/median seeds identical, " *
        "max |Δ primal integral| = $(@sprintf("%.1e", maxd))")
end

"Per instance × method over the three seeds: medians and median-seed run (ties → lower primal integral)."
function per_instance(rows)
    med = DataFrame()
    for g in groupby(rows, [:instance, :method])
        nrow(g) == 3 || die("$(g.instance[1]) $(g.method[1]): $(nrow(g)) seeds")
        mz = median(g.incumbent)
        c = g[g.incumbent .== mz, :]
        push!(med, (instance = g.instance[1], method = g.method[1], median_makespan = mz, median_gap = median(g.gap),
                    min_gap = minimum(g.gap), max_gap = maximum(g.gap), median_pint = median(g.pint),
                    median_seed = c.seed[argmin(c.pint)]))
    end
    return med
end
mget(med, i, m, col) = only(med[(med.instance .== i) .& (med.method .== m), col])
rget(rows, i, s, m, col) = only(rows[(rows.instance .== i) .& (rows.seed .== s) .& (rows.method .== m), col])

# --- plotting helpers ------------------------------------------------------------------------------------------------------
const W = 591                     # 15 cm at 100 px/in (Plots' PNG convention); PDF is written at 0.72 scale → 15 cm in pt
cm(x) = round(Int, x / 2.54 * 100)
const BASE = (fontfamily = "Helvetica", guidefontsize = 9, tickfontsize = 9, legendfontsize = 9, titlefontsize = 9,
              framestyle = :axes, grid = true, gridalpha = 0.18, gridlinewidth = 0.5, gridstyle = :solid,
              foreground_color_legend = nothing, background_color_legend = nothing, titlelocation = :left)

"PNG at 300 dpi (W px at 100 dpi = 15 cm) and a PDF of the same physical size (pt): fonts 9 pt in both."
function save(p, base, data::DataFrame)
    savefig(plot(p; dpi = 300), joinpath(OUT, base * ".png"))
    w, h = p.attr[:size]
    savefig(plot(p; size = (0.72w, 0.72h), thickness_scaling = 0.72), joinpath(OUT, base * ".pdf"))
    CSV.write(joinpath(OUT, base * ".csv"), data)
    say("  wrote $base.pdf/.png/.csv")
end

"Legend-only panel (shared legends below a figure)."
function legend_panel(methods; ncol = length(methods), kind = :line)
    q = plot(; BASE..., framestyle = :none, grid = false, legend = :top, legend_column = ncol, xlims = (0, 1), ylims = (0, 1))
    for m in methods
        if kind == :line
            plot!(q, [NaN], [NaN]; color = COLOR[m], ls = LS[m], lw = 1.5, label = NAME[m])
        else
            scatter!(q, [NaN], [NaN]; color = COLOR[m], marker = MARKER[m], ms = 4, msw = 0, label = NAME[m])
        end
    end
    return q
end

rect!(p, x0, x1, y0, y1, c; kw...) = plot!(p, Shape([x0, x1, x1, x0], [y0, y0, y1, y1]); fillcolor = c, linecolor = :white,
                                           lw = 0.6, label = "", kw...)

"Row layout for instance dot plots: heading row per group, then its instances (y increases downwards via yflip)."
function rows_layout()
    y = 0.0; ypos = Dict{String,Float64}(); heads = Tuple{String,Float64}[]
    for (g, is) in GROUPS
        y += 1; push!(heads, (g, y))
        for i in is; y += 1; ypos[i] = y; end
        y += 0.3
    end
    return ypos, heads, y
end

# --- figures -----------------------------------------------------------------------------------------------------------------
function F1(rows)
    r5 = rows[in.(rows.method, Ref(OUR5)), :]
    data = DataFrame()
    for m in OUR5
        x = r5[r5.method .== m, :]
        push!(data, merge((method = NAME[m], n_runs = nrow(x)), NamedTuple(Symbol("share_rank$k") => count(==(k), x.rank_min) / nrow(x) for k in 1:5),
                          (mean_rank = mean(x.rank_avg),)))
    end
    shades = [colorant"#08306B", colorant"#2171B5", colorant"#6BAED6", colorant"#BDD7E7", colorant"#EFF3FF"]
    p = plot(; BASE..., size = (W, cm(5.2)), yflip = true, xlims = (0, 1.13), ylims = (-0.05, 5.6), grid = false,
             yticks = (1:5, [NAME[m] for m in OUR5]), xticks = (0:0.2:1, ["0", "20", "40", "60", "80", "100"]),
             xlabel = "share of the 36 runs (%)", legend = :outertop, legend_column = 5, left_margin = 2mm)
    for k in 1:5
        plot!(p, Shape([0], [0]); fillcolor = shades[k], linecolor = :grey60, lw = 0.4, label = ("1st", "2nd", "3rd", "4th", "5th")[k])
    end
    for (j, m) in enumerate(OUR5)
        x0 = 0.0
        for k in 1:5
            w = data[j, Symbol("share_rank$k")]
            w > 0 && rect!(p, x0, x0 + w, j - 0.34, j + 0.34, shades[k])
            x0 += w
        end
        annotate!(p, 1.015, j, text(@sprintf("%.2f", data.mean_rank[j]), 9, "Helvetica", :left))
    end
    annotate!(p, 1.015, 0.2, text("mean rank", 9, "Helvetica", :left))
    save(p, "F1_rank_distribution", data)
    return data
end

const TGRID = 10 .^ range(0, log10(T); length = 200)
gapclosed(rows, traces, i, s, m) = let (t, z) = traces[(i, s, m)], z0 = rget(rows, i, s, m, :initial), ref = rget(rows, i, s, m, :reference)
    [clamp((z0 - evalstep(t, z, x)) / (z0 - ref), 0.0, 1.0) for x in TGRID]
end

function F2(rows, traces)
    data = DataFrame(time = TGRID)
    p = plot(; BASE..., size = (W, cm(7.5)), xscale = :log10, xlims = (1, T), ylims = (0, 1), legend = false,
             xticks = ([1, 10, 100, 1000], ["1", "10", "100", "1000"]), yticks = (0:0.2:1, ["0", "20", "40", "60", "80", "100"]),
             xlabel = "time (s, log scale)", ylabel = "gap closed (%)", left_margin = 2mm)
    for m in OUR5
        M = reduce(hcat, [gapclosed(rows, traces, i, s, m) for i in INSTANCES for s in SEEDS])   # 200 × 36
        q25 = [quantile(M[k, :], 0.25) for k in axes(M, 1)]; q50 = [median(M[k, :]) for k in axes(M, 1)]
        q75 = [quantile(M[k, :], 0.75) for k in axes(M, 1)]
        plot!(p, TGRID, q50; ribbon = (q50 .- q25, q75 .- q50), fillalpha = 0.09, color = COLOR[m], ls = LS[m], lw = 1.6, label = NAME[m])
        data[!, "$(SHORT[m])_q25"] = q25; data[!, "$(SHORT[m])_median"] = q50; data[!, "$(SHORT[m])_q75"] = q75
    end
    fig = plot(p, legend_panel(OUR5); layout = @layout([a; b{0.09h}]), size = (W, cm(8.3)))
    save(fig, "F2_anytime_aggregated", data)
    return data
end

"Dot plot of instances (F3, F7): vals[(inst, m)] = (point, lo, hi); clipped points drawn at the axis edge."
function dotplot(vals, methods, xl, xlab; xticks = :auto, xscale = :identity, vline = nothing, height = cm(10.5), clipfmt = x -> "",
                 ncol = length(methods), extra! = p -> nothing)
    ypos, heads, ymax = rows_layout()
    off = range(-0.27, 0.27; length = length(methods))
    p = plot(; BASE..., size = (W, height), yflip = true, ylims = (0.4, ymax + 0.25), xlims = xl, xscale = xscale, xticks = xticks,
             yticks = ([ypos[i] for i in INSTANCES], INSTANCES), xlabel = xlab, legend = false, grid = false, left_margin = 1mm)
    vline === nothing || vline!(p, [vline]; color = :grey35, lw = 0.8, label = "")
    for x in (xticks isa Tuple ? xticks[1] : Float64[])
        vline!(p, [x]; color = :grey88, lw = 0.4, label = "")
    end
    for (g, y) in heads
        hline!(p, [y + 0.5]; color = :grey80, lw = 0.4, label = "")
        annotate!(p, xscale == :log10 ? xl[1] * 1.03 : xl[1] + 0.005 * (xl[2] - xl[1]), y, text(g, 9, "Helvetica", :left))
    end
    clipped = String[]
    for i in INSTANCES, (k, m) in enumerate(methods)
        haskey(vals, (i, m)) || continue
        v, lo, hi = vals[(i, m)]; y = ypos[i] + off[k]
        lo2, hi2 = clamp(lo, xl...), clamp(hi, xl...)
        plot!(p, [lo2, hi2], [y, y]; color = COLOR[m], lw = 0.9, alpha = 0.8, label = "")
        if v < xl[1] || v > xl[2]
            xe = clamp(v, xl...)
            scatter!(p, [xe], [y]; marker = v < xl[1] ? :ltriangle : :rtriangle, color = COLOR[m], ms = 4.5, msw = 0, label = "")
            annotate!(p, xe + (v < xl[1] ? 1 : -1) * 0.012 * (xl[2] - xl[1]), y, text(clipfmt(v), 7, "Helvetica", v < xl[1] ? :left : :right, COLOR[m]))
            push!(clipped, "$i $(NAME[m]) = $(clipfmt(v))")
        else
            scatter!(p, [v], [y]; marker = MARKER[m], color = COLOR[m], ms = 4, msw = 0, label = "")
        end
        if lo < xl[1] || hi > xl[2]          # clipped seed range: small open arrow head at the edge + true end value
            xe = lo < xl[1] ? xl[1] : xl[2]; ve = lo < xl[1] ? lo : hi
            scatter!(p, [xe], [y]; marker = lo < xl[1] ? :ltriangle : :rtriangle, ms = 3.5, color = COLOR[m], msw = 0, label = "")
            annotate!(p, xe + (lo < xl[1] ? 1 : -1) * 0.015 * (xl[2] - xl[1]), y + 0.22,
                      text(clipfmt(ve), 7, "Helvetica", lo < xl[1] ? :left : :right, :black))
            push!(clipped, "$i $(NAME[m]) seed range $(clipfmt(lo))..$(clipfmt(hi)) (end at $(clipfmt(ve)) clipped)")
        end
    end
    extra!(p)
    nrows = cld(length(methods), ncol)
    fig = plot(p, legend_panel(methods; kind = :marker, ncol = ncol); layout = @layout([a; b{0.06h}]), size = (W, height + cm(0.8) * nrows))
    return fig, clipped
end

function F3(rows, med)
    vals = Dict{Tuple{String,String},NTuple{3,Float64}}(); data = DataFrame()
    for i in INSTANCES, m in OUR5[3:5]
        v = 1 - mget(med, i, m, :median_gap) / mget(med, i, "random", :median_gap)
        ps = [1 - rget(rows, i, s, m, :gap) / rget(rows, i, s, "random", :gap) for s in SEEDS]
        vals[(i, m)] = (100v, 100minimum(ps), 100maximum(ps))
        push!(data, (instance = i, group = GROUP_OF[i], method = NAME[m], reduction_of_medians = v,
                     seed42 = ps[1], seed43 = ps[2], seed44 = ps[3], min_over_seeds = minimum(ps), max_over_seeds = maximum(ps),
                     point_outside_seed_range = !(minimum(ps) - 1e-12 <= v <= maximum(ps) + 1e-12)))
    end
    xl = (-100.0, 100.0)
    fig, clipped = dotplot(vals, OUR5[3:5], xl, "gap reduction vs. Random (%)  (0 = equal to Random, 100 = optimal)";
                           xticks = (-100:25:100, string.(-100:25:100)), vline = 0.0, clipfmt = x -> @sprintf("%.0f", x))
    save(fig, "F3_gap_vs_random", data)
    return data, clipped
end

function F4(rows, traces, med)
    panels = Any[]; data = DataFrame()
    for i in ("ta21", "ta41", "ta51", "swv13")
        ref = rget(rows, i, 42, "random", :reference)
        g(s, m) = let (t, z) = traces[(i, s, m)]; [100 * (evalstep(t, z, x) - ref) / ref for x in TGRID] end
        q = plot(; BASE..., xscale = :log10, xlims = (1, T), legend = false, title = "$i ($(SIZE[i]))",
                 xticks = ([1, 10, 100, 1000], ["1", "10", "100", "1000"]), xlabel = "time (s, log scale)", ylabel = "primal gap (%)")
        ymax = 0.0
        for m in OUR5
            G = reduce(hcat, [g(s, m) for s in SEEDS]); lo = vec(minimum(G; dims = 2)); hi = vec(maximum(G; dims = 2))
            ms = mget(med, i, m, :median_seed)
            plot!(q, TGRID, lo; fillrange = hi, fillalpha = 0.13, color = COLOR[m], lw = 0, label = "")
            (t, z) = traces[(i, ms, m)]
            tt = vcat(1.0, t[t .> 1.0], T); zz = vcat(evalstep(t, z, 1.0), z[t .> 1.0], z[end])
            plot!(q, tt, 100 .* (zz .- ref) ./ ref; seriestype = :steppost, color = COLOR[m], ls = LS[m], lw = 1.3, label = "")
            ymax = max(ymax, maximum(hi))
            append!(data, DataFrame(instance = i, method = NAME[m], median_seed = ms, time = TGRID, gap_median_run = g(ms, m),
                                    gap_best_seed = lo, gap_worst_seed = hi))
        end
        plot!(q; ylims = (0, 1.04ymax))
        push!(panels, q)
    end
    grid4 = plot(panels...; layout = (2, 2), size = (W, cm(11)), left_margin = 1mm, bottom_margin = 1mm)
    fig = plot(grid4, legend_panel(OUR5); layout = @layout([a; b{0.06h}]), size = (W, cm(11.8)))
    save(fig, "F4_anytime_examples", data)
    return data
end

function F5(types)
    data = DataFrame()
    for m in OUR5[4:5]
        x = types[types.method .== m, :]
        totimp = sum(x.improving)
        for ty in TYPES[m]
            y = x[x.type .== ty, :]
            push!(data, (policy = NAME[m], type = ty, iterations = sum(y.iterations), improving = sum(y.improving),
                         success_rate = sum(y.improving) / sum(y.iterations), share_of_improvements = sum(y.improving) / totimp))
        end
    end
    pol = ["B", "C"]
    a = plot(; BASE..., yflip = true, xlims = (0, 1), ylims = (0.4, 2.6), yticks = (1:2, pol), grid = false,
             xticks = (0:0.2:1, string.(0:20:100)), xlabel = "share of improving iterations (%)", legend = false)
    for (j, pn) in enumerate(pol)
        x0 = 0.0
        for r in eachrow(data[data.policy .== pn, :])
            rect!(a, x0, x0 + r.share_of_improvements, j - 0.32, j + 0.32, TYPE_COLOR[r.type])
            r.share_of_improvements >= 0.03 && annotate!(a, x0 + r.share_of_improvements / 2, j,
                text(r.type, r.share_of_improvements >= 0.07 ? 9 : 7, "Helvetica", r.type in ("BB", "J", "MA", "CB") ? :white : :black))
            x0 += r.share_of_improvements
        end
    end
    ys = Float64[]; labs = String[]; y = 0.0
    for pn in pol
        for r in eachrow(data[data.policy .== pn, :]); y += 1; push!(ys, y); push!(labs, "$pn: $(r.type)"); end
        y += 0.5
    end
    b = plot(; BASE..., yflip = true, ylims = (0.4, y + 0.1), yticks = (ys, labs), grid = false, legend = false,
             xlabel = "success rate (%)", xlims = (0, 1.25 * maximum(data.success_rate)))
    for (k, r) in enumerate(eachrow(data))
        rect!(b, 0, r.success_rate, ys[k] - 0.36, ys[k] + 0.36, TYPE_COLOR[r.type])
        annotate!(b, r.success_rate + 0.01 * maximum(data.success_rate), ys[k], text(@sprintf("%.1f", 100r.success_rate), 8, "Helvetica", :left))
    end
    plot!(b; xticks = let mx = 1.25 * maximum(data.success_rate), st = mx > 0.25 ? 0.1 : 0.05; (0:st:mx, [@sprintf("%.0f", 100v) for v in 0:st:mx]) end)
    fig = plot(a, b; layout = grid(1, 2; widths = [0.58, 0.42]), size = (W, cm(5.5)), bottom_margin = 2mm, left_margin = 1mm)
    save(fig, "F5_neighbourhood_types", data)
    return data
end

function F6(rows)
    data = DataFrame(); off = range(-0.27, 0.27; length = 4)
    gnames = first.(GROUPS)
    a = plot(; BASE..., xticks = (1:5, gnames), xlims = (0.45, 5.55), ylabel = "time-limited sub-problems (%)", legend = false)
    b = plot(; BASE..., xticks = (1:5, gnames), xlims = (0.45, 5.55), yscale = :log10, ylabel = "Gurobi calls in 20 min", legend = false)
    for (gi, (g, is)) in enumerate(GROUPS), (k, m) in enumerate(FAO4)
        x = rows[in.(rows.instance, Ref(is)) .& (rows.method .== m), :]
        xs = gi + off[k]
        jit = range(-0.05, 0.05; length = nrow(x))
        for (q, col, sc) in ((a, :share_tl, 100), (b, :calls, 1))
            v = Float64.(x[!, col]) .* sc
            scatter!(q, xs .+ jit, v; color = COLOR[m], marker = MARKER[m], ms = 2, msw = 0, alpha = 0.45, label = "")
            plot!(q, [xs - 0.08, xs + 0.08], fill(median(v), 2); color = COLOR[m], lw = 2.4, label = "")
        end
        push!(data, (group = g, method = NAME[m], n_runs = nrow(x), median_share_time_limited = median(x.share_tl),
                     min_share_time_limited = minimum(x.share_tl), max_share_time_limited = maximum(x.share_tl),
                     median_gurobi_calls = median(x.calls), min_gurobi_calls = minimum(x.calls), max_gurobi_calls = maximum(x.calls)))
    end
    plot!(a; ylims = (0, 1.06 * 100 * maximum(skipmissing(rows[in.(rows.method, Ref(FAO4)), :share_tl]))))
    yt = [10, 100, 1000, 10000, 100000]
    lo, hi = extrema(rows[in.(rows.method, Ref(FAO4)), :calls])
    yl = (10.0^floor(log10(lo)), 10.0^ceil(log10(hi))); yt = filter(v -> yl[1] <= v <= yl[2], yt)
    plot!(b; yticks = (yt, string.(yt)), ylims = yl)
    pair = plot(a, b; layout = (2, 1), size = (W, cm(11)), left_margin = 3mm, bottom_margin = 1mm)
    fig = plot(pair, legend_panel(FAO4; kind = :marker); layout = @layout([a; b{0.06h}]), size = (W, cm(11.8)))
    save(fig, "F6_subproblems", data)
    # per-run data as a second CSV
    CSV.write(joinpath(OUT, "F6_subproblems_runs.csv"),
              select(rows[in.(rows.method, Ref(FAO4)), :], :instance, :seed, :method => ByRow(m -> NAME[m]) => :method,
                     :instance => ByRow(i -> GROUP_OF[i]) => :group, :calls => :gurobi_calls, :share_tl => :share_time_limited))
    return data
end

function F7(rows, med)
    ms = ["random", "PolicyB_StructureBased_v2", "PolicyC_Dynamic_v3", "CPSAT_1w", "CPSAT_8w"]
    vals = Dict{Tuple{String,String},NTuple{3,Float64}}(); data = DataFrame()
    ZPOS = 0.03                                         # % ; gap exactly 0 (reference reached) drawn here, left of an axis break
    for i in INSTANCES, m in ms
        v = 100mget(med, i, m, :median_gap); lo = 100mget(med, i, m, :min_gap); hi = 100mget(med, i, m, :max_gap)
        z(x) = x == 0 ? ZPOS : (0 < x < 0.06 ? die("F7: gap $x % between 0 and the axis start") : x)
        vals[(i, m)] = (z(v), z(lo), z(hi))
        push!(data, (instance = i, group = GROUP_OF[i], method = NAME[m], median_gap_pct = v, min_gap_pct = lo, max_gap_pct = hi,
                     median_is_zero = v == 0))
    end
    hi = maximum(data.max_gap_pct)
    xt = [0.1, 0.5, 1, 5, 10, 50]; xt = xt[xt .<= 1.5hi]
    fig, clipped = dotplot(vals, ms, (0.022, 1.6hi), "median primal gap (%, log scale; 0 = reference reached)";
                           xticks = (vcat(ZPOS, xt), vcat("0", [x < 1 ? string(x) : string(Int(x)) for x in xt])), xscale = :log10,
                           height = cm(11), clipfmt = x -> @sprintf("%.2f", x), ncol = 3,
                           extra! = p -> vline!(p, [0.045]; color = :grey55, ls = :dash, lw = 0.6, label = ""))
    save(fig, "F7_cpsat_comparison", data)
    return data, clipped
end

# --- tables ------------------------------------------------------------------------------------------------------------
tex(s) = replace(s, "%" => "\\%", "×" => "\$\\times\$", "_" => "\\_")
function write_table(base, caption, label, header::Vector{String}, body::Vector{String}; align, pre = "", size = "\\small", post = "")
    io = IOBuffer()
    println(io, "% generated by scripts/make_report_figures.jl ($(Date(now()))) — requires \\usepackage{booktabs}")
    println(io, "\\begin{table}[tbp]\n\\centering\n$size")
    println(io, "\\caption{$(caption)}\n\\label{$label}")
    isempty(pre) || println(io, pre)
    println(io, "\\begin{tabular}{$align}\n\\toprule")
    foreach(h -> println(io, h), header)
    println(io, "\\midrule")
    foreach(b -> println(io, b), body)
    println(io, "\\bottomrule\n\\end{tabular}")
    isempty(post) || println(io, post)
    println(io, "\\end{table}")
    write(joinpath(OUT, base * ".tex"), String(take!(io)))
end
bold(s, b) = b ? "\\textbf{$s}" : s

function sign_test(w, l)
    n = w + l
    n == 0 && return 1.0
    k = min(w, l)
    return min(1.0, 2 * sum(binomial(big(n), j) for j in 0:k) / big(2)^n) |> Float64
end

function T1(rows, med)
    r5 = rows[in.(rows.method, Ref(OUR5)), :]
    tab = DataFrame()
    for m in OUR5
        x = r5[r5.method .== m, :]; xm = med[med.method .== m, :]
        w = l = t = 0
        for r in eachrow(x)
            zr = rget(rows, r.instance, r.seed, "random", :incumbent)
            r.incumbent < zr ? (w += 1) : r.incumbent > zr ? (l += 1) : (t += 1)
        end
        push!(tab, (method = NAME[m], n_runs = nrow(x), mean_gap = mean(x.gap), median_gap = median(x.gap),
                    mean_primal_integral = mean(x.pint), mean_rank = mean(x.rank_avg), best_of_five = count(==(1), x.rank_min),
                    wins_vs_random = m == "random" ? missing : w, losses_vs_random = m == "random" ? missing : l,
                    ties_vs_random = m == "random" ? missing : t,
                    mean_of_instance_median_gaps = mean(xm.median_gap), median_of_instance_median_gaps = median(xm.median_gap)); promote = true)
    end
    CSV.write(joinpath(OUT, "T1_overall.csv"), tab)
    body = [join([r.method, pct(r.mean_gap, 1), pct(r.median_gap, 1), @sprintf("%.1f", r.mean_primal_integral),
                  @sprintf("%.2f", r.mean_rank), string(r.best_of_five),
                  r.method == "Random" ? "--" : "$(r.wins_vs_random)/$(r.losses_vs_random)/$(r.ties_vs_random)"], " & ") * " \\\\"
            for r in eachrow(tab)]
    write_table("T1_overall",
        "Overall results of the full model, Random, Policy A, Policy B and Policy C over the 36 runs per method (12 instances \$\\times\$ 3 seeds). Gaps and primal integral in \\%; rank among the five methods (1 = best, ties averaged); best = runs in which the method is best of the five (ties count for all tied methods); W/L/T = runs with a strictly smaller / larger / equal final makespan than Random on the same instance and seed.",
        "tab:overall", ["Method & Mean gap & Median gap & Mean primal integral & Mean rank & Best & W/L/T vs.\\ Random \\\\"], body; align = "lrrrrrc")
    # sign tests
    st = DataFrame()
    for (a, b) in (("PolicyB_StructureBased_v2", "random"), ("PolicyC_Dynamic_v3", "random"), ("PolicyA_ScoreBased_fill", "random"),
                   ("PolicyB_StructureBased_v2", "PolicyC_Dynamic_v3"))
        za = [rget(rows, i, s, a, :incumbent) for i in INSTANCES for s in SEEDS]; zb = [rget(rows, i, s, b, :incumbent) for i in INSTANCES for s in SEEDS]
        ma = [mget(med, i, a, :median_makespan) for i in INSTANCES]; mb = [mget(med, i, b, :median_makespan) for i in INSTANCES]
        for (lvl, xa, xb) in (("per run", za, zb), ("per instance median", ma, mb))
            w = count(xa .< xb); l = count(xa .> xb); t = count(xa .== xb)
            push!(st, (comparison = "$(NAME[a]) vs. $(NAME[b])", level = lvl, n = length(xa), wins = w, losses = l, ties = t,
                       p_two_sided = sign_test(w, l)))
        end
    end
    CSV.write(joinpath(OUT, "T1_sign_tests.csv"), st)
    return tab, st
end

grouped_body(f) = reduce(vcat, [vcat(gi == 1 ? String[] : ["\\addlinespace"], [f(i) for i in is]) for (gi, (g, is)) in enumerate(GROUPS)])

function T2(rows, med)
    tab = DataFrame()
    for i in INSTANCES
        g = [mget(med, i, m, :median_gap) for m in OUR5]
        push!(tab, merge((instance = i, group = GROUP_OF[i], size = SIZE[i], reference = rget(rows, i, 42, "random", :reference)),
                         NamedTuple(Symbol(SHORT[m]) => g[k] for (k, m) in enumerate(OUR5)),
                         (best = join([NAME[m] for (k, m) in enumerate(OUR5) if round(100g[k]; digits = 2) == round(100minimum(g); digits = 2)], "+"),)))
    end
    CSV.write(joinpath(OUT, "T2_per_instance.csv"), tab)
    function line(i)
        r = only(eachrow(tab[tab.instance .== i, :])); g = [r[Symbol(SHORT[m])] for m in OUR5]
        best = round(100minimum(g); digits = 2)
        join(vcat([i, tex(r.size), string(r.reference)], [bold(pct(x, 2), round(100x; digits = 2) == best) for x in g]), " & ") * " \\\\"
    end
    write_table("T2_per_instance",
        "Median primal gap (\\%) over the three seeds per instance for the full model, Random, Policy A, Policy B and Policy C. Reference = best known upper bound used for the gap. Best of the five methods in bold.",
        "tab:per_instance", ["Instance & Size & Ref. & " * join([NAME[m] for m in OUR5], " & ") * " \\\\"], grouped_body(line); align = "llr" * "r"^5)
    return tab
end

function T3(med)
    ms = ["PolicyB_StructureBased_v2", "PolicyC_Dynamic_v3", "CPSAT_1w", "CPSAT_8w"]
    tab = DataFrame()
    for i in INSTANCES
        push!(tab, merge((instance = i, size = SIZE[i]), NamedTuple(Symbol(SHORT[m]) => mget(med, i, m, :median_gap) for m in ms)))
    end
    CSV.write(joinpath(OUT, "T3_cpsat.csv"), tab)
    cell(i) = let g = [mget(med, i, m, :median_gap) for m in ms], b = round(100minimum(g); digits = 2)
        join(vcat([i], [bold(pct(x, 2), round(100x; digits = 2) == b) for x in g]), " & ")
    end
    h = "Instance & B & C & CP-SAT 1w & CP-SAT 8w"
    body = [cell(INSTANCES[k]) * " & " * cell(INSTANCES[k + 6]) * " \\\\" for k in 1:6]
    write_table("T3_cpsat",
        "Median primal gap (\\%) over the three seeds: Policy B and Policy C vs.\\ CP-SAT with 1 and 8 workers (same 20-minute limit, CP-SAT warm-started with the same initial schedule). Best per instance in bold.",
        "tab:cpsat", [h * " & " * h * " \\\\"], body; align = "lrrrr@{\\hspace{1.5em}}lrrrr")
    return tab
end

function T4(rows)
    tab = DataFrame()
    for i in INSTANCES
        push!(tab, merge((instance = i,), NamedTuple(Symbol(SHORT[m]) => join([rget(rows, i, s, m, :incumbent) for s in SEEDS], "/") for m in ALL7)))
    end
    CSV.write(joinpath(OUT, "T4_makespans.csv"), tab)
    line(i) = join(vcat([i], [tab[tab.instance .== i, Symbol(SHORT[m])][1] for m in ALL7]), " & ") * " \\\\"
    write_table("T4_makespans", "Final makespans of every run, given as seed 42/43/44.", "tab:makespans",
        ["Instance & " * join([SHORT[m] for m in ALL7], " & ") * " \\\\"], grouped_body(line); align = "l" * "r"^7,
        size = "\\scriptsize\n\\setlength{\\tabcolsep}{3pt}")
    return tab
end

function T5(rows)
    tab = DataFrame()
    for i in INSTANCES
        x = rows[(rows.instance .== i) .& (rows.method .== "gurobi"), :]
        mipgap = (x.incumbent .- x.bound) ./ x.incumbent
        push!(tab, (instance = i, size = SIZE[i], reference = x.reference[1], median_incumbent = median(x.incumbent),
                    median_best_bound = median(x.bound), median_mip_gap = median(mipgap),
                    median_time_last_improvement = median(x.t_last), statuses = join(unique(x.status), "/"),
                    incumbents = join(x.incumbent, "/"), bounds = join(Int.(round.(x.bound)), "/")))
    end
    CSV.write(joinpath(OUT, "T5_full_model.csv"), tab)
    line(i) = let r = only(eachrow(tab[tab.instance .== i, :]))
        join([i, tex(r.size), string(r.reference), @sprintf("%.0f", r.median_incumbent), @sprintf("%.0f", r.median_best_bound),
              pct(r.median_mip_gap, 2), @sprintf("%.0f", r.median_time_last_improvement)], " & ") * " \\\\"
    end
    write_table("T5_full_model",
        "Full model (Gurobi, 20 minutes): median over the three seeds of the incumbent, the best bound, the MIP gap \$(z - \\underline{z})/z\$ (\\%) and the time of the last improvement (s). Each column is a median on its own.",
        "tab:full_model", ["Instance & Size & Ref. & Incumbent & Best bound & MIP gap & Last impr. \\\\"], grouped_body(line); align = "llrrrrr")
    return tab
end

function T6(rows)
    tab = DataFrame()
    for i in INSTANCES
        nt = NamedTuple()
        for m in FAO4
            x = rows[(rows.instance .== i) .& (rows.method .== m), :]
            nt = merge(nt, NamedTuple{(Symbol("$(SHORT[m])_calls"), Symbol("$(SHORT[m])_share_time_limited"))}((median(x.calls), median(x.share_tl))))
        end
        push!(tab, merge((instance = i,), nt))
    end
    CSV.write(joinpath(OUT, "T6_subproblems.csv"), tab)
    line(i) = let r = only(eachrow(tab[tab.instance .== i, :]))
        join(vcat([i], [@sprintf("%.0f", r[Symbol("$(SHORT[m])_calls")]) for m in FAO4],
                  [pct(r[Symbol("$(SHORT[m])_share_time_limited")], 1) for m in FAO4]), " & ") * " \\\\"
    end
    write_table("T6_subproblems",
        "Sub-problems per run of Random, Policy A, Policy B and Policy C (median over the three seeds): number of Gurobi calls in 20 minutes and share (\\%) of sub-problems that hit the 7.5\\,s limit.",
        "tab:subproblems",
        ["& \\multicolumn{4}{c}{Gurobi calls} & \\multicolumn{4}{c}{Time-limited (\\%)} \\\\",
         "\\cmidrule(lr){2-5}\\cmidrule(lr){6-9}",
         "Instance & " * join([NAME[m] for m in FAO4], " & ") * " & " * join([NAME[m] for m in FAO4], " & ") * " \\\\"],
        grouped_body(line); align = "l" * "r"^8)
    return tab
end

function T7(f5data)
    CSV.write(joinpath(OUT, "T7_types.csv"), f5data)
    body = String[]
    for (k, pn) in enumerate(["B", "C"])
        k > 1 && push!(body, "\\addlinespace")
        for r in eachrow(f5data[f5data.policy .== pn, :])
            push!(body, join([pn, r.type, string(r.iterations), string(r.improving), pct(r.success_rate, 1), pct(r.share_of_improvements, 1)], " & ") * " \\\\")
        end
    end
    write_table("T7_types",
        "Neighbourhood types of Policy B and Policy C, summed over all 36 runs: iterations (solved sub-problems), improving iterations, success rate and share of all improvements of the policy (\\%).",
        "tab:types", ["Policy & Type & Iterations & Improving & Success rate & Share of impr. \\\\"], body; align = "llrrrr")
end

# --- main --------------------------------------------------------------------------------------------------------------------
function main()
    isdir(OUT) && !isempty(readdir(OUT)) && say("note: $OUT exists — files are overwritten")
    mkpath(OUT)
    say("stall check of every input (scan files → report_figures_v1/stall_checks/):")
    stall_checks()
    say("loading runs (12 instances × 3 seeds × 7 methods, swv12 excluded)")
    rows, traces, types = load_all()
    nrow(rows) == 12 * 3 * 7 || die("expected 252 runs, got $(nrow(rows))")
    any(in(EXCLUDED), rows.instance) && die("swv12 in the data")
    med = per_instance(rows)
    crosscheck(rows, med)
    CSV.write(joinpath(OUT, "runs_used.csv"), select(rows, Not([:rank_avg, :rank_min]), :rank_avg => :rank_our5_avg, :rank_min => :rank_our5_min))
    CSV.write(joinpath(OUT, "per_instance_medians.csv"), med)
    say("figures:")
    f1 = F1(rows); f2 = F2(rows, traces); f3, clip3 = F3(rows, med); f4 = F4(rows, traces, med)
    f5 = F5(types); f6 = F6(rows); f7, clip7 = F7(rows, med)
    say("tables:")
    t1, st = T1(rows, med); t2 = T2(rows, med); t3 = T3(med); T4(rows); t5 = T5(rows); t6 = T6(rows); T7(f5)
    say("  wrote T1–T7 (.tex/.csv), T1_sign_tests.csv")
    write(joinpath(OUT, "clipped_values.txt"), "F3 (axis -100..100 %):\n" * join(clip3, "\n") * "\n\nF7:\n" * join(clip7, "\n") * "\n")
    say("clipped F3: ", isempty(clip3) ? "none" : join(clip3, "; "))
    say("clipped F7: ", isempty(clip7) ? "none" : join(clip7, "; "))
    say("\nT1:"); show(stdout, t1; allcols = true); say("\n\nsign tests:"); show(stdout, st; allcols = true); say()
    write(joinpath(OUT, "STATUS.txt"), "DONE — $(now()): scripts/make_report_figures.jl\n")
end

main()
