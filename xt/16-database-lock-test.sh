
#!/usr/bin/env bash

# Test cooperative database locking.
# Run from the Checkwriter repository root.

set -euo pipefail

if [[ ! -f lib/Checkwriter/Backup.rakumod ]]; then
    echo "Run from the Checkwriter repository root." >&2
    exit 1
fi

for tool in raku timeout; do
    command -v "$tool" >/dev/null || {
        echo "Missing command: $tool" >&2
        exit 1
    }
done

tmp=$(mktemp -d)
p1=""
p2=""

cleanup() {
    if [[ -n "$p1" ]]; then
        kill "$p1" 2>/dev/null || true
        wait "$p1" 2>/dev/null || true
    fi

    if [[ -n "$p2" ]]; then
        kill "$p2" 2>/dev/null || true
        wait "$p2" 2>/dev/null || true
    fi

    rm -rf -- "$tmp"
}

trap cleanup EXIT

export CHECKWRITER_PRIVATE="$tmp/private"
export CHECKWRITER_LOCK_TEST_DIR="$tmp"

# Initialize the disposable database.
raku -Ilib -e '
    use Checkwriter::Register;
    open-register("lock-test");
'

# Process 1 holds the lock until the test releases it.
timeout -k 2s 12s raku -Ilib -e '
    use Checkwriter::Register;
    use Checkwriter::Backup;

    my $db = open-register("lock-test");
    my $root = %*ENV<CHECKWRITER_LOCK_TEST_DIR>.IO;

    with-database-lock($db, {
        spurt $root.add("held"), "yes";

        until $root.add("release").f {
            sleep 0.1;
        }
    });
' >"$tmp/process1.log" 2>&1 &

p1=$!

# Wait for the first process to acquire the lock.
held=0

for attempt in {1..80}; do
    if [[ -f "$tmp/held" ]]; then
        held=1
        break
    fi

    sleep 0.1
done

if [[ "$held" != 1 ]]; then
    echo "FAIL: Process 1 did not acquire lock."
    cat "$tmp/process1.log"
    exit 1
fi

echo "PASS: Process 1 acquired lock"

# Process 2 attempts to acquire the same lock.
timeout -k 2s 12s raku -Ilib -e '
    use Checkwriter::Register;
    use Checkwriter::Backup;

    my $db = open-register("lock-test");
    my $root = %*ENV<CHECKWRITER_LOCK_TEST_DIR>.IO;

    spurt $root.add("requesting"), "yes";

    with-database-lock($db, {
        spurt $root.add("acquired"), "yes";
    });
' >"$tmp/process2.log" 2>&1 &

p2=$!

# Wait until process 2 has requested the lock.
requested=0

for attempt in {1..80}; do
    if [[ -f "$tmp/requesting" ]]; then
        requested=1
        break
    fi

    sleep 0.1
done

if [[ "$requested" != 1 ]]; then
    echo "FAIL: Process 2 did not request lock."
    cat "$tmp/process2.log"
    exit 1
fi

sleep 0.5

if [[ -f "$tmp/acquired" ]]; then
    echo "FAIL: Process 2 acquired the held lock."
    exit 1
fi

echo "PASS: Process 2 blocked while lock held"

# Release process 1, allowing process 2 to proceed.
touch "$tmp/release"

if wait "$p1"; then
    echo "PASS: Process 1 finished"
else
    echo "FAIL: Process 1 failed"
    cat "$tmp/process1.log"
    exit 1
fi

p1=""

if wait "$p2"; then
    echo "PASS: Process 2 finished"
else
    echo "FAIL: Process 2 failed"
    cat "$tmp/process2.log"
    exit 1
fi

p2=""

if [[ ! -f "$tmp/acquired" ]]; then
    echo "FAIL: Process 2 never acquired lock."
    exit 1
fi

echo "PASS: Process 2 acquired released lock"
echo
echo "PASS: Database locking concurrency test"
