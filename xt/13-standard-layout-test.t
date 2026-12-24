use v6.d;
use Test;

use Checkwriter::Layout::Standard;
use Checkwriter::Layout::HancockWhitney;

plan 8;

my %standard = standard-layout();
my %hancock = hancock-whitney-layout();

is-deeply %standard<signature-line>, [355, 603, 560, 603],
    'Standard signature line uses approved coordinates';

is-deeply %standard<signature-label>, [425, 593],
    'Standard signature label uses approved coordinates';

is %standard<signature-line>[1], %standard<signature-line>[3],
    'Standard signature line is horizontal';

is %standard<signature-line>[1] - %standard<signature-label>[1], 10,
    'Signature label baseline is ten points below line';

is-deeply %hancock<signature-line>, %standard<signature-line>,
    'Hancock Whitney inherits standard signature line';

is-deeply %hancock<signature-label>, %standard<signature-label>,
    'Hancock Whitney inherits standard signature label';

is-deeply %hancock<micr>, [55, 561],
    'Existing Hancock Whitney MICR origin is unchanged';

is-deeply %hancock<amount-line>, [36, 642, 560, 642],
    'Existing amount line is unchanged';
