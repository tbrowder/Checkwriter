unit module Checkwriter::Layout::HancockWhitney;

use Checkwriter::Layout::Standard;

# Hancock Whitney is the reference layout for the public standard.
# Bank-specific differences can override keys here in the future.
our constant %LAYOUT = %( |standard-layout() );

our sub hancock-whitney-layout(--> Hash) is export {
    %LAYOUT.Hash;
}
