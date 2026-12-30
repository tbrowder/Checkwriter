#!/usr/bin/env bash
# Run from the Checkwriter repository root.
# End-to-end batch test using a disposable SQLite register and dummy account.
set -euo pipefail

if [[ ! -f bin/checkwriter-batch || ! -f lib/Checkwriter/Config.rakumod ]]; then
    echo 'Run from the Checkwriter repository root.' >&2
    exit 1
fi

for tool in raku sqlite3 pdftotext; do
    command -v "$tool" >/dev/null || {
        echo "Missing command: $tool" >&2
        exit 1
    }
done

# The batch program explicitly permits test overrides only under this path.
work=$(mktemp -d /tmp/checkwriter-batch-test.XXXXXXXX)
export CHECKWRITER_PRIVATE="$work/.checkwriter"
export CHECKWRITER_BATCH_TEST=1
export CHECKWRITER_BATCH_OUTDIR="$work/pdfs"
unset CHECKWRITER_TEST

mkdir -p "$CHECKWRITER_PRIVATE/accounts/hancock-whitney"
touch "$CHECKWRITER_PRIVATE/.batch-test-only"
db="$CHECKWRITER_PRIVATE/accounts/hancock-whitney/register.sqlite"

# No legitimate bank account numbers, and no access to real account records.
raku -Ilib -e '
    use Checkwriter::Config;
    use JSON::Fast;
    my %account = load-account("sample");
    %account<name> = "Checkwriter Batch Test Industries";
    %account<routing> = "000000000";
    %account<account> = "0000000000";
    my $file = %*ENV<CHECKWRITER_PRIVATE>.IO
        .add("accounts")
        .add("hancock-whitney")
        .add("account.json");
    spurt $file, to-json(%account);
'

raku -Ilib -e '
    use Checkwriter::Register;
    use Checkwriter::CheckState;
    my $db = open-register("hancock-whitney");
    init-check-state($db);
'

# Verify the initial sequence before any checks are generated.
initial=$(raku -Ilib bin/checkwriter -s)
[[ "$initial" == *'No pending check.'* &&
   "$initial" == *'Next check number: 5001'* ]] || {
    echo "FAIL: Unexpected initial state: $initial" >&2
    exit 1
}
echo 'PASS: isolated account starts at 5001'

cat > "$work/payees.txt" <<'PAYEES'
# Fictional recipients
Arthur P. Snowfield
Clara M. Winterbrook
Benjamin T. Evergreen
Eleanor F. Frostwood
PAYEES

# Batch prompts: approve list; default date; amount; memo; user;
# confirm each check after its PDF is generated.
{
    printf 'y\n\n10.00\nBatch test\nTest Operator\n'
    printf 'y\ny\ny\ny\n'
} | bin/checkwriter-batch "$work/payees.txt" > "$work/batch.log" 2>&1 || {
    cat "$work/batch.log" >&2
    echo 'FAIL: Batch command failed' >&2
    exit 1
}

grep -q 'Completed 4 of 4 checks.' "$work/batch.log" || {
    cat "$work/batch.log" >&2
    echo 'FAIL: Batch did not complete four checks' >&2
    exit 1
}
echo 'PASS: all four checks processed'

payees=(
    'Arthur P. Snowfield'
    'Clara M. Winterbrook'
    'Benjamin T. Evergreen'
    'Eleanor F. Frostwood'
)

for i in 0 1 2 3; do
    number=$((5001 + i))
    pdf="$CHECKWRITER_BATCH_OUTDIR/check-$number.pdf"
    [[ -s "$pdf" ]] || {
        echo "FAIL: Missing PDF $pdf" >&2
        exit 1
    }
    pdftotext "$pdf" "$work/check-$number.txt"
    grep -Fq "${payees[$i]}" "$work/check-$number.txt" || {
        echo "FAIL: Check #$number PDF does not contain ${payees[$i]}" >&2
        exit 1
    }
    status=$(sqlite3 "$db" "SELECT status FROM checks WHERE check_number = $number;")
    [[ "$status" == consumed ]] || {
        echo "FAIL: Check #$number status is '$status'" >&2
        exit 1
    }
done
echo 'PASS: four PDFs have the correct payees and all checks are consumed'

count=$(sqlite3 "$db" 'SELECT COUNT(*) FROM checks;')
[[ "$count" == 4 ]] || { echo "FAIL: $count checks recorded" >&2; exit 1; }

payments=$(sqlite3 "$db" "SELECT COUNT(*) FROM transactions WHERE check_number IN ('5001','5002','5003','5004') AND amount_cents = -1000;")
[[ "$payments" == 4 ]] || {
    echo "FAIL: Expected four 10-dollar payments; found $payments" >&2
    exit 1
}
echo 'PASS: four $10 payments recorded once each'

final=$(raku -Ilib bin/checkwriter -s)
[[ "$final" == *'No pending check.'* &&
   "$final" == *'Next check number: 5005'* ]] || {
    echo "FAIL: Unexpected final state: $final" >&2
    exit 1
}
echo 'PASS: no pending check, next number 5005'

# Ensure test mode cannot accidentally target the real account directory.
if env -u CHECKWRITER_PRIVATE CHECKWRITER_BATCH_TEST=1 \
    bin/checkwriter-batch "$work/payees.txt" > "$work/rejection.log" 2>&1; then
    echo 'FAIL: Batch test mode accepted a missing private override' >&2
    exit 1
fi
grep -q 'isolated private directory' "$work/rejection.log" || {
    echo 'FAIL: Missing-private-override rejection not as expected' >&2
    exit 1
}
echo 'PASS: test mode rejects missing private override'

echo
echo 'PASS: batch integration test completed.'
echo "Disposable fixture retained at: $work"
echo 'All accounts and payees are fictional; do not negotiate these checks.'
