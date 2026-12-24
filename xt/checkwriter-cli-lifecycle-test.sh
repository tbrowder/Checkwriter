
#!/usr/bin/env bash

# Checkwriter CLI lifecycle test.
#
# Run from the Checkwriter repository root:
#
#     ./xt/checkwriter-cli-lifecycle-test.sh
#
# Uses fictional account data and a temporary HOME.
# Does not print any checks.

set -euo pipefail

if [[ ! -f bin/checkwriter ]]; then
    echo "ERROR: Run from the Checkwriter repository root." >&2
    exit 1
fi

for tool in raku sqlite3 pdftotext; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        echo "ERROR: Missing command: $tool" >&2
        exit 1
    fi
done

# --------------------------------------------------
# Temporary environment
# --------------------------------------------------

real_home="$HOME"

# --------------------------------------------------
# Temporary environment
# --------------------------------------------------

work=$(mktemp -d \
    "${TMPDIR:-/tmp}/checkwriter-cli-test.XXXXXXXX")

# Use Checkwriter's supported private-directory override.
# Leave HOME unchanged so Rakudo finds installed modules.

export CHECKWRITER_PRIVATE="$work/.checkwriter"

account_dir="$CHECKWRITER_PRIVATE/accounts/hancock-whitney"
mkdir -p "$account_dir"

db="$account_dir/register.sqlite"

# Safety: never allow the test to use the real account database.
real_db="$HOME/.checkwriter/accounts/hancock-whitney/register.sqlite"

if [[ "$db" == "$real_db" || "$db" != "$work/"* ]]; then
    echo "ERROR: Test database is not isolated!" >&2
    exit 1
fi


echo "Temporary test directory: $work"
echo "Temporary private directory: $CHECKWRITER_PRIVATE"
echo
echo "Temporary test directory: $work"
echo "Temporary HOME: $HOME"
echo

# Verify Rakudo can load installed modules.
raku -Ilib -e '
    use JSON::Fast;
    use DB::SQLite;
    say "PASS: Installed Raku modules available";
'

# --------------------------------------------------
# Create fictional account configuration
# --------------------------------------------------

raku -Ilib -e '
    use Checkwriter::Config;
    use JSON::Fast;

    my %sample = load-account("sample");

    %sample<name> = "Checkwriter Test Industries";
    %sample<name2> = "";
    %sample<address> = "1 Test Lane";
    %sample<address2> = "";
    %sample<city> = "North Pole";
    %sample<state> = "AK";
    %sample<zip> = "99705";

    %sample<routing> = "000000000";
    %sample<account> = "0000000000";
    %sample<next-check-number> = "9001";

my $path = %*ENV<CHECKWRITER_PRIVATE>
    ~ "/accounts/hancock-whitney/account.json";

    spurt $path, to-json(%sample);
'

# Verify that the configuration loader resolves
# to the isolated test account, not the real one.

raku -Ilib -e '
    use Checkwriter::Config;

    my %account = load-account("hancock-whitney");

    die "ERROR: Account isolation verification failed"
        unless %account<name> eq
            "Checkwriter Test Industries";

    say "PASS: Temporary account isolated";
'

# --------------------------------------------------
# Initialize SQLite
# --------------------------------------------------

raku -Ilib -e '
    use Checkwriter::Register;
    use Checkwriter::CheckState;

    my $db = open-register("hancock-whitney");

    init-check-state($db);

    $db.query(
        "UPDATE check_sequence
         SET next_number = 9001
         WHERE id = 1"
    );

    say "PASS: Test database initialized";
'

if [[ ! -f "$db" ]]; then
    echo "ERROR: Temporary SQLite database missing." >&2
    exit 1
fi

# --------------------------------------------------
# Helper: verify SQLite values
# --------------------------------------------------

check_sql() {
    local actual
    local query="$1"
    local expected="$2"
    local description="$3"

    actual=$(sqlite3 "$db" "$query")

    if [[ "$actual" != "$expected" ]]; then
        echo "FAIL: $description" >&2
        echo "Expected: $expected" >&2
        echo "Actual:   $actual" >&2
        exit 1
    fi

    echo "PASS: $description"
}

# --------------------------------------------------
# Test 1: Initial status
# --------------------------------------------------

echo
echo "TEST 1: Initial status"

status=$(raku -Ilib bin/checkwriter -s)

echo "$status"

if [[ "$status" != *"Next check number: 9001"* ]]; then
    echo "FAIL: Incorrect initial number" >&2
    exit 1
fi

echo "PASS: Initial number is 9001"

# --------------------------------------------------
# Test 2: Create check 9001
# --------------------------------------------------

echo
echo "TEST 2: Create check"

printf '\nFixture Payee\n12.05\nFixture memo\nTest Operator\n' |
    raku -Ilib bin/checkwriter "$work/check-9001.pdf"

test -s "$work/check-9001.pdf"

check_sql \
    "SELECT status FROM checks
     WHERE check_number = 9001;" \
    pending \
    "Check 9001 pending"

check_sql \
    "SELECT next_number FROM check_sequence
     WHERE id = 1;" \
    9002 \
    "Next number is 9002"

# Confirm the PDF contains check number 9001.

pdftotext \
    "$work/check-9001.pdf" \
    "$work/check-9001.txt"

if ! grep -q 9001 "$work/check-9001.txt"; then
    echo "FAIL: Check number missing from PDF" >&2
    exit 1
fi

echo "PASS: PDF contains check number 9001"

# --------------------------------------------------
# Test 3: Prevent second pending check
# --------------------------------------------------

echo
echo "TEST 3: Prevent duplicate pending check"

if printf '\n' |
    raku -Ilib bin/checkwriter "$work/blocked.pdf" \
        >"$work/blocked.log" 2>&1; then

    echo "FAIL: Second pending check allowed" >&2
    exit 1
fi

check_sql \
    "SELECT COUNT(*) FROM checks;" \
    1 \
    "Second pending check blocked"

# --------------------------------------------------
# Test 4: Reprint check 9001
# --------------------------------------------------

echo
echo "TEST 4: Reprint"

raku -Ilib bin/checkwriter \
    -r "$work/reprint-9001.pdf"

test -s "$work/reprint-9001.pdf"

check_sql \
    "SELECT COUNT(*) FROM checks;" \
    1 \
    "Reprint creates no new check record"

check_sql \
    "SELECT next_number FROM check_sequence
     WHERE id = 1;" \
    9002 \
    "Reprint preserves sequence"

# --------------------------------------------------
# Test 5: Consume check 9001
# --------------------------------------------------

echo
echo "TEST 5: Consume"

printf 'y\n' |
    raku -Ilib bin/checkwriter -c

check_sql \
    "SELECT status FROM checks
     WHERE check_number = 9001;" \
    consumed \
    "Check 9001 consumed"

check_sql \
    "SELECT amount_cents FROM transactions
     WHERE check_number = '9001';" \
    -1205 \
    "Payment recorded"

# --------------------------------------------------
# Test 6: Cash check 9001
# --------------------------------------------------

echo
echo "TEST 6: Cash"

printf 'y\n' |
    raku -Ilib bin/checkwriter -k=9001

check_sql \
    "SELECT status FROM checks
     WHERE check_number = 9001;" \
    cashed \
    "Check 9001 cashed"

check_sql \
    "SELECT cleared FROM transactions
     WHERE check_number = '9001';" \
    1 \
    "Payment cleared"

check_sql \
    "SELECT amount_cents FROM transactions
     WHERE check_number = '9001';" \
    -1205 \
    "No duplicate deduction"

# --------------------------------------------------
# Test 7: Create and void check 9002
# --------------------------------------------------

echo
echo "TEST 7: Void"

printf '\nAnother Fixture Payee\n3.00\nVoid fixture\nTest Operator\n' |
    raku -Ilib bin/checkwriter "$work/check-9002.pdf"

check_sql \
    "SELECT status FROM checks
     WHERE check_number = 9002;" \
    pending \
    "Check 9002 pending"

printf 'y\n' |
    raku -Ilib bin/checkwriter -v

check_sql \
    "SELECT status FROM checks
     WHERE check_number = 9002;" \
    voided \
    "Check 9002 voided"

check_sql \
    "SELECT COUNT(*) FROM transactions
     WHERE check_number = '9002';" \
    0 \
    "Void creates no payment"

check_sql \
    "SELECT next_number FROM check_sequence
     WHERE id = 1;" \
    9003 \
    "Next number is 9003"

# --------------------------------------------------
# Final report
# --------------------------------------------------

echo
echo "=========================================="
echo "PASS: Checkwriter CLI lifecycle completed"
echo "=========================================="
echo
echo "Test directory: $work"
echo "Test database:  $db"
echo
echo "No real checks were printed."
echo "Fictional check numbers: 9001 and 9002"
