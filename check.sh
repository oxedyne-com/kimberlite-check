#!/usr/bin/env bash
# One part of the check that Kimberlite installs from its public address and can be used, run as an ordinary user in Linux.
#
#	check.sh install			installs it from its public address, with no account, and keeps what it said
#	check.sh installed			what it said is what a user in WSL is to read, and Kimberlite answers
#	check.sh answers			Kimberlite answers, within 30 s
#	check.sh ask <wanted> <command>		a daimon runs the command, and <wanted> is a line of its reply
#	check.sh terminal			a terminal opens, and its shell runs what is typed
set -uo pipefail

version=2
site=https://daimond.oxedyne.com
model=http://127.0.0.1:8765/v1/chat/completions	# where model.py listens
running="Kimberlite is running, and starts again whenever you sign in to Windows."
here=$(cd "$(dirname "$0")" && pwd)
daimond=~/.local/bin/daimond
part=${1:-}
cd ~ || exit 1

say() { echo "check.sh $version, $part: $*"; }
fault() {	# GitHub shows such a line to anybody, and the log to nobody without a sign-in
	local w=${*//'%'/%25}
	w=${w//$'\r'/}
	echo "::error title=$part::${w//$'\n'/%0A}"
	exit 1
}

install() {
	rc="no installer ran"	# not local, as it is read once this has returned
	rm -f install.rc
	trap 'echo "$rc" > install.rc' EXIT	# last of all, however this ends, as the workflow waits for it
	curl -sSf --max-time 120 -O "$site/kimberlite.sh" -O "$site/kimberlite.sh.sha256" || fault "The installer could not be fetched from $site."
	sha256sum -c kimberlite.sh.sha256 > /dev/null 2>&1 || fault "The installer is not the file its sum names."
	echo "::notice title=installer::$(cut -d' ' -f1 kimberlite.sh.sha256)"
	timeout 180 bash kimberlite.sh --gateway http://127.0.0.1:9 --local "$model" --name check < /dev/null > install.out 2>&1	# fixed: 9, where nothing listens, so it pairs with nobody
	rc=$?
	say "the installer ended with $rc"
}

installed() {
	local rc said
	rc=$(cat install.rc) said=$(cat install.out)
	[ "$rc" = 1 ] || fault "The installer ended with \"$rc\", not 1. It said: $said"
	grep -qxF "$running" <<< "$said" || fault "The installer did not say \"$running\" It said: $said"
	! grep -q "^Until you next sign in" <<< "$said" || fault "The program that keeps Linux up did not start. The installer said: $said"
	[[ $(tail -1 <<< "$said") == "Not paired yet."* ]] || fault "The installer did not end with \"Not paired yet.\" It said: $said"
}

answers() {
	local end=$((SECONDS + 30)) why
	until why=$(timeout 5 "$daimond" list 2>&1); do
		[ $SECONDS -lt $end ] || fault "\"daimond list\" had no answer in 30 s: $why"
		sleep 1
	done
}

ask() {
	local wanted=$1 command=$2 end=$((SECONDS + 10)) said rc
	cd "$(mktemp -d ~/ask.XXXXXX)" || fault "No folder could be made."
	python3 "$here/model.py" > model.out 2>&1 & m=$!
	trap 'kill "$m" 2> /dev/null' EXIT
	until [ -s model.out ]; do [ $SECONDS -lt $end ] || break; sleep 0.1; done
	grep -q listens model.out || fault "The stand-in model did not start: $(tail -1 model.out)"
	said=$(timeout 90 "$daimond" new -p "RUN: $command" 2>&1 < /dev/null); rc=$?
	[ $rc = 0 ] && sed 's/\r$//; s/␍$//' <<< "$said" | grep -qxF -- "$wanted" || fault "\"$command\" was to give \"$wanted\". It ended with $rc and gave: $said"
	say "a daimon ran \"$command\" and gave \"$wanted\""
}

terminal() {
	local end=$((SECONDS + 30)) rc
	drawn() { until grep -q "$1" term.out || [ $SECONDS -ge $end ]; do sleep 0.1; done; }
	: > term.out
	{	# typed only once something is drawn, as entering the terminal may drop what was typed before
		drawn . && printf 'echo up-$((40+2))\r'
		drawn up-42 && printf '\035'
	} | timeout 40 script -qefc "stty cols 80 rows 24; exec $daimond term check" /dev/null > term.out 2>&1
	rc=${PIPESTATUS[1]}
	[ "$rc" = 0 ] && grep -q up-42 term.out || fault "The shell was to draw up-42. It ended with $rc and drew: $(tail -c 600 term.out | tr -cd '[:print:]\n')"
	say "a shell ran what was typed"
}

case $part in
install)	install;;
installed)	installed; answers; say "the installer said what it should";;
answers)	answers; say "Kimberlite answers";;
ask)		[ $# = 3 ] || fault "ask needs the wanted line and the command."; answers; ask "$2" "$3";;
terminal)	answers; terminal;;
-v)		echo "check.sh $version";;
*)		sed -n '4,8p' "$0"; exit 2;;
esac
