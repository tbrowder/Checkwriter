unit module Checkwriter::Backup;

use DB::SQLite;

# Create a verified SQLite backup for a Checkwriter account.
# Requires the sqlite3 command-line utility.

our sub backup-register(
    Str:D $account-id = 'hancock-whitney'
    --> IO::Path
) is export {
    die "Invalid account ID: $account-id"
        unless $account-id ~~ /^ <[a..z 0..9 \-]>+ $/;

    my IO::Path $private-root =
        %*ENV<CHECKWRITER_PRIVATE>:exists
            && %*ENV<CHECKWRITER_PRIVATE>.chars
        ?? %*ENV<CHECKWRITER_PRIVATE>.IO
        !! $*HOME.add('.checkwriter');

    my IO::Path $account-dir = $private-root
        .add('accounts')
        .add($account-id);

    my IO::Path $database =
        $account-dir.add('register.sqlite');

    die "Database does not exist: $database"
        unless $database.f;

    my IO::Path $backup-dir =
        $account-dir.add('backups');

    $backup-dir.mkdir(:parents)
        unless $backup-dir.d;

    # Restrict access to the backup directory.
    my $permissions = run(
        'chmod', '700', $backup-dir.Str
    );

    die 'Unable to secure backup directory'
        unless $permissions.exitcode == 0;

    # Use a timestamp and process ID for uniqueness.
    my Str $timestamp = DateTime.now.Str
        .substr(0, 19)
        .subst('-', '', :g)
        .subst(':', '', :g)
        .subst('T', '-');

    my Str $base-name =
        "register-$timestamp-$*PID";

    my IO::Path $backup =
        $backup-dir.add("$base-name.sqlite");

    my Int $counter = 1;

    while $backup.e {
        $backup = $backup-dir.add(
            "$base-name-$counter.sqlite"
        );
        $counter++;
    }

    # The sqlite3 dot-command accepts a quoted filename.
    # Reject embedded quotes and newlines rather than
    # risking an incorrectly parsed backup destination.
    die 'Unsupported character in backup path'
        if $backup.Str.contains("'")
            or $backup.Str.contains("\n")
            or $backup.Str.contains("\r");

    my Str $command =
        ".backup '{$backup.Str}'";

    my $result = run(
        'sqlite3',
        $database.Str,
        $command,
        :out,
        :err
    );

    my Str $stdout = $result.out.slurp-rest;
    my Str $stderr = $result.err.slurp-rest;

    die "SQLite backup failed: $stderr"
        unless $result.exitcode == 0
            and $backup.f;

    # Verify integrity before reporting success.
    my $check = run(
        'sqlite3',
        $backup.Str,
        'PRAGMA integrity_check;',
        :out,
        :err
    );

    my Str $integrity =
        $check.out.slurp-rest.trim;

    my Str $check-errors =
        $check.err.slurp-rest;

    die "Backup integrity check failed: "
        ~ "$integrity $check-errors"
        unless $check.exitcode == 0
            and $integrity eq 'ok';

    my $secure = run(
        'chmod', '600', $backup.Str
    );

    die "Unable to secure backup: $backup"
        unless $secure.exitcode == 0;

    return $backup;
}


# Back up the database associated with an existing
# SQLite connection, rather than trusting an account
# name supplied separately by the caller.

our sub backup-database(
    DB::SQLite:D $db --> IO::Path
) is export {

    # Obtain the filename directly from the database object.
    # Avoid opening another SQLite query connection.
    my IO::Path $database = $db.filename.IO.absolute.IO;
    die 'Cannot determine SQLite database filename'
        unless $database.Str.chars;

    die "Unexpected SQLite database: $database"
        unless $database.basename eq 'register.sqlite';

    my Str $account-id = $database.parent.basename;

    die "Invalid account ID: $account-id"
        unless $account-id ~~ /^ <[a..z 0..9 \-]>+ $/;

    # Check that the account-based backup will use
    # exactly the same database as this connection.

    my IO::Path $private-root =
        %*ENV<CHECKWRITER_PRIVATE>:exists
            && %*ENV<CHECKWRITER_PRIVATE>.chars
        ?? %*ENV<CHECKWRITER_PRIVATE>.IO
        !! $*HOME.add('.checkwriter');

    my IO::Path $expected = $private-root
        .add('accounts')
        .add($account-id)
        .add('register.sqlite')
        .absolute.IO;

    die "SQLite database path mismatch: $database"
        unless $database.Str eq $expected.Str;

    return backup-register($account-id);
}


# Execute an operation while holding an exclusive
# lock for the specified SQLite database.
#
# Cooperating Checkwriter processes use the same
# lock file, preventing overlapping modifications.

our sub with-database-lock(
    DB::SQLite:D $db,
    &operation
) is export {
    my IO::Path $database =
        $db.filename.IO.absolute.IO;

    die "Unexpected database: $database"
        unless $database.basename eq 'register.sqlite';

    my IO::Path $lock-file =
        $database.parent.add('register.lock');

    # Append mode avoids truncating an existing lock file.
    # The lock file persists between operations.
    my $handle = $lock-file.open(:a, :create);

    $handle.lock;

    LEAVE {
        $handle.unlock;
        $handle.close;
    }

    return operation();
}
