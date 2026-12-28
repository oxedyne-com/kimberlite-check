#!/bin/bash
# Does the one line install Ore on this computer, does the guide's quick start run, and does the other line take it off again?
# For a computer, or an account, that has no Ore: it installs into this home, and stops where it finds one there.
#
#	check/installed.sh [<address>]	the address the installer is under, https://oxedyne.com/ore by default
#
# One line a row, and exit 0 only when every row holds. Written for a Mac's own bash 3.2.
set -uo pipefail

from=${1:-https://oxedyne.com/ore}
watch_s=100		# a step is taken at most once a minute
bin=$HOME/.local/bin ore=$HOME/.local/bin/ore conf=${XDG_CONFIG_HOME:-$HOME/.config}
wanted="installs found start watched undo undone spoiled short other again removed kept before"
for f in "$ore" "$conf/ore" "$conf/oxedyne/ore" "$HOME/letters"; do [ ! -e "$f" ] || { echo "$f is there, so this is no place to try the installer."; exit 2; }; done
w=$(mktemp -d); told=$w/told; : > "$told"
trap 'rm -rf "$w"' EXIT

pass() { echo "ok   $*" | tee -a "$told"; }
no() { echo "RED  $*" | tr '\n' ' ' | cut -c1-700 | tee -a "$told"; echo; }
# new <command>	in a new terminal's shell, which reads its start file and knows nothing of this one
new() { env -u BASH_ENV PATH=/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin "$SHELL" -i -c "$1" 2>&1 < /dev/null | grep -v 'job control\|terminal process group'; }
# line [<argument>]	the installer as it is typed, by a pipe
line() { curl -fsSL "$from/install.sh" | ORE_FROM=$from sh -s -- "$@" 2>&1; }
sum() { cksum < "$1"; }
starts() { local f; for f in "$HOME"/.zshrc "$HOME"/.bashrc "$HOME"/.bash_profile "$HOME"/.bash_login "$HOME"/.profile; do [ ! -e "$f" ] || LC_ALL=C awk 1 "$f"; done; }	# awk ends each last line
starts > "$w/starts"

# The line, then what it says to type.
out=$(line); rc=$?
[ $rc = 0 ] && [ -x "$ore" ] && pass "installs: $(echo "$out" | head -1)" || no "installs: exit $rc: $out"
out=$(new "ore --version")
case $out in "ore "[0-9]*) pass "found: a new terminal answers $out";; *) no "found: $out";; esac

# The guide's quick start.
out=$(new "mkdir ~/letters && cd ~/letters && ore init . && echo 'Dear Mary, the apples are ripe.' > letter.txt && ore mark start")
echo "$out" | grep -q '^mark "start" is' && pass "start: the folder is under Ore, with its first mark" || no "start: $out"
service=; watcher=
if [ "$(uname -s)" = Linux ] && systemctl --user show-environment > /dev/null 2>&1; then
	out=$(new "cd ~/letters && ore watch --always"); service=1
	systemctl --user is-active --quiet ore-watch.service || { echo "The service does not run: $out" > "$w/watch.out"; }
else
	(cd "$HOME/letters" && exec "$ore" watch > "$w/watch.out" 2>&1 < /dev/null) & watcher=$!
fi
sleep 3
echo 'Come on Monday.' >> "$HOME/letters/letter.txt"
end=$((SECONDS + watch_s)); seen=
until [ -n "$seen" ] || [ $SECONDS -ge $end ]; do sleep 2; new "cd ~/letters && ore status" | grep -q '^watched; [^n]' && seen=1; done
# By itself: a step that a command took says "captured" as it answers.
out=$(new "cd ~/letters && ore undo ls")
echo "$out" | grep -q '^1 .*edited letter.txt' && ! echo "$out" | grep -q '^captured [0-9]' \
	&& pass "watched: ${service:+the service }${watcher:+the window }took the step by itself" || no "watched: $out $(cat "$w/watch.out" 2> /dev/null)"
out=$(new "cd ~/letters && ore undo 1 && cat letter.txt")
[ "$(cat "$HOME/letters/letter.txt")" = "Dear Mary, the apples are ripe." ] && pass "undo: ore undo 1 took the line out" || no "undo: $out"
out=$(new "cd ~/letters && ore undo")
grep -q '^ok *undo:' "$told" && grep -q Monday "$HOME/letters/letter.txt" && pass "undone: ore undo put it back" || no "undone: $out"

# What must be refused, each with the program that is there left as it is.
was=$(sum "$ore") prog=$(curl -fsSL "$from/install.sh" | sed -n "s/^$([ "$(uname -s)" = Darwin ] && echo macos_arm64 || echo linux_x86_64)=\"\([^ ]*\) .*/\1/p")
mkdir -p "$w/bad"; curl -fsSL "$from/install.sh" -o "$w/bad/install.sh"; curl -fsSL "$from/$prog" -o "$w/bad/$prog"
printf X | dd of="$w/bad/$prog" bs=1 seek=100000 conv=notrunc 2> /dev/null
out=$(ORE_FROM=file://$w/bad sh "$w/bad/install.sh" 2>&1); rc=$?
[ $rc = 1 ] && [ "$(sum "$ore")" = "$was" ] && echo "$out" | grep -q 'Nothing was installed' && pass "spoiled: a changed download is refused: $out" || no "spoiled: exit $rc: $out"
cut_at=$(($(wc -c < "$w/bad/install.sh") - 12)); head -c $cut_at "$w/bad/install.sh" > "$w/cut.sh"
out=$(ORE_FROM=$from sh "$w/cut.sh" 2>&1)
[ "$(sum "$ore")" = "$was" ] && ! echo "$out" | grep -q Installed && pass "short: a script cut short installs nothing" || no "short: $out"
mv "$ore" "$w/ore"; printf '#!/bin/sh\necho another thing\n' > "$ore"; chmod 755 "$ore"
out=$(line); rc=$?
line --remove > /dev/null; rc2=$?
[ $rc$rc2 = 11 ] && grep -q 'another thing' "$ore" && pass "other: another program of that name is left alone" || no "other: exit $rc and $rc2: $out"
mv -f "$w/ore" "$ore"
out=$(line); rc=$?
n=$(starts | grep -c 'installer of Ore')
[ $rc = 0 ] && [ "$n" = 1 ] && { [ -z "$service" ] || systemctl --user is-active --quiet ore-watch.service; } \
	&& pass "again: the line run again updates it, with one line in the start file" || no "again: exit $rc, $n lines: $out"

# The other line. The history is asked of a copy of the program kept aside.
cp "$ore" "$w/kept"; [ -z "$watcher" ] || { kill "$watcher"; wait "$watcher"; } 2> /dev/null
was=$(cd "$HOME/letters" && "$w/kept" undo ls | wc -l)
out=$(line --remove); rc=$?
left=$(ls "$ore" "$HOME/.config/systemd/user/ore-watch.service" "$HOME/.config/systemd/user/ore-step.slice" 2> /dev/null)
[ $rc = 0 ] && [ -z "$left" ] && ! systemctl --user is-active --quiet ore-watch.service 2> /dev/null && pass "removed: nothing of it is left" || no "removed: exit $rc, left: $left: $out"
starts | cmp -s - "$w/starts" && pass "before: the start files are what they were" || no "before: $(starts | diff - "$w/starts")"
now=$(cd "$HOME/letters" && "$w/kept" undo ls | wc -l)
[ "$was" -gt 1 ] && [ "$was" = "$now" ] && grep -q Monday "$HOME/letters/letter.txt" && pass "kept: the folder's history is whole, $((now)) lines of it" || no "kept: $was lines, then $now"

for r in $wanted; do n=$(grep -c "^[okRED]*  *$r:" "$told"); [ "$n" = 1 ] || no "$r: told $n times, not once"; done
! grep -q '^RED' "$told"
