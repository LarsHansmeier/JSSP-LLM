#!/bin/bash
# =============================================================================
# queue_cpsat43_seed44.sh — unattended, restartable chain:
#   0. wait until no benchmark process runs
#   A. the 8 missing CP-SAT seed-43 runs (ta41/ta61/swv12/ta71 × CPSAT_1w/8w) → results/benchmark_large_v1_seed43,
#      re-aggregate that folder (backup in pre_cpsat_backup/), rebuild results/benchmark_large_combined_13x2
#   B. seed 44 on all 13 instances: smoke test (ta42, 60 s, 7 methods) → groups v1 → v2 → v3
#      (results/benchmark_large_<group>_seed44), each aggregated, checked, seed-compared, STATUS.txt
#   C. results/benchmark_large_combined_13x3 (seeds 42, 43, 44)
# Rerunning the script skips every completed step (markers in results/queue_cpsat43_seed44_state/, STATUS DONE)
# and every completed run (DONE folders); an interrupted run is redone from scratch.
# Start:
#   nohup caffeinate -ims bash scripts/queues/queue_cpsat43_seed44.sh > results/queue_cpsat43_seed44.log 2>&1 &
# =============================================================================
set -u

ROOT="/Users/larshansmeier/Repos/OR Lab B"
JULIA="/Users/larshansmeier/.julia/juliaup/julia-1.13.4+0.aarch64.apple.darwin14/Julia-1.13.app/Contents/Resources/julia/bin/julia"
PY="$ROOT/.venv-cpsat/bin/python"
DRV="$ROOT/scripts/benchmark_large_seeds.jl"
R="$ROOT/results"
STATE="$R/archive/queue_cpsat43_seed44_state"
V1S43="$R/benchmark_large_v1_seed43"
C2="$R/archive/benchmark_large_combined_13x2"

log()    { echo "$(date '+%Y-%m-%d %H:%M:%S')  $*"; }
status() { echo "$2" > "$1/STATUS.txt"; log "STATUS $(basename "$1"): $2"; }
jl()     { "$JULIA" --project="$ROOT" "$@"; }
mark()   { date '+%Y-%m-%d %H:%M:%S' > "$STATE/$1"; log "step $1 complete"; }
marked() { [ -f "$STATE/$1" ]; }
is_done() { grep -q "^DONE" "$1/STATUS.txt" 2>/dev/null; }

cd "$ROOT" || { echo "cannot cd to $ROOT"; exit 1; }
mkdir -p "$STATE"
log "queue_cpsat43_seed44 started (pid $$); julia: $JULIA"

done_count() {
    local n=0 d
    for d in "$1"/runs/*/; do
        d=${d%/}
        case "$d" in *.tmp|*.FAILED) continue ;; esac
        [ -f "$d/DONE" ] && n=$((n + 1))
    done
    echo "$n"
}

# restartable driver; once more if it errors or leaves runs incomplete (it skips DONE runs)
run_until_complete() {
    local folder=$1 expected=$2 logfile=$3; shift 3
    local attempt rc n pid
    for attempt in 1 2; do
        echo "== started by queue_cpsat43_seed44.sh $(date '+%Y-%m-%dT%H:%M:%S') (attempt $attempt)" >> "$logfile"
        "$@" >> "$logfile" 2>&1 &
        pid=$!
        echo "$pid" > "$folder/run.pid"
        wait "$pid"; rc=$?
        n=$(done_count "$folder")
        log "driver for $(basename "$folder") exited with code $rc; $n/$expected runs DONE"
        [ "$rc" -eq 0 ] && [ "$n" -ge "$expected" ] && return 0
    done
    return 1
}

# --- 0. wait ----------------------------------------------------------------------------------------
others() {
    pgrep -f "queue_v2_repair_seed43|queue_v3.sh|queue_seed43.sh|scripts/benchmark_|cpsat_jssp.py" | grep -v "^$$\$" | tr '\n' ' '
}
while :; do
    p=$(others)
    [ -z "$p" ] && break
    log "benchmark process(es) running: $p — waiting 60 s"
    sleep 60
done
log "no other benchmark process running"

# --- A. missing CP-SAT seed-43 runs of v1 ------------------------------------------------------------
if ! marked A_done; then
    log "Part A: verifying the missing CP-SAT seed-43 pairs"
    "$PY" - "$V1S43" "$C2" <<'EOF'
import csv, os, sys
v1s43, c2 = sys.argv[1], sys.argv[2]
want = {(i, m) for i in ("ta41", "ta61", "swv12", "ta71") for m in ("CPSAT_1w", "CPSAT_8w")}
have = {tuple(d.split("__")) for d in os.listdir(os.path.join(v1s43, "runs"))
        if "__" in d and not d.endswith((".tmp", ".FAILED")) and os.path.isfile(os.path.join(v1s43, "runs", d, "DONE"))}
print("        CP-SAT seed-43 runs already DONE in benchmark_large_v1_seed43:", sorted(want & have) or "none")
print("        still to run:", sorted(want - have) or "none")
f = os.path.join(c2, "comparison_all.csv")
if os.path.isfile(f):
    rows = list(csv.DictReader(open(f)))
    present = {(r["instance"], r["method"]) for r in rows if r["seed"] == "43" and r["method"].startswith("CPSAT")}
    print("        combined_13x2 seed-43 CP-SAT pairs:", len(present), "present; missing there:",
          sorted({(i, m) for (i, m) in want} - present))
EOF
    if [ ! -d "$V1S43/pre_cpsat_backup" ]; then         # previous aggregated files (top level only, once)
        mkdir -p "$V1S43/pre_cpsat_backup"
        find "$V1S43" -maxdepth 1 -type f -exec cp -p {} "$V1S43/pre_cpsat_backup/" \;
        log "Part A: backed up $(ls "$V1S43/pre_cpsat_backup" | wc -l | tr -d ' ') aggregated files of benchmark_large_v1_seed43 → pre_cpsat_backup/"
    fi
    if [ ! -d "$C2/pre_cpsat_backup" ]; then
        mkdir -p "$C2/pre_cpsat_backup"
        find "$C2" -maxdepth 1 -type f -exec cp -p {} "$C2/pre_cpsat_backup/" \;
        log "Part A: backed up benchmark_large_combined_13x2 → pre_cpsat_backup/"
    fi
    run_until_complete "$V1S43" 28 "$V1S43/run.log" jl "$DRV" --group=v1 --seed=43 --methods=CPSAT_1w,CPSAT_8w \
        --out=benchmark_large_v1_seed43 --env-file=environment_cpsat_seed43.txt --no-aggregate ||
        log "WARNING Part A: not all CP-SAT runs DONE ($(done_count "$V1S43")/28)"
    log "Part A: re-aggregating benchmark_large_v1_seed43 with all 7 methods"
    jl "$DRV" --group=v1 --seed=43 --out=benchmark_large_v1_seed43 --aggregate >> "$V1S43/run.log" 2>&1 || log "WARNING: aggregation failed"
    out=$(jl "$DRV" --group=v1 --seed=43 --out=benchmark_large_v1_seed43 --check 2>&1); log "Part A check: $out"
    jl "$DRV" --group=v1 --seed=43 --out=benchmark_large_v1_seed43 --seed-compare >> "$V1S43/run.log" 2>&1 || log "WARNING: seed comparison failed"
    "$PY" "$ROOT/scripts/stall_check.py" "$V1S43" | sed 's/^/        /'
    log "Part A: rebuilding benchmark_large_combined_13x2"
    jl "$DRV" --combined-13x2 >> "$STATE/combined.log" 2>&1 || log "WARNING: combined_13x2 failed (see $STATE/combined.log)"
    n=$(grep -c "" "$C2/comparison_all.csv"); log "Part A: combined_13x2 comparison_all.csv has $((n - 1)) rows (expected 182)"
    [ "$(done_count "$V1S43")" -ge 28 ] && mark A_done || log "Part A incomplete — will be retried on the next start"
else
    log "Part A already complete — skipped"
fi

# --- B. seed 44 ------------------------------------------------------------------------------------------
V3S44="$R/benchmark_large_v3_seed44"
mkdir -p "$V3S44"
if [ -f "$V3S44/smoke/SMOKE_OK" ]; then
    log "seed-44 smoke test already passed — skipped"
else
    status "$V3S44" "RUNNING — smoke test (ta42, 60 s, 7 methods, seed 44)"
    mkdir -p "$V3S44/smoke"
    jl "$DRV" --group=v3 --seed=44 --time=60 --instances=ta42 --out=benchmark_large_v3_seed44/smoke >> "$V3S44/smoke/run.log" 2>&1
    log "smoke driver exited with code $?"
    out=$(jl "$DRV" --group=v3 --seed=44 --time=60 --instances=ta42 --out=benchmark_large_v3_seed44/smoke --check 2>&1); rc=$?
    log "smoke check: $out"
    sout=$("$PY" "$ROOT/scripts/stall_check.py" "$V3S44/smoke" 2>&1); src=$?
    echo "$sout" | sed 's/^/        /'
    if [ $rc -ne 0 ] || [ $src -ne 0 ]; then
        msg="FAILED — smoke test (ta42, seed 44): $(echo "$out" | grep -E 'CHECK|ERROR' | head -2)$( [ $src -ne 0 ] && echo "; stall check: $(echo "$sout" | tail -1)")"
        for g in v1 v2 v3; do mkdir -p "$R/benchmark_large_${g}_seed44"; status "$R/benchmark_large_${g}_seed44" "$msg"; done
        exit 1
    fi
    date '+%Y-%m-%d %H:%M:%S' > "$V3S44/smoke/SMOKE_OK"
fi

for g in v1 v2 v3; do
    F="$R/benchmark_large_${g}_seed44"
    [ "$g" = v3 ] && N=35 || N=28
    if is_done "$F"; then log "benchmark_large_${g}_seed44 already DONE — skipped"; continue; fi
    status "$F" "RUNNING — seed 44, group $g ($N runs); see $F/progress.csv"
    run_until_complete "$F" $N "$F/run.log" jl "$DRV" --group=$g --seed=44 ||
        log "WARNING: benchmark_large_${g}_seed44 driver did not complete all runs ($(done_count "$F")/$N)"
    jl "$DRV" --group=$g --seed=44 --aggregate >> "$F/run.log" 2>&1 || log "WARNING: aggregation of ${g}_seed44 failed"
    out=$(jl "$DRV" --group=$g --seed=44 --check 2>&1); rc=$?
    log "check ${g}_seed44: $out"
    sout=$("$PY" "$ROOT/scripts/stall_check.py" "$F" 2>&1); src=$?
    echo "$sout" | sed 's/^/        /'
    jl "$DRV" --group=$g --seed=44 --seed-compare >> "$F/run.log" 2>&1 || { rc=1; out="$out; seed comparison failed"; }
    if [ $rc -eq 0 ] && [ $src -eq 0 ]; then
        status "$F" "DONE — $(date '+%Y-%m-%d %H:%M:%S'): $N runs complete, checked, no stalled runs"
    else
        status "$F" "FAILED — seed 44 group $g: $(echo "$out" | grep -E 'CHECK|failed' | head -2)$( [ $src -ne 0 ] && echo "; stalled (kept after retry): $(echo "$sout" | tail -1)")"
    fi
done

# --- C. three-seed evaluation --------------------------------------------------------------------------------
log "Part C: results/benchmark_large_combined_13x3"
jl "$DRV" --combined-13x3 >> "$STATE/combined.log" 2>&1
rc=$?
log "combined_13x3 exited with code $rc; STATUS: $(cat "$R/benchmark_large_combined_13x3/STATUS.txt" 2>/dev/null)"
[ $rc -eq 0 ] || { mkdir -p "$R/benchmark_large_combined_13x3"; status "$R/benchmark_large_combined_13x3" "FAILED — combined_13x3 (see $STATE/combined.log)"; }
log "queue_cpsat43_seed44 finished"
exit 0
