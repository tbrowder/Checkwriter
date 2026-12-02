unit module Checkwriter::Config;

use JSON::Fast;
use Checkwriter::Sample;

sub canonical-account-id(
    Str $id is copy,
    --> Str
) is export {
    $id .= lc;

    given $id {
        when 'sample' | 'standard' {
            return 'sample';
        }

        when 'h' | 'hancock-whitney' {
            return 'hancock-whitney';
        }

        when 'f' | 'fidelity' {
            return 'fidelity';
        }

        when 's' | 'c' | 'charles-schwab' {
            return 'charles-schwab';
        }

        default {
            die "Unknown account '$id'";
        }
    }
}

sub private-root(--> IO::Path) is export {
    if %*ENV<CHECKWRITER_PRIVATE>:exists
            and %*ENV<CHECKWRITER_PRIVATE>.chars {
        return %*ENV<CHECKWRITER_PRIVATE>.IO;
    }

    $*HOME.add('.checkwriter');
}

sub account-dir(
    Str $account-id,
    --> IO::Path
) is export {
    private-root().add('accounts').add($account-id);
}

sub load-account(
    Str $account-id,
    --> Hash
) is export {
    return sample-account() if $account-id eq 'sample';

    my IO::Path $file =
        account-dir($account-id).add('account.json');

    die "Missing account file '$file'"
        unless $file.f;

    from-json($file.slurp).Hash;
}

sub private-micr-font(--> IO::Path) is export {
    private-root().add('fonts').add('MICRStd.otf');
}

sub gnumicr-font(--> IO::Path) is export {
    private-root().add('fonts').add('GnuMICR.ttf');
}
