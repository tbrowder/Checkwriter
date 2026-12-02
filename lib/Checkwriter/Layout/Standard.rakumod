unit module Checkwriter::Layout::Standard;

use Checkwriter::Layout::HancockWhitney;

our sub standard-layout(--> Hash) is export {
    my %layout = hancock-whitney-layout();
    %layout<perimeter> = [9, 540, 603, 783];
    return %layout;
}
