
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
