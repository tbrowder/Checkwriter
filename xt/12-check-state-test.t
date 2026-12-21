use v6;
use Test;

use DB::SQLite;
use Checkwriter::Register;
use Checkwriter::CheckState;

plan 12;

my DB::SQLite $db = DB::SQLite.new(
    :filename(':memory:')
);

lives-ok {
    init-check-state($db);
}, 'Initialize check-state tables';

lives-ok {
    init-check-state($db);
}, 'Initialization can be repeated';

ok !pending-check($db).defined,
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
    'Next number reserved after first check';

done-testing;
