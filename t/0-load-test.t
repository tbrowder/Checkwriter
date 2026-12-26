use Test;

my @modules = [
    "Checkwriter",
    "Checkwriter::MICR",
    "Checkwriter::Layout",
    "Checkwriter::Layout::Fidelity",
    "Checkwriter::Layout::CharlesSchwab",
    "Checkwriter::Layout::HancockWhitney",
    "Checkwriter::Sample",
    "Checkwriter::Layout::Standard",
    "Checkwriter::Check",
    "Checkwriter::CheckState",
    "Checkwriter::Config",
    "Checkwriter::Register",
    "Checkwriter::Backup",
];

plan @modules.elems;

for @modules -> $m {
    use-ok $m, "Module '$m' used okay";
}
