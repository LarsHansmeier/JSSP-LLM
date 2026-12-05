# =============================================================================
# report_style.jl — shared style of the report figures (used by scripts/make_report_figures_v2.jl)
#
#   include(joinpath(@__DIR__, "report_style.jl")); using .ReportStyle
#
# Method order, display names, colours, line styles, neighbourhood-type and calibration colours, figure sizes,
# fonts, axis-label wording and tick formats. Presentation only: nothing here changes a computed value.
# =============================================================================
module ReportStyle

using Plots

export OUR5, CPSAT, ALL7, FAO4, POL3, CMP5, NAME, COLOR, LS, LW,
       TYPE_KIND, KIND_COLOR, CAL_COLOR, CAL_T_GREY, CAL_HIGHLIGHT, OTHER_MEDIAN_GREY,
       W, HALF, cm, BASE, XT_TIME, PCT_TICKS, LAB_TIME, LAB_GAP, LAB_GAP_CLOSED, range_label

# --- methods: order used in every legend and grouped bar chart ------------------------------------------------
const OUR5 = ["gurobi", "random", "PolicyA_ScoreBased_fill", "PolicyB_StructureBased_v2", "PolicyC_Dynamic_v3"]
const CPSAT = ["CPSAT_1w", "CPSAT_8w"]
const ALL7 = vcat(OUR5, CPSAT)
const FAO4 = OUR5[2:5]                                   # Random, Policy A, Policy B, Policy C
const POL3 = OUR5[3:5]                                   # Policy A, Policy B, Policy C
const CMP5 = ["random", "PolicyB_StructureBased_v2", "PolicyC_Dynamic_v3", "CPSAT_1w", "CPSAT_8w"]   # CP-SAT figures
const NAME = Dict("gurobi" => "Full model", "random" => "Random", "PolicyA_ScoreBased_fill" => "Policy A",
                  "PolicyB_StructureBased_v2" => "Policy B", "PolicyC_Dynamic_v3" => "Policy C",
                  "CPSAT_1w" => "CP-SAT 1 worker", "CPSAT_8w" => "CP-SAT 8 workers")

# --- method colours and line styles: policies solid, baselines (Full model, Random, CP-SAT) dashed -------------
const COLOR = Dict("gurobi" => colorant"#8C8C8C", "random" => colorant"#000000",
                   "PolicyA_ScoreBased_fill" => colorant"#E69F00", "PolicyB_StructureBased_v2" => colorant"#0072B2",
                   "PolicyC_Dynamic_v3" => colorant"#009E73", "CPSAT_1w" => colorant"#7B3294", "CPSAT_8w" => colorant"#8B1A1A")
const LS = Dict("gurobi" => :dash, "random" => :dash, "PolicyA_ScoreBased_fill" => :solid,
                "PolicyB_StructureBased_v2" => :solid, "PolicyC_Dynamic_v3" => :solid,
                "CPSAT_1w" => :dash, "CPSAT_8w" => :dash)
const LW = Dict(m => (m in ("PolicyB_StructureBased_v2", "PolicyC_Dynamic_v3") ? 1.8 : 1.5) for m in ALL7)
const OTHER_MEDIAN_GREY = colorant"#BDBDBD"              # reference medians in the per-method anytime panels

# --- neighbourhood types, coloured by meaning (no method colour reused) ---------------------------------------
const TYPE_KIND = Dict("BB" => "block", "CB" => "block", "TW" => "window", "M" => "machine", "MA" => "machine",
                       "J" => "job", "fallback" => "fallback")
const KIND_COLOR = Dict("block" => colorant"#88CCEE", "window" => colorant"#DDCC77", "machine" => colorant"#CC6677",
                        "job" => colorant"#332288", "fallback" => colorant"#DDDDDD")

# --- calibration figures ------------------------------------------------------------------------------------------
const CAL_COLOR = Dict("ta21" => colorant"#332288", "ta41" => colorant"#88CCEE", "ta51" => colorant"#44AA99",
                       "ta61" => colorant"#DDCC77", "swv12" => colorant"#AA4499", "ta71" => colorant"#CC6677")
const CAL_T_GREY = Dict(0.5 => colorant"#DADADA", 1.0 => colorant"#BDBDBD", 2.0 => colorant"#969696",
                        5.0 => colorant"#737373", 10.0 => colorant"#525252", 15.0 => colorant"#252525")
const CAL_HIGHLIGHT = colorant"#CC6677"                  # T = 7.5 s

# --- sizes, fonts, axes --------------------------------------------------------------------------------------------
const W = 591; const HALF = 295        # 15 cm / 7.5 cm at 100 px/in (PNG); PDFs are written at 0.72 scale (pt)
cm(x) = round(Int, x / 2.54 * 100)
const BASE = (fontfamily = "Helvetica", guidefontsize = 9, tickfontsize = 9, legendfontsize = 9, titlefontsize = 9,
              framestyle = :axes, grid = true, gridalpha = 0.18, gridlinewidth = 0.5, gridstyle = :solid,
              foreground_color_legend = nothing, background_color_legend = nothing, titlelocation = :left)
const XT_TIME = ([1, 10, 100, 1000], ["1", "10", "100", "1000"])     # plain tick labels on log time axes
const PCT_TICKS = (0:0.2:1, ["0", "20", "40", "60", "80", "100"])
const LAB_TIME = "time (s, log scale)"
const LAB_GAP = "primal gap (%)"
const LAB_GAP_CLOSED = "gap closed (%)"

# GR's built-in PDF Helvetica has no en dash (it prints "?"); text that needs one is set in Arial, which GR loads
# from the system fonts and embeds. Without Arial the range is written with a hyphen.
const ARIAL = any(isfile, ["/System/Library/Fonts/Supplemental/Arial.ttf", "/Library/Fonts/Arial.ttf",
                           "/usr/share/fonts/truetype/msttcorefonts/Arial.ttf"])
"(text, font) for a numeric range a–b: en dash in Arial if available, else a hyphen in the base font."
range_label(prefix, a, b) = ARIAL ? ("$(prefix)$(a)–$(b)", "Arial") : ("$(prefix)$(a)-$(b)", BASE.fontfamily)

end # module ReportStyle
