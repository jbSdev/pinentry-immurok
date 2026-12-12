#!/usr/bin/env bash
# Protocol tests: drive pinentry-immurok with Assuan transcripts, the way
# gpg-agent does, against stub imk and pinentry programs. Needs no device and
# no gpg-agent.
#
# Usage: tests/protocol.sh [path/to/pinentry-immurok]
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
prog=${1:-$here/../pinentry-immurok}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

export PATH=$here/stubs:$PATH
export STUB_LOG=$tmp/imk-calls
export XDG_STATE_HOME=$tmp/state
unset PINENTRY_IMMUROK_DEBUG IMK_STUB STUB_PINENTRY_DIE

grip=FEDCBA9876543210FEDCBA9876543210FEDCBA98
other=0123456789ABCDEF0123456789ABCDEF01234567

export PINENTRY_IMMUROK_CONFIG=$tmp/config
cat >"$PINENTRY_IMMUROK_CONFIG" <<EOF
# comment line, then a lower-case keygrip and a trailing comment
key ${grip,,} imk://api/gpg   # pass key

fallback $here/stubs/pinentry-gnome3
EOF

failures=0
check() { # name, expected, actual
	if [[ $2 == "$3" ]]; then
		echo "ok - $1"
	else
		echo "not ok - $1"
		diff <(printf '%s\n' "$2") <(printf '%s\n' "$3") | sed 's/^/#   /' || true
		failures=$((failures + 1))
	fi
}

# Run one session; print only the data lines it answered with.
data() { printf '%s\n' "$@" | "$prog" | grep '^D ' || true; }
calls() { cat "$STUB_LOG" 2>/dev/null || true; }
reset() { rm -f "$STUB_LOG"; }

reset
check "approved: PIN comes from the immurok, percent-encoded" \
	"D pa%25ss" "$(IMK_STUB=ok data "SETKEYINFO n/$grip" "SETDESC x" GETPIN BYE)"
check "approved: one agent approval wrapping imk get" \
	"run --agent -- imk get imk://api/gpg
get imk://api/gpg" "$(calls)"

reset
check "device offline: fallback asks" \
	"D typed-in-fallback" "$(IMK_STUB=offline data "SETKEYINFO n/$grip" GETPIN BYE)"

reset
check "approval cancelled (exit 77): fallback asks" \
	"D typed-in-fallback" "$(IMK_STUB=rejected data "SETKEYINFO n/$grip" GETPIN BYE)"

reset
check "key not in config: fallback asks" \
	"D typed-in-fallback" "$(data "SETKEYINFO n/$other" GETPIN BYE)"
check "key not in config: imk is never called" "" "$(calls)"

reset
check "ssh key with the same keygrip: still the configured secret" \
	"D pa%25ss" "$(data "SETKEYINFO s/$grip" GETPIN BYE)"

reset
check "no SETKEYINFO: fallback asks" \
	"D typed-in-fallback" "$(data GETPIN BYE)"

reset
check "SETKEYINFO --clear: fallback asks" \
	"D typed-in-fallback" "$(data "SETKEYINFO n/$grip" "SETKEYINFO --clear" GETPIN BYE)"

reset
check "wrong passphrase: retry goes to the fallback" \
	"D pa%25ss
D typed-in-fallback" "$(data "SETKEYINFO n/$grip" GETPIN "SETERROR Bad Passphrase (try 2 of 3)" GETPIN BYE)"

reset
check "new passphrase (SETREPEAT): fallback asks" \
	"D typed-in-fallback" "$(data "SETKEYINFO n/$grip" SETREPEAT GETPIN BYE)"
check "new passphrase: imk is never called" "" "$(calls)"

check "other commands pass through unchanged" \
	"OK Pleased to meet you
OK
D stub
OK
OK closing connection" "$(printf '%s\n' "OPTION ttyname=/dev/pts/1" "GETINFO flavor" BYE | "$prog")"

reset
check "missing config: plain passthrough to a pinentry found in PATH" \
	"D typed-in-fallback" "$(PINENTRY_IMMUROK_CONFIG=$tmp/none data "SETKEYINFO n/$grip" GETPIN BYE)"
check "missing config: imk is never called" "" "$(calls)"

rc=0
printf 'GETPIN\n' | STUB_PINENTRY_DIE=1 "$prog" >/dev/null 2>&1 || rc=$?
check "fallback fails to start: non-zero exit" "1" "$rc"

data "SETKEYINFO n/$grip" GETPIN BYE >/dev/null
check "no log without PINENTRY_IMMUROK_DEBUG" "absent" "$([[ -e $XDG_STATE_HOME/pinentry-immurok/log ]] && echo present || echo absent)"

PINENTRY_IMMUROK_DEBUG=1 data "SETKEYINFO n/$grip" GETPIN BYE >/dev/null
check "debug log records the decision" "1" "$(grep -c 'answered by the immurok' "$XDG_STATE_HOME/pinentry-immurok/log")"
check "debug log never contains the secret" "0" "$(grep -c 'pa%' "$XDG_STATE_HOME/pinentry-immurok/log" || true)"

cp "$PINENTRY_IMMUROK_CONFIG" "$tmp/config-debug"
echo "debug yes" >>"$tmp/config-debug"
PINENTRY_IMMUROK_CONFIG=$tmp/config-debug data "SETKEYINFO n/$other" GETPIN BYE >/dev/null
check "'debug yes' in the config enables the log" "1" "$(grep -c 'asking the fallback' "$XDG_STATE_HOME/pinentry-immurok/log")"

check "--version" "pinentry-immurok 0.1.0" "$("$prog" --version)"

if ((failures)); then
	echo "$failures test(s) failed"
	exit 1
fi
echo "all tests passed"
