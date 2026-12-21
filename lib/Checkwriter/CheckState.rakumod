
unit module Checkwriter::CheckState;

use DB::SQLite;
use Checkwriter::Register;

our sub init-check-state(
    DB::SQLite:D $db --> Nil
) is export {

$db.execute(q{
    CREATE TABLE IF NOT EXISTS checks (
        check_number INTEGER PRIMARY KEY,
        date         TEXT NOT NULL,
        payee        TEXT NOT NULL,
        amount_cents INTEGER NOT NULL,
        memo         TEXT NOT NULL DEFAULT '',
        user_id      TEXT,
        status       TEXT NOT NULL
                     CHECK (status IN (
                         'pending',
                         'consumed',
                         'cashed',
                         'voided'
                     )),
        created_at   TEXT NOT NULL
                     DEFAULT CURRENT_TIMESTAMP,
        consumed_at  TEXT,
        cashed_at    TEXT,
        voided_at    TEXT,
        CHECK (amount_cents > 0)
    )
});

$db.execute(q{
    CREATE UNIQUE INDEX IF NOT EXISTS
        one_pending_check
    ON checks(status)
    WHERE status = 'pending'
});

}

our sub pending-check(
    DB::SQLite:D $db
) is export {
return $db.query(q{
    SELECT *
    FROM checks
    WHERE status = 'pending'
    LIMIT 1
}).hash;
}

our sub next-check-number(
    DB::SQLite:D $db,
    Int:D :$starting-number = 5001
    --> Int
) is export {
my $number = $db.query(q{
    SELECT COALESCE(
        MAX(check_number) + 1, ?
    )
    FROM checks
                          }, $starting-number).value;

    return $number.Int;
}

our sub create-pending-check(
    DB::SQLite:D $db,
    Str:D $payee,
    Str:D $amount,
    Str:D :$date = Date.today.Str,
    Str:D :$memo = '',
    Str :$user-id,
    Int:D :$starting-number = 5001
    --> Int
) is export {
    die "Payee cannot be empty"
        unless $payee.trim.chars;

    my Int $cents = amount-to-cents($amount);

    die "Check amount must be greater than zero"
        unless $cents > 0;

    Date.new($date);

    if pending-check($db) -> %pending {
        die "Check #%pending<check_number> is still pending";
    }

    my Int $number = next-check-number(
        $db, :$starting-number
    );

$db.query(
    q{
        INSERT INTO checks (
            check_number,
            date,
            payee,
            amount_cents,
            memo,
            user_id,
            status
        )
        VALUES (?, ?, ?, ?, ?, ?, ?)
    },
    $number,
    $date,
    $payee,
    $cents,
    $memo,
    $user-id,
    'pending'
);
    return $number;
}


our sub consume-check(
    DB::SQLite:D $db,
    Int:D $number --> Nil
) is export {
    my $conn = $db.db;

    LEAVE $conn.finish;

    CATCH {
        default {
            $conn.rollback;
            .rethrow;
        }
    }

    $conn.begin;

    my %check = $conn.query(q{
        SELECT *
        FROM checks
        WHERE check_number = ?
    }, $number).hash;

    die "Check #$number is not pending"
        unless %check<status>:exists
            and %check<status> eq 'pending';

    my Int $changed = $conn.query(q{
        UPDATE checks
        SET status = 'consumed',
            consumed_at = CURRENT_TIMESTAMP
        WHERE check_number = ?
          AND status = 'pending'
    }, $number);

    die "Unable to consume check #$number"
        unless $changed == 1;

    $conn.query(q{
        INSERT INTO transactions (
            date,
            kind,
            check_number,
            description,
            amount_cents,
            cleared
        )
        VALUES (?, ?, ?, ?, ?, 0)
    },
        %check<date>,
        'check',
        $number.Str,
        %check<payee>,
        -%check<amount_cents>.Int
    );

    $conn.commit;

    return;
}

our sub void-check(
    DB::SQLite:D $db,
    Int:D $number --> Nil
) is export {
    my $conn = $db.db;

    LEAVE $conn.finish;

    CATCH {
        default {
            $conn.rollback;
            .rethrow;
        }
    }

    $conn.begin;

    my Int $changed = $conn.query(q{
        UPDATE checks
        SET status = 'voided',
            voided_at = CURRENT_TIMESTAMP
        WHERE check_number = ?
          AND status = 'pending'
    }, $number);

    die "Check #$number is not pending"
        unless $changed == 1;

    $conn.commit;

    return;
}


our sub cash-check(
    DB::SQLite:D $db,
    Int:D $number,
    Str:D :$date = Date.today.Str
    --> Nil
) is export {
    # Validate the clearing date before changing anything.
    Date.new($date);

    my $conn = $db.db;

    LEAVE $conn.finish;

    CATCH {
        default {
            $conn.rollback;
            .rethrow;
        }
    }

    $conn.begin;

    my %check = $conn.query(q{
        SELECT status
        FROM checks
        WHERE check_number = ?
    }, $number).hash;

    die "Check #$number is not consumed"
        unless %check<status>:exists
            and %check<status> eq 'consumed';

    # The corresponding register payment must exist
    # and must not already be cleared.
    my Int $payments = $conn.query(q{
        SELECT COUNT(*)
        FROM transactions
        WHERE check_number = ?
          AND kind = 'check'
          AND cleared = 0
    }, $number.Str).value.Int;

    die "Expected one uncleared payment for check #$number"
        unless $payments == 1;

    my Int $changed = $conn.query(q{
        UPDATE checks
        SET status = 'cashed',
            cashed_at = ?
        WHERE check_number = ?
          AND status = 'consumed'
    }, $date, $number);

    die "Unable to cash check #$number"
        unless $changed == 1;

    my Int $cleared = $conn.query(q{
        UPDATE transactions
        SET cleared = 1
        WHERE check_number = ?
          AND kind = 'check'
          AND cleared = 0
    }, $number.Str);

    die "Unable to clear payment for check #$number"
        unless $cleared == 1;

    $conn.commit;

    return;
}
