
unit module Checkwriter::Backup;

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
