#!/bin/bash
# One part of the check that Kimberlite installs and works on a real Mac, for the Mac's own bash 3.2 and tools. mac.conf names the installer.
#
#	mac.sh ready | install | runs | whose | command | memory | terminal | crash | browser | update | library | log | end
#
# Each row is told as one of: ok, it holds; saw, a fact with no right answer; unshown, this computer cannot show it, and why;
# RED, with what was got. A row that a part names and does not tell is RED too, so nothing passes that did not run.
set -uo pipefail

version=3
part=${1:-}
here=$(cd "$(dirname "$0")" && pwd)
own=/usr/bin:/bin:/usr/sbin:/sbin		# the Mac's own programs alone, with which the installer is run
export PATH=${TRY_PATH:-/opt/homebrew/bin:$own}	# TRY_PATH is for a trial on another system
url='' sum='' red=no
. "$here/mac.conf"
W=$HOME/kimberlite-check			# what the parts leave for each other
bin=$HOME/.local/bin lib=$HOME/.local/lib/oxedyne/daimond cfg=$HOME/.config/oxedyne/daimond/kimberlite.jdat
data=$HOME/.local/share/oxedyne/daimond sock=$HOME/.local/share/oxedyne/daimond/run/kimberlite.sock
label=com.oxedyne.kimberlite gui=gui/$(id -u)
plist=$HOME/Library/LaunchAgents/$label.plist log=$HOME/Library/Logs/Kimberlite.log
site=http://127.0.0.1:8765			# where model.py listens
running="Kimberlite is running, and starts again whenever you log in."
wanted='' told=$W/told.$part
mkdir -p "$W/chat" && cd "$W/chat" || exit 1	# a chat works in the folder it is started from

tr() { LC_ALL=C command tr "$@"; }	# else a Mac's own stops at a byte that is no letter
cut() { LC_ALL=C command cut "$@"; }
# What a row says is one line, cut to 600 bytes.
row() { local s=$1 id=$2; shift 2; printf '%s\t%s\t%s\n' "$s" "$id" "$(printf %s "$*" | tr '\n\r\t' '   ' | cut -c1-600)" >> "$told"; }
ok() { row ok "$@"; }
saw() { row saw "$@"; }
unshown() { row unshown "$@"; }
bad() { row RED "$@"; }
rows() { wanted="$*"; : > "$told"; trap finish EXIT; }
finish() {	# GitHub shows such a line to anybody, and the log to nobody without a sign-in
	local id n good red=
	trap - EXIT
	model_off
	for id in $wanted; do
		n=$(cut -f2 "$told" | grep -cx "$id")
		[ "$n" = 1 ] || bad "$id" "It was told $n times, not once: the part ended before it, or is wrong."
	done
	cat "$told"
	good=$(grep -v '^RED' "$told") red=$(grep '^RED' "$told")
	[ -z "$good" ] || annotate notice "$good"
	[ -z "$red" ] || { annotate error "$red"; exit 1; }
	exit 0
}
annotate() { printf '::%s title=%s::%s\n' "$1" "$part" "$(printf %s "$2" | perl -0pe 's/%/%25/g; s/\r//g; s/\n/%0A/g')"; }
fault() { annotate error "$*"; exit 1; }

# A Mac has no timeout. Ends the program's whole group after so many seconds, with 124.
bound() {
	perl -e 'my $t = shift; my $p = fork; if (!$p) { setpgrp(0, 0); exec @ARGV or exit 127 }
		$SIG{ALRM} = sub { kill "KILL", -$p; waitpid $p, 0; exit 124 }; alarm $t; waitpid $p, 0;
		exit($? & 127 ? 128 + ($? & 127) : $? >> 8)' "$@"
}
# seat <seconds> <file> <command>...	runs it with a terminal of its own, as the user has and a step has not, its words in the file
seat() {
	local t=$1 out=$2; shift 2
	rm -f "$out" "$out.rc"
	bound "$t" script -q /dev/null /bin/bash -c 'o=$1; shift; "$@" > "$o" 2>&1 < /dev/null; echo $? > "$o.rc"' seat "$out" "$@" < /dev/null > /dev/null 2>&1
	touch "$out"
	[ -s "$out.rc" ] || { echo "(no end in $t s)" >> "$out"; return 124; }
	return "$(cat "$out.rc")"
}
until_s() { local end=$((SECONDS + $1)); shift; until "$@"; do [ $SECONDS -lt $end ] || return 1; sleep 0.5; done; }
number() { case ${1:-} in ''|*[!0-9]*) return 1;; esac; }
alive() { number "${1:-}" && kill -0 "$1" 2> /dev/null; }
gone() { number "${1:-}" && ! kill -0 "$1" 2> /dev/null; }	# no number is not an end
ms() { perl -MTime::HiRes=time -e 'print int(time * 1000)'; }
service() { launchctl print "$gui/$label" 2> /dev/null | awk '$1 == "pid" && $2 == "=" { print $3; exit }'; }
lists() { seat 10 "$W/list" "$bin/daimond" list; }
model_on() {
	python3 "$here/model.py" > "$W/model.out" 2>&1 & model=$!
	until_s 10 grep -q listens "$W/model.out" || bad "$1" "The stand-in model did not start: $(tail -1 "$W/model.out")"
}
model_off() { [ -z "${model:-}" ] || kill "$model" 2> /dev/null; model=; }
# ask <file> <prompt>	a daimon's whole answer, in the file
ask() { seat 90 "$1" "$bin/daimond" new -p "$2"; }
# holds <row> <wanted line> <command> <words>	a daimon runs the command, and the line is one of its answer
holds() {
	ask "$W/$1" "RUN: $3" && grep -qxF -- "$2" "$W/$1" && ok "$1" "$4" || bad "$1" "\"$3\" was to give \"$2\", and gave: $(cat "$W/$1")"
}
# tell <text> [<card>]	what the user says to $chat, and what stands in it
tell() { seat 15 "$W/tell" python3 "$here/peer.py" "$sock" say "$chat" "$@"; }
events() { seat 20 "$W/events" "$bin/daimond" --script "$chat"; }
shows() { events; grep -qF -- "$1" "$W/events"; }
# ten <command>...	how many ms it takes, asked ten times over, its last words in $W/ten
ten() {
	local n t
	t=$(ms); for n in 1 2 3 4 5 6 7 8 9 10; do "$@" > "$W/ten" 2>&1 || { echo none; return; }; done
	echo $((($(ms) - t) / 10))
}
# give <file> <option>...	runs an installer as the user does, with the Mac's own programs alone and in its own bash
give() {
	local f=$1 out=$2; shift 2
	LANG=en_US.UTF-8 PATH=${TRY_PATH:-$own} seat 240 "$out" /bin/bash "$f" --gateway http://127.0.0.1:9 --local "$site/v1/chat/completions" --name check	# fixed: 9, where nothing listens, so it pairs with nobody
}
came_up() { grep -qxF "$running" "$1" && [ "$(tail -1 "$1" | cut -c1-15)" = "Not paired yet." ]; }

ready() {	# red here says nothing of Kimberlite
	local up=$$ line=
	[ "$(uname -sm)" = "Darwin arm64" ] || fault "This is no Mac with Apple's own chip: $(uname -sm)"
	[ -n "$url" ] && [ -n "$sum" ] || fault "mac.conf names no installer."
	case $BASH_VERSION in 3.2.*) ;; *) fault "This bash is $BASH_VERSION, not the Mac's own 3.2.";; esac
	launchctl print "$gui" > /dev/null 2>&1 || fault "Nobody is signed in at this Mac's screen, so launchd has no $gui."
	[ -x "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" ] || fault "Chrome is not in /Applications."
	command -v python3 > /dev/null || fault "There is no python3."
	command -v tmux > /dev/null || HOMEBREW_NO_AUTO_UPDATE=1 bound 240 brew install tmux > "$W/brew" 2>&1 || fault "tmux could not be installed: $(tail -5 "$W/brew")"
	while number "$up" && [ "$up" -gt 0 ]; do
		line="$line < $(ps -o pid=,tty=,ucomm= -p "$up" | tr -s ' ')"
		[ "$up" != 1 ] || break
		up=$(ps -o ppid= -p "$up" | tr -d ' ')
	done
	annotate notice "macOS $(sw_vers -productVersion), bash $BASH_VERSION, $(tmux -V), $(csrutil status 2>&1 | head -1) Gatekeeper: $(spctl --status 2>&1 | head -1). This step's line:$line"
}

install() {
	local f=$W/kimberlite-mac.sh said x
	rows M01 M02 M03 M04 M05 M06 M07
	[ ! -e "$cfg" ] && [ ! -e "$bin/kimberlite" ] || { bad M02 "Kimberlite was here before it was installed."; return; }
	curl -sSf --max-time 180 -o "$f" "$url" 2> "$W/curl" || { bad M02 "The installer could not be fetched: $(cat "$W/curl")"; return; }
	[ "$(shasum -a 256 "$f" | cut -d' ' -f1)" = "$sum" ] || { bad M02 "The installer is not the file mac.conf names: $(shasum -a 256 "$f")"; return; }
	x=$(PATH=${TRY_PATH:-$own} command -v timeout flock)
	give "$f" "$W/install.out"; said=$(cat "$W/install.out")
	came_up "$W/install.out" && ok M02 "The installer ran in bash $BASH_VERSION with the Mac's own programs, and ended as it should." || bad M02 "The installer said: $said"
	[ -z "$x" ] && came_up "$W/install.out" && ok M03 "This Mac has no timeout and no flock, and perl $(/usr/bin/perl -e 'printf "%vd", $^V') stood for both." || bad M03 "Found: [$x]. The installer said: $said"
	x=
	grep -q '^[[:space:]]*"browser":.*"/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",' "$cfg" || x="$x browser"
	grep -q '^[[:space:]]*"pdf_bin":.*"/opt/homebrew/bin",' "$cfg" || x="$x pdf_bin"
	grep -q '^[[:space:]]*"PATH":.*:/opt/homebrew/bin:.*:/sbin",' "$cfg" || x="$x PATH"
	grep -q '^[[:space:]]*"source":.*"local",' "$cfg" || x="$x source"
	grep -qF "\"$site/v1/chat/completions\"" "$cfg" || x="$x url"
	[ -s "$cfg" ] && [ -z "$x" ] && ok M04 "The configuration has the lines that the Mac's own sed was to write." || bad M04 "Not as it should be in the configuration:${x:- it is not there}"
	x=
	for b in "$bin/kimberlite" "$bin/daimond"; do codesign --verify --strict "$b" > "$W/sign" 2>&1 && codesign -dv "$b" 2>&1 | grep -q 'Signature=adhoc' || x="$x $b: $(cat "$W/sign") $(codesign -dv "$b" 2>&1)"; done
	[ -z "$x" ] && ok M05 "Both programs have a signature that holds, made with no account." || bad M05 "$x"
	x=
	for b in "$f" "$bin/kimberlite" "$bin/daimond"; do
		[ -s "$b" ] || x="$x $b is not there."
		! xattr -p com.apple.quarantine "$b" > /dev/null 2>&1 || x="$x $b is marked as downloaded."
	done
	if [ -n "$x" ]; then bad M01 "$x"; else ok M01 "Neither the file fetched by curl nor the programs unpacked from it are marked as downloaded."; fi
	case "$(spctl --status 2>&1)" in
	*enabled*)	came_up "$W/install.out" && ok M06 "Gatekeeper is on, and it let both programs run." || bad M06 "Gatekeeper is on, and Kimberlite did not come up. Of kimberlite it says: $(spctl -a -vv "$bin/kimberlite" 2>&1)";;
	*)		unshown M06 "Gatekeeper is off on this computer: $(spctl --status 2>&1)";;
	esac
	if ! arch -x86_64 /usr/bin/true 2> /dev/null; then unshown M07 "This Mac has no Rosetta."
	else x="$(arch -x86_64 /usr/bin/uname -m) $(arch -x86_64 /usr/sbin/sysctl -n hw.optional.arm64 2>&1)"
		[ "$x" = "x86_64 1" ] && ok M07 "Under Rosetta uname says x86_64, and sysctl still tells Apple's chip." || bad M07 "Under Rosetta uname and sysctl say: $x, not x86_64 1."
	fi
	[ "$red" != yes ] || launchctl bootout "$gui/$label"
}

runs() {
	local n
	rows M10 M11 M12 M13
	model_on M11
	n=$(service)
	until_s 30 lists && number "$n" && ok M10 "launchd runs Kimberlite as process $n, and it answers." || bad M10 "launchd's process is [$n], and daimond list says: $(cat "$W/list")"
	holds M11 4096 'ulimit -Sn' "A command of a daimon's may open 4096 files."
	ask "$W/M12" 'RUN: echo "LANG=[${LANG:-}] LC_ALL=[${LC_ALL:-}] $(locale charmap)"' && grep -q '^LANG=' "$W/M12" && saw M12 "A command of a daimon's has $(grep '^LANG=' "$W/M12")" || bad M12 "It gave: $(cat "$W/M12")"
	n=$(bound 20 sudo -n sfltool dumpbtm 2>&1 | grep -B 12 -A 6 -F "$label" | grep -E 'Name|Disposition|Identifier' | tr -s ' ')
	[ -n "$n" ] && saw M13 "Login Items has it as: $n" || unshown M13 "sfltool did not list it, so the name that a user reads in Login Items is not known."
}

# is <row> <who> <what> [<seconds>]	who Kimberlite took the caller for, from the words in <row>.who: the user, a script or a daimon
is() {
	local f=$W/$1.who as= why
	until_s "${4:-15}" test -s "$f"
	why=$(cat "$f" 2> /dev/null)
	case $why in
	*"speaks as that chat's daimon"*)		as=daimon;;
	*"speaks as a script"*)				as=script;;
	*'is not a frame this program takes.'*)		as=user;;
	esac
	[ "$as" = "$2" ] && ok "$1" "$3 is taken for: $as. It said: $why" || bad "$1" "$3 was to be taken for: $2, and was for: ${as:-nobody}. It said: $why"
}
whose() {
	local clean="env -i PATH=$PATH /bin/sh $W/who.sh"
	rows M20 M21 M22 M23 M24 M25 M26 M27 M28 M29
	model_on M21
	rm -f "$W"/M2?.who
	# Written aside first, so that a file that is there is whole.
	printf 'python3 "%s" "%s" who > "$1.part" 2>&1\nmv "$1.part" "$1"\n' "$here/peer.py" "$sock" > "$W/who.sh"
	seat 20 "$W/M20" /bin/sh "$W/who.sh" "$W/M20.who";						is M20 user "A program in a terminal"
	ask "$W/M21" "RUN: /bin/sh $W/who.sh $W/M21.who";						is M21 daimon "A daimon's command"
	ask "$W/M22" "RUN: perl -MPOSIX -e 'fork and exit; setsid; fork and exit; exec @ARGV' $clean $W/M22.who; sleep 5"
													is M22 daimon "A daimon's command that left its parents, its marks and its terminal"
	ask "$W/M23" "RUN: tmux -L check-his-not new-session -d 'exec $clean $W/M23.who'; sleep 5";	is M23 daimon "A shell in a tmux that a daimon started"
	bound 20 /bin/sh "$W/who.sh" "$W/M24.who" < /dev/null > /dev/null 2>&1;				is M24 daimon "A program with no terminal above it, as an editor opened from the Dock"
	seat 20 "$W/M25" tmux -L check-his new-session -d "/bin/sh $W/who.sh $W/M25.who; sleep 60";		is M25 user "A shell in the user's own tmux"
	seat 30 "$W/M26" env TERM=xterm /usr/bin/vim -u NONE -N --not-a-term -c 'if !has("job") | cquit | endif' \
		-c "call job_start(['/bin/sh', '$W/who.sh', '$W/M26.who'])" -c 'sleep 5' -c 'qa!';	is M26 script "A job of Vim's, in a terminal"
	# What a Mac with its protection on shows of tmux cannot be seen where that is off.
	case "$(csrutil status 2>&1)" in
	*enabled*)	ps -E -ww -o command= -p "$(tmux -L check-his display-message -p '#{pid}')" 2>&1 | grep -q ' PATH=' && ok M27 "With the Mac's protection on, ps shows the environment of Homebrew's tmux." || bad M27 "With the Mac's protection on, ps does not show the environment of Homebrew's tmux.";;
	*)		unshown M27 "The Mac's protection is off here, so ps shows every program's environment. Homebrew's tmux is signed with: $(codesign -d --verbose=2 "$(command -v tmux)" 2>&1 | grep -o 'flags=[^ ]*')";;
	esac
	printf '#!/bin/sh\n/bin/sh "%s" "%s"\n' "$W/who.sh" "$W/M28.who" > "$W/who.command"; chmod +x "$W/who.command"
	open -a Terminal "$W/who.command" > "$W/open" 2>&1
	if until_s 45 test -s "$W/M28.who"; then is M28 user "A program in a window of Terminal"; else unshown M28 "No window of Terminal ran a program here in 45 s: $(cat "$W/open")"; fi
	nc -z 127.0.0.1 22 2> /dev/null || { sudo -n launchctl load -w /System/Library/LaunchDaemons/ssh.plist > "$W/sshd" 2>&1; touch "$W/sshd.ours"; }
	mkdir -p -m 700 ~/.ssh; rm -f "$W/key" "$W/key.pub"
	ssh-keygen -q -t ed25519 -N '' -C kimberlite-check -f "$W/key" && cat "$W/key.pub" >> ~/.ssh/authorized_keys
	bound 40 ssh -tt -F /dev/null -i "$W/key" -o BatchMode=yes -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null 127.0.0.1 /bin/sh "$W/who.sh" "$W/M29.who" < /dev/null > "$W/ssh" 2>&1
	if [ -s "$W/M29.who" ]; then is M29 user "A program run over ssh, with a terminal"; else unshown M29 "This Mac could not be reached by ssh: $(tail -3 "$W/ssh")"; fi
}

leads() { [ "$(ps -o pgid= -p "$1" 2> /dev/null | tr -d ' ')" = "$1" ]; }
# stops <row> <the child's command> <what holds of the child before the stop> <words>	a stop of a chat ends its command and the child that it started
stops() {
	local up kid n
	rm -f "$W"/long.*
	printf 'echo "$KIMBERLITE_CHAT" > "%s"\n%s & echo $! > "%s"\necho $$ > "%s"\nwait\n' "$W/long.chat" "$2" "$W/long.kid" "$W/long.up" > "$W/long.sh"
	seat 90 "$W/$1" "$bin/daimond" new -p "RUN: /bin/sh $W/long.sh" & n=$!
	until_s 30 test -s "$W/long.up"; up=$(cat "$W/long.up" 2> /dev/null) kid=$(cat "$W/long.kid" 2> /dev/null)
	if ! alive "$up" || ! until_s 5 "$3" "$kid"; then bad "$1" "The command to be stopped did not start: $(cat "$W/$1" 2> /dev/null)"
	else
		seat 15 "$W/stop" python3 "$here/peer.py" "$sock" stop "$(cat "$W/long.chat")"
		until_s 15 gone "$up" && until_s 15 gone "$kid" && ok "$1" "$4" || bad "$1" "15 s after a stop, of the command $up and its child $kid there still runs: $(ps -o pid=,ppid=,pgid=,command= -p "$up,$kid"). The stop said: $(cat "$W/stop")"
	fi
	wait "$n" 2> /dev/null
}
command_() {
	local n t got
	rows M30 M31 M32 M33 M34 M37
	model_on M30
	holds M30 42 'echo $((6*7)) > made; cat made' "A daimon ran a command, wrote a file and read it."
	stops M31 'sleep 3600' alive "A stop ended a command and the program it had started."
	stops M37 "perl -e 'setpgrp(0, 0); exec @ARGV' sleep 3600" leads "A stop ended a command and the program it had started, which led a group of its own."
	got=$(perl -e '$p = fork; if (!$p) { setpgrp(0, 0); exit 0 } select undef, undef, undef, 0.5; print kill(0, -$p) ? "taken" : "$!"; waitpid $p, 0')
	[ "$got" = "Operation not permitted" ] && ok M32 "A signal to a group whose one process has ended and is not waited for is answered: $got. Kimberlite's own use of it is not tried." || bad M32 "It is answered: [$got], not Operation not permitted."
	t=$(ten ps -A -o pid= -o ppid= -o pgid= -o tty= -o lstart= -o state=) n=$(wc -l < "$W/ten" | tr -d ' ')
	number "$t" && [ "$n" -gt 20 ] && saw M33 "To list $n processes takes ps $t ms." || bad M33 "ps listed: $(head -3 "$W/ten")"
	ask "$W/M34" 'CALL: serve1 run {"command":"python3 -m http.server --bind $HOST $PORT","serve":true}'
	got=$(grep -oE '127\.0\.0\.1:[0-9]+' "$W/M34" | head -1)
	[ -n "$got" ] && curl -sf --max-time 5 "http://$got/" > /dev/null && ok M34 "A test server's port was found by lsof, and it answers at $got." || bad M34 "The address of a test server was [$got]. The answer was: $(cat "$W/M34")"
}

# Heavy commands are held to the Mac's own word for its memory. The part stands before the crash, whose next start would end its commands.
memory() {
	local one two map half n said chat press
	rows M35 M36 M38 M39
	model_on M35
	rm -f "$W"/held.*
	# Holds 700 MB that do not compress, or the file it is given, mapped and read.
	cat > "$W/fill.py" <<-'P'
		import mmap, os, sys, time
		if len(sys.argv) > 2:
		    with open(sys.argv[2], "rb") as f:
		        held = mmap.mmap(f.fileno(), 0, access=mmap.ACCESS_READ)
		    held[::4096]
		else:
		    held = bytearray(os.urandom(1 << 20)) * 700
		open(sys.argv[1] + ".chat", "w").write(os.environ.get("KIMBERLITE_CHAT", ""))
		open(sys.argv[1], "w").write(str(os.getpid()))
		time.sleep(900)
	P
	using() { seat 10 "$W/runs" "$bin/daimond" runs; n=$(sed -n 's/.*running, using \([0-9,]*\) MB.*/\1/p' "$W/runs" | tr -d ,); [ "$(printf %s "$n" | grep -c .)" = "$1" ]; }
	about_700() { using 1 && [ "$n" -ge 600 ] && [ "$n" -le 1000 ]; }
	fill() { ask "$W/$1" "CALL: $2 run {\"command\":\"python3 $W/fill.py $W/held.$2\",\"background\":true}"; until_s 30 test -s "$W/held.$2"; }
	fill M35 one; one=$(cat "$W/held.one" 2> /dev/null)
	until_s 15 about_700 && ok M35 "A command that holds 700 MB is said to be using $n MB." || bad M35 "It was to be said to use 600 to 1000 MB. daimond runs says: $(cat "$W/runs") The command's start said: $(cat "$W/M35")"
	half=$(sysctl -n hw.memsize 2> /dev/null); number "$half" && half=$((half / 2097152))
	ask "$W/M36" "CALL: wait1 run {\"command\":\"echo held\",\"background\":true,\"memory_mb\":${half:-0}}"
	number "$half" && grep -q '^Queued run-' "$W/M36" && grep -qF " of the $half MB budget" "$W/M36" && ok M36 "A second command that named $half MB, half of this Mac's memory, waits for the first: $(grep '^Queued run-' "$W/M36")" || bad M36 "It was to be queued against a budget of ${half:-?} MB, and the answer was: $(cat "$W/M36")"

	perl -e 'print "x" x 1048576 for 1 .. 300' > "$W/mapped"
	python3 "$W/fill.py" "$W/held.map" "$W/mapped" > "$W/map.out" 2>&1 &
	until_s 20 test -s "$W/held.map"; map=$(cat "$W/held.map" 2> /dev/null)
	size() { echo "$(ps -o rss= -p "$1" 2> /dev/null | tr -d ' ') KB by ps and $(top -l 1 -pid "$1" -stats pid,mem 2> /dev/null | awk -v p="$1" '$1 == p { print $2 }') by top"; }
	said="The program that filled 700 MB holds $(size "${one:-0}"), and the one that read a mapped file of 300 MB $(size "${map:-0}"). Asked ten times, each took in ms: ps $(ten ps -A -o pid= -o ppid= -o pgid= -o rss=), top $(ten top -l 1 -stats pid,mem), vm_stat $(ten vm_stat), sysctl $(ten sysctl -n hw.memsize kern.memorystatus_vm_pressure_level)."
	[ "$(printf %s "$said" | grep -oE '[0-9] KB by ps and [0-9]+[A-Z]|(ps|top|vm_stat|sysctl) [0-9]+[,.]' | grep -c .)" = 6 ] && saw M38 "$said" || bad M38 "A figure is missing: $said"

	# held_by <pid>	what the system says a program holds, and how much of it is compressed
	held_by() { echo "$(ps -o rss= -p "$1" 2> /dev/null | tr -d ' ') KB by ps, $(top -l 1 -pid "$1" -stats pid,mem,cmprs 2> /dev/null | awk -v p="$1" '$1 == p { print $2 " by top, " $3 " compressed" }')"; }
	# Told first, as a row is cut at 600 bytes.
	both() { echo "The first holds $(held_by "${one:-0}"). The second holds $(held_by "${two:-0}"). vm_stat: $(vm_stat 2> /dev/null | sed -n 's/^\(Pages.*compressor\): *\([0-9]*\).*/\1 \2,/p' | tr '\n' ' ')$(vm_stat 2> /dev/null | grep -o 'page size of [0-9]*')."; }
	fill M39 two; two=$(cat "$W/held.two" 2> /dev/null)
	critical() { [ "$(sysctl -n kern.memorystatus_vm_pressure_level 2> /dev/null)" = 4 ]; }
	if ! until_s 15 using 2; then bad M39 "Two heavy commands were to run. $(both) daimond runs says: $(cat "$W/runs") The second's start said: $(cat "$W/M39")"
	else
		bound 40 sudo -n memory_pressure -S -l critical -s 15 > "$W/press" 2>&1 & press=$!
		if ! until_s 10 critical; then unshown M39 "This Mac could not be made to call its memory critical: $(tail -3 "$W/press")"
		else
			until_s 20 gone "$two"; wait "$press"	# the first is looked at once the Mac has been critical for all of its time
			chat=$(cat "$W/held.two.chat"); tell "CALL: list1 runs {}"
			until_s 30 shows 'stopped by Kimberlite' && gone "$two" && alive "$one" && using 1 && ok M39 "With the Mac's memory critical the newest of two heavy commands was stopped, and the first ran on: $(grep -o 'stopped by Kimberlite[^.]*' "$W/events" | head -1)" || bad M39 "The newest, $two, was to be stopped and the first, $one, to run on. $(both) daimond runs says: $(cat "$W/runs") The second's chat: $(cat "$W/tell") $(tail -c 300 "$W/events")"
		fi
	fi
	for n in "$one" "$two" "$map"; do ! alive "$n" || kill -9 "$n"; done
	rm -f "$W/mapped"
}

terminal() {
	local end=$((SECONDS + 40)) rc
	rows M40
	drawn() { until grep -q "$1" "$W/term" || [ $SECONDS -ge $end ]; do sleep 0.1; done; }
	: > "$W/term"
	{	# typed only once something is drawn, as entering the terminal may drop what was typed before
		drawn . && printf 'echo up-$((40+2))\r'
		drawn up-42 && printf '\035'
	} | TERM=xterm bound 50 script -q /dev/null /bin/bash -c 'stty cols 80 rows 24; exec "$0" term check' "$bin/daimond" > "$W/term" 2>&1
	rc=${PIPESTATUS[1]}
	[ "$rc" = 0 ] && grep -q up-42 "$W/term" && ok M40 "A shell in the Terminal ran what was typed, and was left." || bad M40 "The shell was to draw up-42. It ended with $rc and drew: $(tail -c 500 "$W/term" | tr -cd '[:print:]\n')"
}

# One started by hand with its own data and work_dir, whose socket's path has $1 bytes: two.jdat is its configuration.
# The two folders stand side by side, as Kimberlite refuses a work_dir that lies in its data.
two_conf() {
	local two=$HOME/kimberlite-two pad
	pad=$(($1 - ${#two} - 3))
	pad=$two/$(printf "%0${pad}d" 0)
	mkdir -p "$two" "$pad" "$two/data" "$two/work" && chmod 700 "$two" "$pad" "$two/data"
	# The Terminal's own socket would stand beside it, under a longer name, so it is given a place of its own.
	sed -e "s|~/.local/share/oxedyne/daimond|$two/data|g" -e "s|^\([[:space:]]*\"work_dir\":\).*|\1 \"$two/work\",|" -e "s|^\([[:space:]]*\"socket\":\).*|\1 \"$pad/k\",|" -e "s|^\([[:space:]]*\"term\":\).*|\1 { \"socket\": \"$two/t\" },|" "$cfg" > "$W/two.jdat"
}
two_on() { "$bin/kimberlite" --config "$W/two.jdat" >> "$W/two.log" 2>&1 & echo $! > "$W/two.pid"; }
two_lists() { seat 10 "$W/two.list" "$bin/daimond" --config "$W/two.jdat" list; }
crash() {
	local was now why leaf
	rows M50 M51 M52
	model_on M52
	was=$(service)
	started_again() { now=$(service); number "$now" && [ "$now" != "$was" ]; }
	if ! number "$was"; then bad M50 "launchd ran no Kimberlite to be killed."
	else kill -9 "$was"; until_s 40 started_again && until_s 20 lists && ok M50 "Killed as process $was, Kimberlite was started again by launchd as $now, and answers." || bad M50 "40 s after a kill launchd's process is [$now], and daimond list says: $(cat "$W/list")"
	fi
	: > "$W/two.log"
	two_conf 104; why=$("$bin/kimberlite" --config "$W/two.jdat" check 2>&1) && why="it was taken: $why"
	two_conf 103; two_on
	if ! until_s 30 two_lists; then bad M51 "With a socket's path of 103 bytes there was no answer: $(cat "$W/two.list") $(tail -3 "$W/two.log")"; bad M52 "No Kimberlite to be killed was there."; return; fi
	case $why in *"104 bytes"*103*) ok M51 "A socket's path of 103 bytes is taken and answers, and one of 104 is refused.";; *) bad M51 "One of 104 bytes was not refused in the words wanted: $why";; esac
	# Its first process has no mark, so only the note of its group can tell the next start of it.
	rm -f "$W/leaf"
	seat 60 "$W/M52" "$bin/daimond" --config "$W/two.jdat" new -p "CALL: back1 run {\"command\":\"echo \$\$ > $W/leaf; exec env -i /bin/sleep 3611\",\"background\":true}"
	until_s 15 test -s "$W/leaf"; leaf=$(cat "$W/leaf" 2> /dev/null)
	kill -9 "$(cat "$W/two.pid")"; sleep 3
	if ! alive "$leaf"; then bad M52 "The command [$leaf] did not outlive the kill, so this shows nothing: $(cat "$W/M52")"
	else two_on; until_s 30 gone "$leaf" && ok M52 "A command that outlived a kill was ended by the next start." || bad M52 "30 s after the next start the command still runs: $(ps -o pid=,pgid=,lstart=,command= -p "$leaf") $(tail -3 "$W/two.log")"
	fi
}

his_chrome() {	# the user's own, which names no profile, and none of its helpers
	his=$(ps -A -ww -o pid= -o command= | awk '/\/MacOS\/Google Chrome( |$)/ && !/ Helper|--type=|--user-data-dir=/ { print $1; exit }')
	number "$his"
}
browser() {
	local chat dir lock pid cmd his lead most=0 n t said
	rows M60 M61 M62 M63 M64 M65 M66
	model_on M60
	ask "$W/chat.id" 'RUN: echo "$KIMBERLITE_CHAT"'; chat=$(head -1 "$W/chat.id" | tr -cd 'A-Za-z0-9_-')
	[ -n "$chat" ] && [ -d "$data/chats/$chat" ] || { bad M60 "No chat could be made: $(cat "$W/chat.id")"; return; }
	tell "CALL: open1 browser {\"action\":\"open\",\"url\":\"$site/page\"}"
	until_s 90 shows drawn-42 && ok M60 "A daimon's browser opened a page, and its script drew." || bad M60 "The page was to show drawn-42. $(cat "$W/tell") $(tail -c 500 "$W/events")"
	held() { lock=$(find "$data/chats/$chat" -maxdepth 4 -name SingletonLock 2> /dev/null | head -1); [ -n "$lock" ] && dir=$(dirname "$lock") pid=$(readlink "$lock") && pid=${pid##*-} && alive "$pid" && cmd=$(ps -ww -o command= -p "$pid"); }
	until_s 5 held; n=${pid:-}
	case ${cmd:-} in *"--user-data-dir=$dir"*) ok M61 "Chrome's lock names its process, $pid, and ps shows its whole command.";; *) bad M61 "Chrome's lock is [${lock:-}] for process [${pid:-}], and ps shows: ${cmd:-}";; esac
	open -a "Google Chrome" > "$W/open" 2>&1; until_s 20 his_chrome
	tell "CALL: sign1 browser {\"action\":\"signin\",\"url\":\"$site/sign\"}"
	window() { held && [ "$pid" != "$n" ] && case $cmd in *--headless*) false;; *) grep -q '^/sign cookie none' "$W/model.out";; esac; }
	if ! until_s 90 window; then
		for t in M62 M63 M64 M65 M66; do bad $t "No sign-in window came up. $(cat "$W/tell") $(tail -c 300 "$W/events")"; done; return
	fi
	if ! number "$his"; then unshown M62 "The user's own Chrome could not be started here beside it: $(cat "$W/open")"
	else sleep 3; alive "$his" && alive "$pid" && ok M62 "The sign-in window, $pid, is open beside the user's own Chrome, $his, and loaded its page." || bad M62 "Of the user's own Chrome, $his, and the window, $pid, there runs: $(ps -o pid=,command= -p "$his,$pid" | cut -c1-150)"
	fi
	lead=$(ps -o pgid= -p "$pid" | tr -d ' '); t=$(ps -o ppid= -p "${lead:-0}" | tr -d ' ')
	number "$t" && [ "$t" = "$(service)" ] && ok M63 "The window is in a group that Kimberlite started." || bad M63 "The window's group is $lead, whose parent is [$t], and Kimberlite is $(service)."
	t=$(pgrep -x SecurityAgent); [ -z "$t" ] && ok M64 "No question from the Keychain was on the screen. Chrome's own entry there: $(security find-generic-password -s 'Chrome Safe Storage' 2>&1 | grep -E 'svce|could not' | tr -s ' ')" || bad M64 "The Mac asks something for Chrome: process $t."
	n=$pid; tell "Resume Daimond" sign1
	for t in 1 2 3 4 5 6 7 8 9 10 11 12; do	# while the window closes, which is within the first seconds
		seat 20 "$W/M66" python3 "$here/peer.py" "$sock" who
		said=$(sed -n 's/^took \([0-9]*\) ms$/\1/p' "$W/M66"); number "$said" || said=20000
		[ "$said" -le "$most" ] || most=$said
	done
	[ "$most" -le 3000 ] && ok M66 "While the window closed, Kimberlite's slowest answer of 12 took $most ms." || bad M66 "While the window closed, an answer took $most ms, over 3000."
	until_s 60 shows 'the cookie: came back' && gone "$n" && ! grep -q 'was killed: the cookies' "$W/events" && ok M65 "Chrome closed when it was asked, and the cookie it was given in the window came back." || bad M65 "The page was to say that the cookie came back. The pages were asked for so: $(grep '^/' "$W/model.out" | tr '\n' ';') $(cat "$W/tell") $(tail -c 300 "$W/events")"
	! alive "$his" || kill "$his"
}

# remake <file> <command>	the installer again, once the command has changed what it holds, in the folder it is run from
remake() {
	local f=$W/kimberlite-mac.sh d=$W/made n
	rm -rf "$d"; mkdir -p "$d"
	n=$(grep -an -m1 '^#BUNDLE$' "$f" | cut -d: -f1)
	number "$n" && tail -n "+$((n + 1))" "$f" | tar -xz -C "$d" && (cd "$d" && eval "$2") \
		&& { head -n "$n" "$f" && COPYFILE_DISABLE=1 tar -C "$d" -cz .; } > "$1"	# else a Mac's tar packs its own marks beside each file
}
update() {
	local was now t n
	rows M70 M71 M72 M73 M74 M75
	give "$W/kimberlite-mac.sh" "$W/M70"
	came_up "$W/M70" && grep -q '^Kept your configuration' "$W/M70" && ok M70 "The same installer again was taken by launchd just after the old one left." || bad M70 "It said: $(cat "$W/M70")"
	remake "$W/new.sh" 'echo "A line more." >> prompts/daimon.md'; give "$W/new.sh" "$W/M71"
	came_up "$W/M71" && [ "$(tail -1 "$lib/prompts/daimon.md")" = "A line more." ] && [ -s "$bin/kimberlite.prev" ] && ok M71 "Another build took the place of the first, which is kept." || bad M71 "It said: $(cat "$W/M71")"
	was=$(shasum "$bin/kimberlite")
	remake "$W/bad.sh" 'printf "#!/bin/bash\ncase \" \$* \" in *\" --help \"*|*\" check \"*) exit 0;; esac\nexec sleep 600\n" > bin/kimberlite; chmod 755 bin/kimberlite'
	give "$W/bad.sh" "$W/M72"
	grep -q '^The new Kimberlite did not answer within .* so the earlier copy was put back, and it answers\.' "$W/M72" && [ -n "$was" ] && [ "$(shasum "$bin/kimberlite")" = "$was" ] && lists && ok M72 "A build that does not answer was taken out, and the one before it put back, which answers." || bad M72 "It said: $(cat "$W/M72"). daimond list says: $(cat "$W/list")"
	perl -MFcntl=:flock -e 'open F, ">>", $ARGV[0] or exit 1; flock F, LOCK_EX or exit 1; $| = 1; print "held\n"; sleep 60' "$lib/.install.lock" > "$W/lock" & n=$!
	until_s 5 test -s "$W/lock"; give "$W/kimberlite-mac.sh" "$W/M73"; kill "$n" 2> /dev/null
	[ -s "$W/lock" ] && grep -q '^Kimberlite is being installed already' "$W/M73" && ok M73 "A second run while one installs is told so, by perl's lock." || bad M73 "It said: $(cat "$W/M73")"
	was=$(service); t=$(ms); launchctl bootout "$gui/$label" 2> "$W/bootout"
	if ! number "$was"; then bad M74 "No Kimberlite was there to be told to stop."
	else until_s 25 gone "$was"; t=$(($(ms) - t)); [ $t -le 10000 ] && ok M74 "Told to stop, Kimberlite left in $t ms." || bad M74 "Told to stop, Kimberlite took $t ms, over 10000: $(cat "$W/bootout")"
	fi
	[ -s "$log" ] || { bad M75 "There is no log at $log."; return; }
	perl -e 'print "x" x 999, "\n" for 1 .. 20000' >> "$log"
	until_s 20 launchctl bootstrap "$gui" "$plist" 2> "$W/bootstrap"; until_s 20 lists; t=$(wc -c < "$log" | tr -d ' ')
	[ "$t" -lt 10000000 ] && lists && ok M75 "A log of over 20 MB was cut when Kimberlite started, to $t bytes." || bad M75 "A log of over 20 MB is $t bytes after a start. $(cat "$W/bootstrap") $(cat "$W/list")"
}

# The library's own tests of processes, terminals and the clock, from its public source.
library() {
	local d=$W/fe2o3 t n
	rows M80 M81 M82 M83
	bound 240 git clone -q --depth 1 https://github.com/oxedyne-com/fe2o3.git "$d" 2> "$W/git" || { for t in M80 M81 M82 M83; do bad $t "The public library could not be fetched: $(cat "$W/git")"; done; return; }
	for t in M80:procs M81:pty M82:clock M83:lib; do
		n=${t%:*} t=${t#*:}
		[ $t = lib ] || grep -q macos "$d/fe2o3_sys/tests/$t.rs" 2> /dev/null || { unshown $n "The public library's tests of $t are not for a Mac yet."; continue; }
		[ $t != lib ] || [ -s "$d/fe2o3_sys/src/procs.rs" ] || { unshown $n "The public library has no module of processes yet."; continue; }
		case $t in lib) set -- --lib;; *) set -- --test $t;; esac
		(cd "$d" && RUST_BACKTRACE=0 bound 900 "$HOME/.cargo/bin/cargo" test -p oxedyne_fe2o3_sys --features signal,pty,clock "$@") > "$W/$n" 2>&1
		grep -qE '^test result: ok\. [1-9][0-9]* passed' "$W/$n" && ! grep -q '^test result: FAILED' "$W/$n" && ok $n "The library's tests of $t: $(grep '^test result' "$W/$n")" || bad $n "The library's tests of $t: $(grep -E '^error|^test .*FAILED|panicked|^test result' "$W/$n" | head -8) $(tail -5 "$W/$n")"
	done
}

last() { annotate error "$(tail -n 30 "$log" 2>&1 | cut -c1-400)"; }
end() {	# whatever a part left, each by its own number or socket
	local f his
	bound 30 launchctl bootout "$gui/$label" 2> /dev/null
	rm -f "$plist"
	for f in two.pid leaf long.up long.kid held.one held.two held.map; do f=$(cat "$W/$f" 2> /dev/null); number "$f" && kill -9 "$f" 2> /dev/null; done
	! his_chrome || kill "$his"
	for f in check-his check-his-not; do tmux -L $f kill-server 2> /dev/null; done
	[ ! -e "$W/sshd.ours" ] || sudo -n launchctl unload -w /System/Library/LaunchDaemons/ssh.plist 2> /dev/null
	[ ! -f ~/.ssh/authorized_keys ] || sed -i '' '/ kimberlite-check$/d' ~/.ssh/authorized_keys
	rm -f "$W/key" "$W/key.pub"
	echo "mac.sh $version: ended what it had started."
}

case $part in
ready|install|runs|whose|memory|terminal|crash|browser|update|library|end)	$part;;
command)	command_;;	# a function named command would hide the shell's own
log)		last;;
-v)		echo "mac.sh $version";;
*)		sed -n '4p' "$0"; exit 2;;
esac
