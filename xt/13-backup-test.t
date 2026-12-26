
use v6.d;

use Test;
use Checkwriter::Backup;

plan 7;

my IO::Path $root =
    $*TMPDIR.add("checkwriter-backup-test-$*PID");

my IO::Path $account-dir = $root
    .add('accounts')
    .add('backup-test');

LEAVE {
    if $root.d {
        my $result = run(
            'rm', '-r', '--', $root.Str
        );

        warn "Could not remove test directory: $root"
            unless $result.exitcode == 0;
    }
}

$account-dir.mkdir(:parents);

my IO::Path $database =
    $account-dir.add('register.sqlite');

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
}

my $created = run(
    'sqlite3',
    $database.Str,
    'CREATE TABLE example (id INTEGER PRIMARY KEY);
     INSERT INTO example VALUES (12345);'
);

is $created.exitcode, 0,
    'Created disposable SQLite database';

my IO::Path $backup = backup-register('backup-test');

ok $backup.f,
    'Backup file exists';

ok $backup.s > 0,
    'Backup file is not empty';

my IO::Path $backup-dir =
    $account-dir.add('backups');

ok $backup-dir.d,
    'Backup directory exists';

my $check = run(
    'sqlite3',
    $backup.Str,
    'PRAGMA integrity_check;',
    :out
);

is $check.out.slurp-rest.trim, 'ok',
    'Backup passes integrity check';

my $query = run(
    'sqlite3',
    $backup.Str,
    'SELECT id FROM example;',
    :out
);

is $query.out.slurp-rest.trim, '12345',
    'Backup preserves original data';

my IO::Path $second = backup-register('backup-test');

ok $second.f && $second.Str ne $backup.Str,
    'Second backup has a distinct filename';
