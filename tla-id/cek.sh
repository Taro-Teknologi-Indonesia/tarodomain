#!/bin/sh
# Run by `make cek`. Applies the naming rule in README.md to every model:
#   X.tlaid has X.cfgid, which must pass,
#   and may have X_bug.cfgid, which must find a counterexample.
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
  TLA_JAR="$TLA_JAR" python3 -I "$TLAID" cek "$1.tlaid" -config "$2.cfg" -workers "$WORKERS" $TLC_FLAGS \
    > ".out/$2.log" 2>&1
  code=$?
}

# Every config belongs to a model: X.cfgid or X_bug.cfgid beside X.tlaid.
for c in *.cfgid; do
  [ -e "$c" ] || break
  base=${c%.cfgid}
  [ -e "${base%_bug}.tlaid" ] || fail "$c: no ${base%_bug}.tlaid (a config is X.cfgid or X_bug.cfgid of a model X.tlaid)"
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

  [ -e "${m}_bug.cfgid" ] || continue
  run "$m" "${m}_bug"
  # TLC exit codes: 12 invariant or safety property violated, 13 liveness property violated,
  # 14 assert failed. Anything else (0, a deadlock, a parse error) is not the counterexample we want.
  case $code in
    12|13|14) echo "ok   ${m}_bug: counterexample found (TLC exit $code, trace in .out/${m}_bug.log)" ;;
    0)  fail "${m}_bug: expected a counterexample, TLC found none. Report (.out/${m}_bug.log):"
        show_log ".out/${m}_bug.log" ;;
    *)  fail "${m}_bug: expected a counterexample, TLC exit $code. Report (.out/${m}_bug.log):"
        show_log ".out/${m}_bug.log" ;;
  esac
done

exit $failed
