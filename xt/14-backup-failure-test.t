use v6.d;

use Test;
use Checkwriter::Register;
use Checkwriter::CheckState;
use DB::SQLite;

my IO::Path $root = $*TMPDIR.add(
    "checkwriter-backup-failure-$*PID"
);

$root.mkdir(:parents);

my Str $old-private =
    %*ENV<CHECKWRITER_PRIVATE> // '';

%*ENV<CHECKWRITER_PRIVATE> = $root.Str;

LEAVE {
    if $old-private.chars {
        %*ENV<CHECKWRITER_PRIVATE> = $old-private;
    }
    else {
        %*ENV<CHECKWRITER_PRIVATE>:delete;
    }

    if $root.d {
        my $result = run(
            'rm', '-r', '--', $root.Str
        );

        warn "Could not remove $root"
            unless $result.exitcode == 0;
    }
}

# Prevent new backups without changing database access.
# Existing backups are preserved in a renamed directory.
sub block-backups(Str:D $account-id --> Nil) {
    my IO::Path $account-dir = $root
        .add('accounts')
        .add($account-id);

    my IO::Path $backup-dir =
        $account-dir.add('backups');

    if $backup-dir.d {
        $backup-dir.rename(
            $account-dir.add('backups-before-failure')
        );
    }

    spurt $backup-dir, 'Backup creation blocked';

    return;
}

sub new-register(Str:D $account-id --> DB::SQLite) {
    my DB::SQLite $db = open-register($account-id);
    init-check-state($db);

    return $db;
}

# --------------------------------------------------
# Test 1: Creating a check
# --------------------------------------------------

{
    my $db = new-register('create-fail');

    block-backups('create-fail');

    dies-ok {
        create-pending-check(
            $db,
            'Test Payee',
            '10.00',
            :date('2026-12-26'),
            :memo('Backup failure')
        );
    }, 'Creation fails without a backup';

    is next-check-number($db), 5001,
        'Creation failure preserves sequence';

    is $db.query(
        'SELECT COUNT(*) FROM checks'
    ).value.Int, 0,
        'Creation failure inserts no check';
}

# --------------------------------------------------
# Test 2: Consuming a check
# --------------------------------------------------

{
    my $db = new-register('consume-fail');

    my Int $number = create-pending-check(
        $db,
        'Test Payee',
        '10.00',
        :date('2026-12-26')
    );

    block-backups('consume-fail');

    dies-ok {
        consume-check($db, $number);
    }, 'Consume fails without a backup';

    my %check = $db.query(
        'SELECT status FROM checks WHERE check_number = ?',
        $number
    ).hash;

    is %check<status>, 'pending',
        'Consume failure preserves pending status';

    is $db.query(
        'SELECT COUNT(*) FROM transactions'
    ).value.Int, 0,
        'Consume failure records no payment';
}

# --------------------------------------------------
# Test 3: Voiding a check
# --------------------------------------------------

{
    my $db = new-register('void-fail');

    my Int $number = create-pending-check(
        $db,
        'Test Payee',
        '10.00',
        :date('2026-12-26')
    );

    block-backups('void-fail');

    dies-ok {
        void-check($db, $number);
    }, 'Void fails without a backup';

    my %check = $db.query(
        'SELECT status FROM checks WHERE check_number = ?',
        $number
    ).hash;

    is %check<status>, 'pending',
        'Void failure preserves pending status';

    is $db.query(
        'SELECT COUNT(*) FROM transactions'
    ).value.Int, 0,
        'Void failure records no payment';
}

# --------------------------------------------------
# Test 4: Cashing a check
# --------------------------------------------------

{
    my $db = new-register('cash-fail');

    my Int $number = create-pending-check(
        $db,
        'Test Payee',
        '10.00',
        :date('2026-12-26')
    );

    consume-check($db, $number);

    block-backups('cash-fail');

    dies-ok {
        cash-check(
            $db,
            $number,
            :date('2026-12-26')
        );
    }, 'Cash fails without a backup';

    my %check = $db.query(
        'SELECT status FROM checks WHERE check_number = ?',
        $number
    ).hash;

    is %check<status>, 'consumed',
        'Cash failure preserves consumed status';

    is $db.query(
        'SELECT cleared FROM transactions WHERE check_number = ?',
        $number.Str
    ).value.Int, 0,
        'Cash failure leaves payment uncleared';
}


# --------------------------------------------------
# Test 5: Opening balance backup failure
# --------------------------------------------------

{
    my $db = new-register('opening-fail');

    block-backups('opening-fail');

    dies-ok {
        set-opening-balance($db, '1000.00');
    }, 'Opening balance fails without a backup';

    is $db.query(
        'SELECT COUNT(*) FROM transactions'
    ).value.Int, 0,
        'Opening failure creates no transaction';
}

# --------------------------------------------------
# Test 6: Deposit backup failure
# --------------------------------------------------

{
    my $db = new-register('deposit-fail');

    set-opening-balance($db, '1000.00');

    block-backups('deposit-fail');

    dies-ok {
        add-deposit(
            $db,
            'Test deposit',
            '250.00'
        );
    }, 'Deposit fails without a backup';

    is register-balance($db), 100000,
        'Deposit failure preserves register balance';
}

done-testing;
