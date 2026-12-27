
unit module Checkwriter::CheckState;

use DB::SQLite;
use Checkwriter::Register;
use Checkwriter::Backup;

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

$db.execute(q{
    CREATE TABLE IF NOT EXISTS check_sequence (
        id          INTEGER PRIMARY KEY CHECK (id = 1),
        next_number INTEGER NOT NULL CHECK (next_number > 0)
    )
});

$db.query(q{
    INSERT OR IGNORE INTO check_sequence (
        id, next_number
    )
    SELECT
        1,
        MAX(5001, COALESCE(MAX(check_number) + 1, 5001))
    FROM checks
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
    DB::SQLite:D $db --> Int
) is export {
    my $number = $db.query(q{
        SELECT next_number
        FROM check_sequence
        WHERE id = 1
    }).value;

    die "Check sequence has not been initialized"
        unless $number.defined;

    return $number.Int;
}



our sub create-pending-check(
    DB::SQLite:D $db,
    Str:D $payee,
    Str:D $amount,
    Str:D :$date = Date.today.Str,
    Str:D :$memo = '',
    Str :$user-id
    --> Int
) is export {
    die "Payee cannot be empty"
        unless $payee.trim.chars;

    my Int $cents = amount-to-cents($amount);

    die "Check amount must be greater than zero"
        unless $cents > 0;

    Date.new($date);

    # Hold the account lock throughout backup and commit.
    return with-database-lock($db, {
        # Back up before reserving a check number.
        my IO::Path $backup = backup-database($db);

        my $conn = $db.db;

        LEAVE $conn.finish;

        # Acquire the SQLite write reservation before
        # reading or changing the check number.
        $conn.query('BEGIN IMMEDIATE');

        my Int $number;

        {
            CATCH {
                default {
                    try $conn.query('ROLLBACK');
                    .rethrow;
                }
            }

            my %pending = $conn.query(q{
                SELECT check_number
                FROM checks
                WHERE status = 'pending'
                LIMIT 1
            }).hash;

            if %pending.elems {
                die "Check #%pending<check_number> is still pending";
            }

            my $value = $conn.query(q{
                SELECT next_number
                FROM check_sequence
                WHERE id = 1
            }).value;

            die "Check sequence has not been initialized"
                unless $value.defined;

            $number = $value.Int;

            $conn.query(q{
                INSERT INTO checks (
                    check_number,
                    date,
                    payee,
                    amount_cents,
                    memo,
                    user_id,
                    status
                )
                VALUES (?, ?, ?, ?, ?, ?, 'pending')
            },
                $number,
                $date,
                $payee,
                $cents,
                $memo,
                $user-id
            );

            my Int $updated = $conn.query(q{
                UPDATE check_sequence
                SET next_number = next_number + 1
                WHERE id = 1
                  AND next_number = ?
            }, $number);

            die "Could not advance check sequence"
                unless $updated == 1;

            $conn.query('COMMIT');
        }

        $number
    });
}



our sub consume-check(
    DB::SQLite:D $db,
    Int:D $number --> Nil
) is export {

    with-database-lock($db, {

    my IO::Path $backup = backup-database($db);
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
                          });

    return;
}

our sub void-check(
    DB::SQLite:D $db,
    Int:D $number --> Nil
) is export {

    with-database-lock($db, {

    my IO::Path $backup = backup-database($db);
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
                          });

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

     with-database-lock($db, {

    my IO::Path $backup = backup-database($db);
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
    });

    return;
}
