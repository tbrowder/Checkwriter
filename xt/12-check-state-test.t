use v6;
use Test;

use DB::SQLite;
use Checkwriter::Register;
use Checkwriter::CheckState;

# Use an isolated, file-backed database for testing.
my IO::Path $test-root = $*TMPDIR.add(
    "checkwriter-state-test-{$*PID}-{(100_000..999_999).pick}"
);

my IO::Path $private-root = $test-root.add('.checkwriter');

my IO::Path $account-dir = $private-root
    .add('accounts')
    .add('hancock-whitney');

$account-dir.mkdir(:parents);

%*ENV<CHECKWRITER_PRIVATE> = $private-root.Str;

my DB::SQLite $db = DB::SQLite.new(
    :filename($account-dir.add('register.sqlite').Str)
);

lives-ok {
    init-check-state($db);
}, 'Initialize check-state tables';

lives-ok {
    init-check-state($db);
}, 'Initialization can be repeated';

ok !pending-check($db).elems,
    'No pending check initially';

is next-check-number($db), 5001,
    'Default starting check number is 5001';

my Int $number = create-pending-check(
    $db,
    'Sample Payee',
    '125.05',
    :memo('Test check'),
    :user-id('TB')
);

is $number, 5001,
    'First check number is 5001';

is next-check-number($db), 5002,
    'SQLite sequence advances after reservation';

my %pending = pending-check($db);

is %pending<check_number>, 5001,
    'Pending check number recorded';

is %pending<payee>, 'Sample Payee',
    'Payee recorded correctly';

is %pending<amount_cents>, 12505,
    'Amount stored in integer cents';

is %pending<user_id>, 'TB',
    'User identifier recorded';

is %pending<status>, 'pending',
    'Status is pending';

throws-like {
    create-pending-check(
        $db,
        'Another Payee',
        '75.00'
    );
}, X::AdHoc, 'Second pending check is rejected';

is next-check-number($db), 5002,
    'Rejected creation does not advance sequence';

is next-check-number($db), 5002,
    'Next number reserved after first check';


# Prepare the register table for payment testing.
$db.execute(q{
    CREATE TABLE IF NOT EXISTS transactions (
        id           INTEGER PRIMARY KEY,
        date         TEXT NOT NULL,
        kind         TEXT NOT NULL,
        check_number TEXT,
        description  TEXT NOT NULL,
        amount_cents INTEGER NOT NULL,
        cleared      INTEGER NOT NULL DEFAULT 0
    )
});

is register-balance($db), 0,
    'Initial register balance is zero';

lives-ok {
    consume-check($db, 5001);
}, 'Consume pending check #5001';

my %consumed = $db.query(q{
    SELECT *
    FROM checks
    WHERE check_number = 5001
}).hash;

is %consumed<status>, 'consumed',
    'Check #5001 is consumed';

is register-balance($db), -12505,
    'Consumed check reduces register balance';

is $db.query(q{
    SELECT COUNT(*)
    FROM transactions
    WHERE check_number = '5001'
}).value, 1, 'Exactly one payment recorded';

throws-like {
    consume-check($db, 5001);
}, X::AdHoc, 'Cannot consume check twice';

is register-balance($db), -12505,
    'Second consumption did not change balance';

ok !pending-check($db).elems,
    'No pending check after consumption';

my Int $second = create-pending-check(
    $db,
    'Another Payee',
    '75.00'
);

is $second, 5002,
    'Next check receives number 5002';

lives-ok {
    void-check($db, 5002);
}, 'Void pending check #5002';

my %voided = $db.query(q{
    SELECT status
    FROM checks
    WHERE check_number = 5002
}).hash;

is %voided<status>, 'voided',
    'Check #5002 is voided';

is register-balance($db), -12505,
    'Voiding does not change register balance';

throws-like {
    void-check($db, 5002);
}, X::AdHoc, 'Cannot void check twice';

throws-like {
    consume-check($db, 5002);
}, X::AdHoc, 'Cannot consume a voided check';

is next-check-number($db), 5003,
    'Voided check leaves sequence at 5003';

lives-ok {
    init-check-state($db);
}, 'Repeated initialization preserves sequence';

is next-check-number($db), 5003,
    'Initialization does not reset numbering';


# Check #5001 was consumed in the previous tests.
# Check #5002 was voided.

my Int $balance-before = register-balance($db);

lives-ok {
    cash-check($db, 5001, :date('2026-12-21'));
}, 'Cash consumed check #5001';

my %cashed = $db.query(q{
    SELECT status, cashed_at
    FROM checks
    WHERE check_number = 5001
}).hash;

is %cashed<status>, 'cashed',
    'Check #5001 has cashed status';

is %cashed<cashed_at>, '2026-12-21',
    'Clearing date recorded correctly';

my Int $cleared = $db.query(q{
    SELECT cleared
    FROM transactions
    WHERE check_number = '5001'
      AND kind = 'check'
}).value.Int;

is $cleared, 1,
    'Register payment marked as cleared';

is register-balance($db), $balance-before,
    'Cashing does not change register balance';

throws-like {
    cash-check($db, 5001);
}, X::AdHoc, 'Cannot cash a check twice';

throws-like {
    cash-check($db, 5002);
}, X::AdHoc, 'Cannot cash a voided check';

is register-balance($db), $balance-before,
    'Rejected cash operations leave balance unchanged';

is next-check-number($db), 5003,
    'Cashing does not affect check numbering';

done-testing;
