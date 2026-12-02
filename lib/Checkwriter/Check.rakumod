unit module Checkwriter::Check;

use PDF::Lite;
use PDF::Font::Loader :load-font;
use PDF::Content::FontObj;

use Checkwriter::Config;
use Checkwriter::MICR;

sub integer-to-words(
    Int $number,
    --> Str
) is export {
    my @ones = <
        zero one two three four five six seven eight nine
        ten eleven twelve thirteen fourteen fifteen sixteen
        seventeen eighteen nineteen
    >;

    my @tens = <
        zero zero twenty thirty forty fifty sixty seventy
        eighty ninety
    >;

    if $number < 20 {
        return @ones[$number];
    }

    if $number < 100 {
        my Int $tens = $number div 10;
        my Int $ones = $number mod 10;
        my Str $words = @tens[$tens];

        if $ones {
            $words ~= '-' ~ @ones[$ones];
        }

        return $words;
    }

    if $number < 1_000 {
        my Int $hundreds = $number div 100;
        my Int $remainder = $number mod 100;
        my Str $words = @ones[$hundreds] ~ ' hundred';

        if $remainder {
            $words ~= ' ' ~ integer-to-words($remainder);
        }

        return $words;
    }

    if $number < 1_000_000 {
        my Int $thousands = $number div 1_000;
        my Int $remainder = $number mod 1_000;
        my Str $words = integer-to-words($thousands) ~ ' thousand';

        if $remainder {
            $words ~= ' ' ~ integer-to-words($remainder);
        }

        return $words;
    }

    if $number < 1_000_000_000 {
        my Int $millions = $number div 1_000_000;
        my Int $remainder = $number mod 1_000_000;
        my Str $words = integer-to-words($millions) ~ ' million';

        if $remainder {
            $words ~= ' ' ~ integer-to-words($remainder);
        }

        return $words;
    }

    die 'Amount is too large for this version of Checkwriter';
}

sub amount-to-words(
    Str $amount,
    --> Str
) is export {
    my Str $clean = $amount;
    $clean .= subst(',', '', :g);
    $clean .= subst('$', '', :g);
    $clean .= trim;

    die "Invalid amount '$amount'"
        unless $clean ~~ /^ \d+ [ '.' \d ** 1..2 ]? $/;

    my @parts = $clean.split('.');
    my Int $dollars = @parts[0].Int;
    my Int $cents = 0;

    # todo: 01 instead of 1
    if @parts.elems > 1 {
        my Str $cent-part = @parts[1];

        if $cent-part.chars == 1 {
            $cent-part ~= '0';
        }

        $cents = $cent-part.Int;
    }

    my Str $fraction = $cents == 0
        ?? 'no/100'
        !! "$cents/100";
    if $fraction ~~ /^ \d '/100' $/ {
        $fraction = '0' ~ $fraction
    }

    return integer-to-words($dollars).uc ~ " and $fraction";
}

sub formatted-amount(
    Str $amount,
    --> Str
) is export {
    my Str $clean = $amount;
    $clean .= subst(',', '', :g);
    $clean .= subst('$', '', :g);
    $clean .= trim;

    die "Invalid amount '$amount'"
        unless $clean ~~ /^ \d+ [ '.' \d ** 1..2 ]? $/;

    my @parts = $clean.split('.');
    my Str $dollars = @parts[0];
    my Str $cents = '00';

    if @parts.elems > 1 {
        $cents = @parts[1];

        if $cents.chars == 1 {
            $cents ~= '0';
        }
    }

    my Str $grouped = '';

    while $dollars.chars > 3 {
        my Str $group = $dollars.substr($dollars.chars - 3);
        $dollars = $dollars.substr(0, $dollars.chars - 3);
        $grouped = ',' ~ $group ~ $grouped;
    }

    '$' ~ $dollars ~ $grouped ~ '.' ~ $cents;
}

sub draw-line(
    $gfx,
    Numeric $x1,
    Numeric $y1,
    Numeric $x2,
    Numeric $y2,
    Bool :$hairline = False,
) is export {
    if $hairline {
        $gfx.SetLineWidth(0);
    }

    $gfx.MoveTo($x1, $y1);
    $gfx.LineTo($x2, $y2);
    $gfx.Stroke;

    if $hairline {
        $gfx.SetLineWidth(1);
    }

}

sub masked-micr(
    Str:D $line,
    --> Str
) is export {
    my Str $masked = '';

    for $line.comb -> $glyph {
        given $glyph {
            when MICR-TRANSIT {
                $masked ~= 'T';
            }

            when MICR-ON-US {
                $masked ~= 'O';
            }

            when MICR-AMOUNT {
                $masked ~= 'A';
            }

            when MICR-DASH {
                $masked ~= 'D';
            }

            when /\d/ {
                $masked ~= '#';
            }

            default {
                $masked ~= $glyph;
            }
        }
    }

    $masked;
}

sub show-glyph(
    $font,
    Str:D $character,
) is export {
    my Str $encoded = $font.encode($character);

    die "Unexpected encoding for '$character'"
        unless $encoded.chars == 1;

    my Int $index = $encoded.ord;
    my $glyph = $font.glyph($index);

    say "Character '$character' U+{$character.ord.fmt('%04X')}:";
    say "    encoded       = {$index.fmt('%3d')}";
    say "    glyph         = {$glyph.raku}";
    say "    glyph-width   = {$font.glyph-width($character)}";
    say "    stringwidth   = {$font.stringwidth($character)}";
}

sub draw-micr-comparison(
    $page,
    $body-font,
    --> Nil
) {
    my Str $sample =
        '0123456789'
        ~ MICR-TRANSIT ~ '123456789' ~ MICR-TRANSIT
        ~ MICR-ON-US ~ '123456789' ~ MICR-ON-US;

    my @font-specs = (
        {
            label => 'Nimra (public)',
            path  => %?RESOURCES<fonts/Nimra-Regular.otf>,
            size  => 10,
            gnu   => False,
        },
        {
            label => 'MICRStd (private)',
            path  => private-micr-font(),
            size  => 13.33,
            gnu   => False,
        },
        {
            label => 'GnuMICR (private)',
            path  => gnumicr-font(),
            size  => 13.33,
            gnu   => True,
        },
    );

    my Numeric $start-x = 36;
    my Numeric $start-y = 105;

    for @font-specs.kv -> $index, %spec {
        my Numeric $y = $start-y - $index * 30;

        unless %spec<path>.defined && %spec<path>.IO.f {
            $page.text: -> $txt {
                $txt.font = $body-font, 8;
                $txt.say(
                    "%spec<label> - font unavailable",
                    :position[$start-x, $y],
                );
            };
            next;
        }

        my $font = load-font :file(%spec<path>.IO.Str);

        my Str $render-sample =
            %spec<gnu>
                ?? encode-gnumicr($sample)
                !! $sample;

        $page.text: -> $txt {
            $txt.font = $body-font, 8;
            $txt.say(
                "%spec<label> - %spec<size> pt",
                :position[$start-x, $y + 15],
            );

            $txt.font = $font, %spec<size>;

            my Numeric $x = $start-x;

            for $render-sample.comb -> $glyph {
                if $glyph ne ' ' {
                    $txt.say(
                        $glyph,
                        :position[$x, $y],
                    );
                }

                $x += MICR-PITCH;
            }
        };

        $page.graphics: -> $gfx {
            my Numeric $x = $start-x;

            for 0 .. $render-sample.chars -> $cell {
                draw-line(
                    $gfx,
                    $x,
                    $y - 3,
                    $x,
                    $y + %spec<size> + 3,
                    :hairline,
                );

                $x += MICR-PITCH;
            }

            draw-line(
                $gfx,
                $start-x,
                $y,
                $x,
                $y,
                :hairline,
            );
        };
    }

    return;
}

sub create-check(
    %account,
    %layout,
    Str:D :$account-id!,
    Str:D :$output!,
    IO::Path:D :$micr-font-file!,
    Str:D :$date!,
    Str:D :$payee!,
    Str:D :$amount!,
    Str   :$memo = '',
    Bool  :$debug-micr = False,
    Bool  :$test-mode = False,
    Str   :$micr-font-label = '',
    --> IO::Path
) is export {
    my Str $number = %account<next-check-number>.Str;
    my Str $amount-words = amount-to-words($amount);
    my Str $numeric-amount = formatted-amount($amount);

    my PDF::Content::FontObj $micr-font =
        load-font :file($micr-font-file.Str);

    my Numeric $micr-font-size =
        ($micr-font-file.basename eq 'GnuMICR.ttf'
        or $micr-font-file.basename eq 'MICRStd.otf')
            ?? 13.33
            !! MICR-FONT-SIZE;

    my PDF::Lite $pdf .= new;
    $pdf.media-box = 'Letter';

    my PDF::Lite::Page $page = $pdf.add-page;
    my $body-font = $pdf.core-font(:family<Helvetica>);
    my $bold-font = $pdf.core-font(:family<Helvetica>, :weight<bold>);

    if $account-id eq 'sample' {
        $page.text: -> $txt {
            $txt.font = $bold-font, 12;
            $txt.say('VOID - SAMPLE - NOT NEGOTIABLE',
                :position[306, 710], :align<center>);
        };
    }
    elsif $test-mode {
        $page.text: -> $txt {
            $txt.font = $bold-font, 48;
            $txt.say(
                'VOID',
                :position[225, 668],
            );

            $txt.font = $bold-font, 10;
            $txt.say(
                'Sample check - not negotiable',
                :position[205, 643],
            );
        };
    }

    $page.text: -> $txt {
        my ($x, $y) = |%layout<account-block>;
        my Numeric $line-space = %layout<account-line-space>;

        $txt.font = $bold-font, 11;
        $txt.say(%account<name>, :position[$x, $y]);
        $y -= $line-space;

        if %account<name2>:exists
                and %account<name2>.Str.chars {
            $txt.say(%account<name2>, :position[$x, $y]);
            $y -= $line-space;
        }

        $txt.font = $body-font, 9;
        $txt.say(%account<address>, :position[$x, $y]);
        $y -= $line-space;

        if %account<address2>:exists
                and %account<address2>.Str.chars {
            $txt.say(%account<address2>, :position[$x, $y]);
            $y -= $line-space;
        }

        $txt.say(%account<city-state-zip>, :position[$x, $y]);

        $txt.font = $bold-font, 9;
        $txt.say(%account<bank-name>, :position(%layout<bank-name>));

        $txt.font = $body-font, 8;
        $txt.say(%account<bank-address>, :position(%layout<bank-address>));

        if %account<bank-address2>:exists
                and %account<bank-address2>.Str.chars {
            $txt.say(
                %account<bank-address2>,
                :position(%layout<bank-address2>),
            );
        }

        $txt.font = $bold-font, 11;
        $txt.say(
            $number,
            :position(%layout<check-number>),
            :align<right>,
        );

        $txt.font = $body-font, 11;
        $txt.say('Date:', :position(%layout<date-label>));
        $txt.say(
            $date,
            :position(%layout<date>),
            :align<right>,
        );

        $txt.font = $body-font, 8;
        $txt.say('PAY TO THE', :position(%layout<payee-label-1>));
        $txt.say('ORDER OF', :position(%layout<payee-label-2>));

        $txt.font = $body-font, 11;
        $txt.say($payee, :position(%layout<payee>));

        $txt.font = $bold-font, 12;
        $txt.say(
            $numeric-amount,
            :position(%layout<numeric-amount>),
            :align<right>,
        );

        # todo: asterisks to be vertically centered and fill horizontal space
        my Str $written-line =
            $amount-words ~ ' DOLLARS ' ~ ('*' x 18);

        $txt.font = $bold-font, 11;
        $txt.say($written-line, :position(%layout<written-amount>));

        $txt.font = $body-font, 8;
        $txt.say('MEMO', :position(%layout<memo-label>));

        if $memo.chars {
            $txt.font = $body-font, 9;
            $txt.say($memo, :position(%layout<memo>));
        }

        $txt.font = $body-font, 8;
        $txt.say(
            'AUTHORIZED SIGNATURE',
            :position(%layout<signature-label>),
        );
    };

    $page.graphics: -> $gfx {
        draw-line($gfx, |%layout<payee-line>);
        draw-line($gfx, |%layout<amount-line>);
        draw-line($gfx, |%layout<signature-line>);

        if %layout<perimeter>:exists {
            my ($left, $bottom, $right, $top) = |%layout<perimeter>;
            $gfx.SetLineWidth(0.5);
            $gfx.MoveTo($left, $bottom);
            $gfx.LineTo($right, $bottom);
            $gfx.LineTo($right, $top);
            $gfx.LineTo($left, $top);
            $gfx.LineTo($left, $bottom);
            $gfx.Stroke;
            $gfx.SetLineWidth(1);
        }
    };

    my Str $line = micr-line(
        $account-id,
        %account<routing>.Str,
        %account<account>.Str,
        $number,
    );

    my Str $render-line =
        $micr-font-file.basename eq 'GnuMICR.ttf'
            ?? encode-gnumicr($line)
            !! $line;

    my ($micr-x, $micr-y) = |%layout<micr>;

    $page.text: -> $txt {
        $txt.font = $micr-font, $micr-font-size;

        =begin comment
        my Numeric $x = $micr-x;

        for $render-line.comb -> $glyph {
            if $glyph ne ' ' {
                $txt.say($glyph, :position[$x, $micr-y]);
            }

            $x += MICR-PITCH;
        }
        =end comment

        my Numeric $x = $micr-x;
        my Int $index = 0;

        my Int $account-start =
        1 + %account<routing>.Str.chars + 1 + 2;

        my Int $check-start =
        $account-start + %account<account>.Str.chars + 1 + 3;

        for $render-line.comb -> $glyph {
            my Numeric $offset = 0;

            if $account-id eq 'hancock-whitney' or $account-id eq 'sample' {
                if $index >= $check-start {
                    $offset = 90;
                }
                elsif $index >= $account-start {
                    $offset = 81;
                }
            }

            if $glyph ne ' ' {
                $txt.say(
                    $glyph,
                    :position[$x + $offset, $micr-y],
                );
            }

            $x += MICR-PITCH;
            $index++;
        }
    };

    if $debug-micr {
        constant DEBUG-X     = 36;
        constant DEBUG-Y     = 360;
        constant DEBUG-RIGHT = 468;

        my Int $glyph-count = $line.chars;
        my Numeric $chunk-width =
            $glyph-count * MICR-PITCH;

        my Str $pattern = masked-micr($line);

        $page.graphics: -> $gfx {
            draw-line(
                $gfx,
                DEBUG-X,
                DEBUG-Y,
                DEBUG-RIGHT,
                DEBUG-Y,
            );
        };

        my @debug-lines = (
            'MICR DEBUG INFORMATION',
            "Font:          $micr-font-label",
            "Font file:     {$micr-font-file.basename}",
            "Generated:     {DateTime.now}",
            "Font size:     {$micr-font-size} pt",
            "Glyph pitch:   {MICR-PITCH} pt",
            "MICR X/Y:      $micr-x / $micr-y pt",
            "Glyph count:   $glyph-count",
            "Chunk width:   {$chunk-width.fmt('%.2f')} pt",
            "Chunk height:  {$micr-font-size} pt (nominal)",
            "Pattern:       $pattern",
            "Account:       $account-id",
            "Check number:  $number",
        );

        $page.text: -> $txt {
            $txt.font = $body-font, 8;

            my Numeric $y = DEBUG-Y - 14;

            for @debug-lines -> $debug-line {
                $txt.say(
                    $debug-line,
                    :position[DEBUG-X, $y],
                );

                $y -= 11;
            }
        };

        #
        # Diagnostic MICR specimen below the check.
        #
        my Numeric $specimen-x = $micr-x;
        constant SPECIMEN-Y = 380;

        $page.text: -> $txt {
            $txt.font = $micr-font, $micr-font-size;

            my Numeric $x = $specimen-x;;

            for $render-line.comb -> $glyph {
                if $glyph ne ' ' {
                    $txt.say(
                        $glyph,
                        :position[$x, SPECIMEN-Y],
                    );
                }

                $x += MICR-PITCH;
            }
        };

        $page.graphics: -> $gfx {
            #
            # Specimen baseline.
            #
            draw-line(
                $gfx,
                $specimen-x,
                SPECIMEN-Y,
                $specimen-x + $chunk-width,
                SPECIMEN-Y,
                :hairline,
            );

            #
            # Fixed 9-point character-cell boundaries.
            #
            my Numeric $x = $specimen-x;

            for 0 .. $glyph-count -> $cell {
                draw-line(
                    $gfx,
                    $x,
                    SPECIMEN-Y - 3,
                    $x,
                    SPECIMEN-Y + $micr-font-size + 3,
                    :hairline,
                );

                $x += MICR-PITCH;
            }
        };

    }

    if $test-mode and $account-id ne 'sample' {
        draw-micr-comparison($page, $body-font);
    }

    my IO::Path $output-file = $output.IO;

    $output-file.parent.mkdir unless $output-file.parent.e;
    $pdf.save-as($output-file.Str);

    $output-file = $output-file.IO;
}
