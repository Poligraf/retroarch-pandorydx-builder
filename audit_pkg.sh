#!/bin/sh
# Pandory DX package audit. Usage: sh audit_pkg.sh <game>.zip   (exit 0 = clean, 1 = problems)
Z="$1"; [ -f "$Z" ] || { echo "usage: $0 game.zip"; exit 2; }
BAD=0
bad() { echo "FAIL: $*"; BAD=1; }
T=$(mktemp -d) || exit 2
unzip -q "$Z" -d "$T" || { echo "FAIL: cannot unzip"; exit 1; }
cd "$T" || exit 2
# 1. one wrapper folder holding pandory/ and roms_pandory/
[ "$(ls | wc -l)" -eq 1 ] || bad "zip must have exactly one top folder (the <game> wrapper)"
W=$(ls | head -1)
case "$W" in
  pandory|roms_pandory) bad "no <game> wrapper folder: pandory/ and roms_pandory/ are at the top of the zip";;   # (the rest is checked from here)
  *) cd "$W" 2>/dev/null || exit 1;;
esac
[ -d pandory ] || bad "no pandory/ folder"
[ -d roms_pandory/scripts ] || bad "no roms_pandory/scripts/ folder"
G=$(cd pandory 2>/dev/null && ls -d */ 2>/dev/null | head -1 | tr -d /)   # (the first folder in pandory/)
[ -n "$G" ] || bad "pandory/ holds no game folder"
# 2. launchers: present, executable, LF endings, valid sh syntax, point at the right folder
NL=0
for S in roms_pandory/scripts/*.sh; do
  [ -f "$S" ] || continue; NL=$((NL+1))
  [ -x "$S" ] || bad "$S is not executable (mode 755)"
  head -1 "$S" | grep -q '^#!/bin/sh' || bad "$S: first line must be #!/bin/sh"
  grep -q "$(printf '\r')" "$S" && bad "$S has CRLF line endings"
  sh -n "$S" 2>/dev/null || bad "$S: sh -n syntax error"
  grep -q "pandory/$G" "$S" || echo "note: $S does not mention pandory/$G (ok only for a different folder name)"
done
[ "$NL" -gt 0 ] || bad "no launcher .sh in roms_pandory/scripts"
# 3. every ELF executable has a launcher that names it
find pandory -maxdepth 3 -type f -not -path '*/libs/*' -not -name '*.so*' | while IFS= read -r F; do
  if head -c4 "$F" | grep -q 'ELF'; then
    B=$(basename "$F")
    [ -x "$F" ] || echo "FAIL: $F is an ELF binary but not executable"
    grep -qF "$B" roms_pandory/scripts/*.sh 2>/dev/null || echo "FAIL: executable '$B' is named by no launcher"
  fi
done > /tmp/audit_elf.txt
cat /tmp/audit_elf.txt; grep -q FAIL /tmp/audit_elf.txt && BAD=1; rm -f /tmp/audit_elf.txt
# 4. docs + licences
ls pandory/"$G"/README* >/dev/null 2>&1 || bad "no README in pandory/$G"
[ -d pandory/"$G"/licenses ] || [ -f pandory/"$G"/LICENSE* ] || echo "warn: no licenses/ or LICENSE shipped"
# 5. leftovers from test runs
L=$(find . \( -iname '*.log' -o -iname 'controls.ini' -o -iname 'CGLog.html' -o -name '*.orig' -o -name '*.rej' -o -name '.DS_Store' -o -iname 'Thumbs.db' -o -name '__MACOSX' \) | head)
[ -z "$L" ] || bad "test leftovers: $L"
# 6. machine-specific paths baked in
find pandory -maxdepth 3 -type f -not -name '*.so*' | while IFS= read -r F; do
  head -c4 "$F" | grep -q 'ELF' && strings "$F" 2>/dev/null | grep -qE '^/(home/claude|tmp/|mnt/user-data|root/)' \
    && echo "FAIL: $F contains a build-machine path (run arm-linux-gnueabihf-strip on it)"
done > /tmp/audit_path.txt
cat /tmp/audit_path.txt; grep -q FAIL /tmp/audit_path.txt && BAD=1; rm -f /tmp/audit_path.txt
# 7. names
case "$(basename "$Z")" in *" "*|*%*|*[A-Z]*) bad "zip file name must be lowercase without spaces/%20";; esac
rm -rf "$T"
[ $BAD -eq 0 ] && echo "AUDIT OK: $Z" || echo "AUDIT FAILED: $Z"
exit $BAD
