use v6;
use Test;

use lib 'lib';
use Checkwriter::Register;

# Never use the developer's real ~/.checkwriter directory.
my $original-home = %*ENV<HOME>;
my $test-home = $*TMPDIR.add(
    "checkwriter-sqldb-test-{$*PID}-{(100_000..999_999).pick}"
);

ok $test-home.mkdir, 'Created temporary HOME';
%*ENV<HOME> = $test-home.Str;

END {
    if $original-home.defined {
        %*ENV<HOME> = $original-home;
    }
    else {
        %*ENV<HOME>:delete;
    }

    # Remove only the unique tree created by this test.
    if $test-home.d {
        my $accounts = $test-home.add('.checkwriter/accounts');
        if $accounts.d {
            for $accounts.dir -> $account {
                if $account.d {
                    for $account.dir -> $file {
                        $file.unlink if $file.f;
                    }
                    $account.rmdir;
                }
            }
            $accounts.rmdir;
        }
        $test-home.add('.checkwriter').rmdir
            if $test-home.add('.checkwriter').d;
        $test-home.rmdir;
    }
}

is amount-to-cents('0'), 0, 'Zero dollars';
is amount-to-cents('10'), 1000, 'Whole-dollar amount';
is amount-to-cents('10.01'), 1001, 'One cent preserved';
is amount-to-cents('10.09'), 1009, 'Nine cents preserved';
is amount-to-cents('10.50'), 1050, 'Two-digit cents';
is amount-to-cents('0.99'), 99, 'Cents without dollars';

dies-ok { amount-to-cents('10.999') }, 'Rejects three decimal places';
dies-ok { amount-to-cents('abc') }, 'Rejects nonnumeric amount';
dies-ok { amount-to-cents('-1.00') }, 'Rejects negative amount';

dies-ok { open-register('../other') }, 'Rejects unsafe account ID';

my $db = open-register('hancock-whitney');
ok $db.defined, 'Opened Hancock Whitney database';

my $database = $test-home.add(
    '.checkwriter/accounts/hancock-whitney/register.sqlite'
);
ok $database.f, 'Database created beneath temporary HOME';

is register-balance($db), 0, 'Empty register balance is zero';

lives-ok {
    set-opening-balance($db, '1000.00');
}, 'Opening balance recorded';
is register-balance($db), 100_000, 'Opening balance stored in cents';

dies-ok {
    set-opening-balance($db, '50.00');
}, 'Opening balance cannot be set twice';

lives-ok {
    add-deposit($db, 'Customer payment', '125.05',
        :date('2026-12-09'));
}, 'Deposit accepted';
is register-balance($db), 112_505, 'Deposit increases balance';

lives-ok {
    add-deposit($db, 'Second deposit', '0.01');
}, 'One-cent deposit accepted';
is register-balance($db), 112_506, 'One-cent deposit added accurately';

dies-ok {
    add-deposit($db, '   ', '5.00');
}, 'Rejects blank description';
dies-ok {
    add-deposit($db, 'Zero deposit', '0.00');
}, 'Rejects zero deposit';
dies-ok {
    add-deposit($db, 'Bad amount', '1.234');
}, 'Rejects excessive decimal places';
dies-ok {
    add-deposit($db, 'Bad date', '5.00', :date('2026-02-30'));
}, 'Rejects impossible date';
is register-balance($db), 112_506, 'Rejected deposits do not change balance';

my $again = open-register('hancock-whitney');
is register-balance($again), 112_506, 'Records survive reopening database';

my $other = open-register('fidelity');
is register-balance($other), 0, 'Different account has separate register';
set-opening-balance($other, '25.00');
is register-balance($other), 2500, 'Other account has its own opening balance';
is register-balance($again), 112_506, 'Hancock Whitney balance unchanged';

done-testing;
