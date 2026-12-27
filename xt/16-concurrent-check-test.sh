
#!/usr/bin/env bash

# Verify concurrent check-number allocation.
# Run from the Checkwriter repository root.

set -euo pipefail

if [[ ! -f lib/Checkwriter/CheckState.rakumod ]]; then
    echo "Run from the Checkwriter repository root." >&2
    exit 1
fi

tmp=$(mktemp -d)

cleanup() {
    rm -r -- "$tmp"
}

trap cleanup EXIT

export CHECKWRITER_PRIVATE="$tmp"

# Initialize an isolated register.
raku -Ilib -e '
    use Checkwriter::Register;
    use Checkwriter::CheckState;

    my $db = open-register("race-test");
    init-check-state($db);
'

# Two processes compete to create a check.
# Exactly one should succeed.

for n in 1 2; do
    timeout -k 2s 15s raku -Ilib -e '
        use Checkwriter::Register;
        use Checkwriter::CheckState;

        my $db = open-register("race-test");

        my Int $number = create-pending-check(
            $db,
            "Concurrent Test Payee",
            "10.00",
            :memo("Concurrency test")
        );

        say "Created check #$number";
    ' >"$tmp/process-$n.log" 2>&1 &

    if [[ "$n" == 1 ]]; then
        p1=$!
    else
        p2=$!
    fi
done

# Capture both exit statuses without stopping on failure.
s1=0
s2=0

wait "$p1" || s1=$?
wait "$p2" || s2=$?

echo "Process 1 exit status: $s1"
echo "Process 2 exit status: $s2"

echo
echo "Process 1:"
cat "$tmp/process-1.log"

echo
echo "Process 2:"
cat "$tmp/process-2.log"

# Exactly one process must succeed.
if ! {
    [[ "$s1" == 0 && "$s2" != 0 ]] ||
    [[ "$s2" == 0 && "$s1" != 0 ]]
}; then
    echo "FAIL: Expected exactly one successful creation"
    exit 1
fi

echo "PASS: Exactly one process created a check"

db="$tmp/accounts/race-test/register.sqlite"

count=$(sqlite3 "$db" \
    "SELECT COUNT(*) FROM checks;")

pending=$(sqlite3 "$db" \
    "SELECT COUNT(*) FROM checks
     WHERE status = 'pending';")

next=$(sqlite3 "$db" \
    "SELECT next_number FROM check_sequence
     WHERE id = 1;")

if [[ "$count" != 1 ||
      "$pending" != 1 ||
      "$next" != 5002 ]]; then
    echo "FAIL: Unexpected database state"
    echo "Count: $count"
    echo "Pending: $pending"
    echo "Next: $next"
    exit 1
fi

echo "PASS: Exactly one pending check"
echo "PASS: Next check number is 5002"
echo
echo "PASS: Concurrent check creation test"
