use Test;


#!/usr/bin/env raku

use Test;

use lib 'lib';

use Checkwriter::Check;
use Checkwriter::Config;
use Checkwriter::Layout;

constant ACCOUNT-ID   = 'sample';
constant CHECK-NUMBER = '1290';
constant PAYEE        = 'Sample Payee';
constant AMOUNT       = '500.00';

my %account = load-account(ACCOUNT-ID);
my %layout  = layout-for(ACCOUNT-ID);

# Modify only the in-memory sample account.
%account<next-check-number> = CHECK-NUMBER;

my IO::Path $font-file =
    $*PROGRAM.parent.parent
    .add('resources')
    .add('fonts')
    .add('Nimra-Regular.otf');

ok $font-file.f, 'Bundled Nimra MICR font exists';

my Str $output = 'micr-debug-nimra.pdf';
my Str $date   = Date.today.Str;

if $font-file.f {
    lives-ok {
        create-check(
            %account,
            %layout,
            :account-id(ACCOUNT-ID),
            :$output,
            :micr-font-file($font-file),
            :$date,
            :payee(PAYEE),
            :amount(AMOUNT),
            :memo('Nimra MICR diagnostic'),
            :debug-micr,
            :test-mode,
            :micr-font-label('Nimra-Regular'),
        );
    }, 'Nimra diagnostic PDF generated successfully';

    ok $output.IO.f, 'Diagnostic PDF exists';
}

done-testing;
