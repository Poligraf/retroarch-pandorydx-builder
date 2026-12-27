#!/bin/sh
# debug_run.sh LOG PROGRAM [ARGS]: used by the launchers when the file "debug" is there. The card is slow to write, and a program that logs
# to it stutters. So the log is written in memory (/tmp) and copied to the card from the side: LOG.now while the program runs (still there
# after a power cut, added to LOG at the next start), LOG when it has ended.
LOG="$1"; shift
T="${RA_TMP:-/tmp}/ra-debug.$$"; NOW="$LOG.now"
part() { head -c 60000 "$T"; [ "$(wc -c < "$T")" -le 60000 ] || { echo; echo "(... cut ...)"; tail -c 20000 "$T"; }; }
if [ -s "$NOW" ]; then { cat "$NOW"; echo; echo "(the box was switched off, or RetroArch was stopped, during this one)"; } >> "$LOG"; fi
rm -f "$NOW"
if [ -f "$LOG" ] && [ "$(wc -c < "$LOG")" -gt 600000 ]; then tail -c 300000 "$LOG" > "$T" && cat "$T" > "$LOG"; fi
{ echo; echo "=== start $(date '+%Y-%m-%d %H:%M:%S')"; } > "$T"
( S=0
  while kill -0 $$ && [ -e "$T" ]; do
      sleep 4; N=$(wc -c < "$T") || exit
      [ "$N" -le 3000000 ] || : > "$T"                              # a program that never stops logging must not fill the memory
      if [ "$N" != "$S" ] && [ "$S" -le 60000 ]; then part > "$NOW"; S=$N; fi
  done ) > /dev/null 2>&1 < /dev/null &
SIDE=$!
"$@" >> "$T" 2>&1
RC=$?
kill "$SIDE" 2>/dev/null
echo "=== end, exit code $RC" >> "$T"
part >> "$LOG"; rm -f "$T" "$NOW"
exit "$RC"
