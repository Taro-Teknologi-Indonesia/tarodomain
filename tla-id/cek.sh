#!/bin/sh
# Run by `make cek`. Applies the naming rule in README.md to every model:
#   X.tlaid has X.cfgid, which must pass,
#   and may have X_bug.cfgid and X_bug_<name>.cfgid, each of which must find a counterexample.
# Each run's report (TLC's, in Indonesian) is kept in .out/<config>.log.
# Environment: TLAID, TLA_JAR (from the Makefile), MODEL, WORKERS, TLC_FLAGS.
set -u
cd "$(dirname "$0")"
: "${TLAID:?run through make cek}" "${TLA_JAR:?run through make cek}"
WORKERS=${WORKERS:-1}
TLC_FLAGS=${TLC_FLAGS:-}
MODEL=${MODEL:-}
mkdir -p .out
failed=0

fail() { echo "FAIL $1"; failed=1; }

show_log() { sed 's/^/     | /' "$1"; }

# run MODEL CONFIG: model-check MODEL.tlaid with CONFIG.cfgid; leaves TLC's exit code in $code.
run() {
  # TLC names its state folder after the current second, so two configs that start within the
  # same second would collide in tlaid's shared .tlaid-out/states. A later -metadir wins over
  # tlaid's, giving each config its own parent folder.
  TLA_JAR="$TLA_JAR" python3 -I "$TLAID" cek "$1.tlaid" -config "$2.cfg" -workers "$WORKERS" \
    -metadir "states/$2" $TLC_FLAGS > ".out/$2.log" 2>&1
  code=$?
}

# model_of CONFIG: the model a config belongs to (X for X.cfgid, X_bug.cfgid and X_bug_<name>.cfgid).
model_of() {
  base=${1%.cfgid}
  case $base in
    *_bug_*) echo "${base%%_bug_*}" ;;
    *_bug)   echo "${base%_bug}" ;;
    *)       echo "$base" ;;
  esac
}

# Every config belongs to a model: X.cfgid, X_bug.cfgid or X_bug_<name>.cfgid beside X.tlaid.
for c in *.cfgid; do
  [ -e "$c" ] || break
  m=$(model_of "$c")
  [ -e "$m.tlaid" ] || fail "$c: no $m.tlaid (a config is X.cfgid, X_bug.cfgid or X_bug_<name>.cfgid of a model X.tlaid)"
done

if [ -z "$MODEL" ]; then
  MODEL=$(for f in *.tlaid; do [ -e "$f" ] && echo "${f%.tlaid}"; done)
  [ -n "$MODEL" ] || { echo "No models yet: no *.tlaid in tla-id/."; exit $failed; }
fi

for m in $MODEL; do
  [ -e "$m.tlaid" ] || { fail "$m: no $m.tlaid"; continue; }
  [ -e "$m.cfgid" ] || { fail "$m: no $m.cfgid (every model has one, and it must pass)"; continue; }

  run "$m" "$m"
  if [ "$code" -eq 0 ]; then
    states=$(sed -n 's/.* \([0-9][0-9]*\) keadaan berbeda ditemukan.*/\1/p' ".out/$m.log" | tail -1)
    echo "ok   $m: no error (${states:-?} distinct states)"
  else
    fail "$m: expected no error, TLC exit $code. Report (.out/$m.log):"
    show_log ".out/$m.log"
  fi

  for c in "${m}_bug.cfgid" "${m}"_bug_*.cfgid; do
    [ -e "$c" ] || continue
    b=${c%.cfgid}
    run "$m" "$b"
    # TLC exit codes: 12 invariant or safety property violated, 13 liveness property violated,
    # 14 assert failed. Anything else (0, a deadlock, a parse error) is not the counterexample we want.
    case $code in
      12|13|14) echo "ok   $b: counterexample found (TLC exit $code, trace in .out/$b.log)" ;;
      0)  fail "$b: expected a counterexample, TLC found none. Report (.out/$b.log):"
          show_log ".out/$b.log" ;;
      *)  fail "$b: expected a counterexample, TLC exit $code. Report (.out/$b.log):"
          show_log ".out/$b.log" ;;
    esac
  done
done

exit $failed
