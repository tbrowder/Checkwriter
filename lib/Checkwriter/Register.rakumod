unit module Checkwriter::Register;

use DB::SQLite;
use Checkwriter::Backup;

our sub open-register(
    Str:D $account-id = 'hancock-whitney' # unique name for the target bank
    --> DB::SQLite
) is export {
    die "Invalid account ID"
        unless $account-id ~~ /^ <[a..z 0..9 \-]>+ $/;

    =begin comment
    my $root = %*ENV<HOME>.IO
        .add('.checkwriter')
        .add('accounts')
        .add($account-id);
    =end comment

    my $private-root =
    %*ENV<CHECKWRITER_PRIVATE>:exists
        && %*ENV<CHECKWRITER_PRIVATE>.chars
    ?? %*ENV<CHECKWRITER_PRIVATE>.IO
    !! $*HOME.add('.checkwriter');

    my $root = $private-root
        .add('accounts')
        .add($account-id);




    $root.mkdir(:parents) unless $root.d;

    my $database = $root.add('register.sqlite');

    my DB::SQLite $db = DB::SQLite.new(
        :filename($database.Str)
    );

    $db.execute(q:to/SQL/);
        CREATE TABLE IF NOT EXISTS transactions (
            id           INTEGER PRIMARY KEY,
            date         TEXT NOT NULL,
            kind         TEXT NOT NULL,
            check_number TEXT,
            description  TEXT NOT NULL,
            amount_cents INTEGER NOT NULL,
            cleared      INTEGER NOT NULL DEFAULT 0
        )
        SQL

    return $db;
}

our sub amount-to-cents(
    Str:D $amount --> Int
) is export {
    die "Invalid monetary amount: $amount"
        unless $amount ~~ /^ \d+ [ '.' \d ** 1..2 ]? $/;

    my Rat $value = $amount.Rat;

    return ($value * 100).Int;
}


our sub set-opening-balance(
    DB::SQLite:D $db,
    Str:D $amount --> Nil
) is export {
    my Int $cents = amount-to-cents($amount);

    with-database-lock($db, {
        # Back up before beginning the transaction.
        my IO::Path $backup = backup-database($db);

        my $conn = $db.db;
        LEAVE $conn.finish;

        {
            CATCH {
                default {
                    try $conn.rollback;
                    .rethrow;
                }
            }

            $conn.begin;

            my Int $count = $conn.query(
                'SELECT COUNT(*) FROM transactions'
            ).value.Int;

            die "Register already contains transactions"
                if $count > 0;

            $conn.query(
                'INSERT INTO transactions
                 (date, kind, description, amount_cents, cleared)
                 VALUES (?, ?, ?, ?, ?)',
                Date.today.Str,
                'opening',
                'Opening balance',
                $cents,
                1
            );

            $conn.commit;
        }
    });

    return;
}


our sub add-deposit(
    DB::SQLite:D $db,
    Str:D $description,
    Str:D $amount,
    Str:D :$date = Date.today.Str
    --> Nil
) is export {
    die "Description cannot be empty"
        unless $description.trim.chars;

    my Int $cents = amount-to-cents($amount);

    die "Deposit must be greater than zero"
        unless $cents > 0;

    die "Invalid date: $date"
        unless $date ~~ /^ \d ** 4 '-' \d ** 2 '-' \d ** 2 $/;

    Date.new($date);

    with-database-lock($db, {
        # Back up before beginning the transaction.
        my IO::Path $backup = backup-database($db);

        my $conn = $db.db;
        LEAVE $conn.finish;

        {
            CATCH {
                default {
                    try $conn.rollback;
                    .rethrow;
                }
            }

            $conn.begin;

            $conn.query(
                'INSERT INTO transactions
                 (date, kind, description, amount_cents)
                 VALUES (?, ?, ?, ?)',
                $date,
                'deposit',
                $description,
                $cents
            );

            $conn.commit;
        }
    });

    return;
}


our sub register-balance(
    DB::SQLite:D $db --> Int
) is export {
    my $balance = $db.query(
        'SELECT COALESCE(SUM(amount_cents), 0)
         FROM transactions'
    ).value;

    return $balance.Int;
}
