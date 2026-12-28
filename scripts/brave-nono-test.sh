#!/bin/bash
set -euo pipefail

if [[ "$(/usr/bin/uname -sm)" != 'Darwin arm64' ]]; then
    printf '%s\n' 'Run this test in a native Apple Silicon macOS terminal.' >&2
    exit 1
fi

browser='/Applications/Brave Browser.app/Contents/MacOS/Brave Browser'
[[ -x "$browser" ]] || browser="$HOME$browser"
if [[ ! -x "$browser" ]]; then
    printf '%s\n' 'Install Brave Stable in /Applications or ~/Applications, then retry.' >&2
    exit 1
fi

tool='github:nolabs-ai/nono@0.84.0'
if ! install_dir="$(mise where "$tool")" || [[ "$install_dir" != /* || ! -x "$install_dir/nono" ]]; then
    printf 'Could not locate %s in mise. Run mise run brave-test.\n' "$tool" >&2
    exit 1
fi
nono="$install_dir/nono"
signer='anchor apple generic and identifier "ai.nolabs.nono" and certificate leaf[subject.OU] = "54DFBSV5GX"'
if ! /usr/bin/codesign --verify --strict -R "$signer" "$nono" ||
   ! /usr/sbin/spctl --assess --type open --context context:primary-signature "$nono"; then
    printf 'Could not verify the official nono binary at %s.\n' "$nono" >&2
    exit 1
fi

test_dir="$(/usr/bin/mktemp -d "$HOME/Brave-nono-test.XXXXXXXX")"
browser_data="$test_dir/profile"
sentinel="$test_dir/outside-profile.txt"
export TMPDIR="$browser_data/tmp"
/bin/mkdir -p -m 700 "$TMPDIR"
printf 'brave offline self-test\n' > "$sentinel"
trap '/bin/rm -f "$sentinel"' EXIT

sandbox=(run --profile "$PWD/profiles/brave-nono.json" --block-net
    --read "${browser%/Contents/MacOS/*}" --allow "$browser_data")

printf '%s\n' 'Checking filesystem, environment and loopback TCP before opening Brave…'
BRAVE_NONO_OFFLINE_SENTINEL=synthetic "$nono" "${sandbox[@]}" -- /usr/bin/perl -e '
    use strict;
    use warnings;
    use Errno qw(EACCES EPERM);
    use Socket qw(AF_INET SOCK_STREAM IPPROTO_TCP inet_aton sockaddr_in);

    sub permission_denied { $! == EACCES || $! == EPERM }

    my ($allowed, $outside) = @ARGV;
    open my $probe, ">", $allowed or die "Test profile is not writable: $!\n";
    print {$probe} "ok\n" or die "Cannot write test marker: $!\n";
    close $probe or die "Cannot close test marker: $!\n";
    unlink $allowed or die "Cannot remove test marker: $!\n";

    open my $outside_handle, "<", $outside
        and die "Filesystem self-test failed: the outside file was readable.\n";
    die "Filesystem self-test inconclusive: $!\n" unless permission_denied();

    die "Environment self-test failed: inherited test variable was visible.\n"
        if exists $ENV{BRAVE_NONO_OFFLINE_SENTINEL};

    $SIG{ALRM} = sub { die "Network self-test inconclusive: timed out.\n" };
    alarm 3;
    my $sock;
    if (socket($sock, AF_INET, SOCK_STREAM, IPPROTO_TCP)
        && connect($sock, sockaddr_in(9, inet_aton("127.0.0.1")))) {
        die "Network self-test failed: a loopback TCP connection succeeded.\n";
    }
    die "Network self-test inconclusive: $!\n" unless permission_denied();
    alarm 0;
    print "Offline self-test passed.\n";
' "$browser_data/.write-probe" "$sentinel"

/bin/rm -f "$sentinel"
trap - EXIT
printf 'Offline Brave test profile: %s\n' "$browser_data"
exec "$nono" "${sandbox[@]}" -- \
    "$browser" --user-data-dir="$browser_data" --no-first-run brave://version
