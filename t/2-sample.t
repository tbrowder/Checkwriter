use Test;
use Checkwriter::Config;
use Checkwriter::Layout;
use Checkwriter::MICR;

my %account = load-account('sample');
is canonical-account-id('standard'), 'sample', 'Standard alias';
is %account<name>, 'Santa Claus Industries', 'Sample owner';
is %account<routing>, '000000000', 'Dummy routing';
is %account<account>, '0000000000', 'Dummy account';
is %account<next-check-number>, '5001', 'Sample number';
my %layout = layout-for('sample');
my %original = layout-for('hancock-whitney');
ok %layout<perimeter>:exists, 'Sample perimeter';
nok %original<perimeter>:exists, 'Private layout unchanged';
for %original.keys.sort -> $key {
    is-deeply %layout{$key}, %original{$key}, "Shared geometry: $key";
}
is micr-line('sample', %account<routing>, %account<account>, '5001'),
    micr-line('hancock-whitney', %account<routing>, %account<account>, '5001'),
    'Shared MICR format';
done-testing;
