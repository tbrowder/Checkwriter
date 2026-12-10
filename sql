Santa's Checkwriter - Part 2
============================

**The Nitty Gritty Work**

	or

**From Check-writing to Accounting**

The *Checkwriter* system is working fine for one-off check creation,
but it needs to be finished into a complete, usable product in the
modern accounting process for personal or business use.

### More work for Santa’s elves

Following the successful initial development of the Raku *Checkwriter*
module to print a cashable check, Santa’s finance department knew that
merely producing checks was not enough.  As one of the accounting
elves pointed out, every check written also required an entry in the
appropriate check register. Furthermore, deposits had to be recorded,
account balances maintained, and mistakes corrected.

The first step is to enhance *Checkwriter* to ensure both personal and
company use can go from check-writing to managing and tracking all the
data and stages of processing of a single check.

Life cycle of a check
---------------------

The check for a given account and amount is printed and signed by an
authorized person. It is convenient to have a bank-approved signature
stamp obtained for ease of check production. Of course the stamp must
be under strict control.  An excellent and inexpensive choice is
currently available at Amazon:

Promot P4-1847
Custom Signature Stamp
Personalized Self Inking Stamp (Medium)
Refillable Ink Pad
Cost: $12.25 from Amazon on Dec 1, 2026

The register
------------

Check data will be kept in a relational database with
the following code showing the pertinent transactions:

```Raku
unit module Checkwriter::Register;

use DB::SQLite;

our sub open-register(
    Str:D $account-id = 'hancock-whitney' # unique name for the target bank
    --> DB::SQLite
) is export {
    die "Invalid account ID"
        unless $account-id ~~ /^ <[a..z 0..9 \-]>+ $/;

    my $root = %*ENV<HOME>.IO
        .add('.checkwriter')
        .add('accounts')
        .add($account-id);

    $root.mkdir(:parents) unless $root.d;

    my $database = $root.add('register.sqlite');

    my DB::SQLite $db = DB::SQLite.new(
        :filename($database.Str)
    );

    $db.execute(q:to/SQL/);
        CREATE TABLE IF NOT EXISTS transactions (
            id           INTEGER PRIMARY KEY,
            date         TEXT NOT NULL,
            kind         TEXT NOT NULL,
            check_number TEXT,
            description  TEXT NOT NULL,
            amount_cents INTEGER NOT NULL,
            cleared      INTEGER NOT NULL DEFAULT 0
        )
        SQL

    return $db;
}

our sub amount-to-cents(
    Str:D $amount --> Int
) is export {
    die "Invalid monetary amount: $amount"
        unless $amount ~~ /^ \d+ [ '.' \d ** 1..2 ]? $/;

    my Rat $value = $amount.Rat;

    return ($value * 100).Int;
}

our sub set-opening-balance(
    DB::SQLite:D $db,
    Str:D $amount --> Nil
) is export {
    my Int $count = $db.query(
        'SELECT COUNT(*) FROM transactions'
    ).value.Int;

    die "Register already contains transactions"
        if $count > 0;

    my Int $cents = amount-to-cents($amount);

    $db.query(
        'INSERT INTO transactions
         (date, kind, description, amount_cents, cleared)
         VALUES (?, ?, ?, ?, ?)',
        Date.today.Str,
        'opening',
        'Opening balance',
        $cents,
        1
    );

    return;
}

our sub add-deposit(
    DB::SQLite:D $db,
    Str:D $description,
    Str:D $amount,
    Str:D :$date = Date.today.Str
    --> Nil
) is export {
    die "Description cannot be empty"
        unless $description.trim.chars;

    my Int $cents = amount-to-cents($amount);

    die "Deposit must be greater than zero"
        unless $cents > 0;

    die "Invalid date: $date"
        unless $date ~~ /^ \d ** 4 '-' \d ** 2 '-' \d ** 2 $/;

    Date.new($date);

    $db.query(
        'INSERT INTO transactions
         (date, kind, description, amount_cents)
         VALUES (?, ?, ?, ?)',
        $date,
        'deposit',
        $description,
        $cents
    );

    return;
}

our sub register-balance(
    DB::SQLite:D $db --> Int
) is export {
    my $balance = $db.query(
        'SELECT COALESCE(SUM(amount_cents), 0)
         FROM transactions'
    ).value;

    return $balance.Int;
}

```

In the process of preparing a check (commonly called "cutting"), it
will go through several stages in its journey to its final entry in
the accounting cycle.

1. Prepare the check

Using *Checkwriter* enter the check number, date, amount, payee, and
memo data.  Note the check number is automatically the next one
available. It may be overriden if need be.  The dialog will ask for
the user's name for the register.  The output is a PDF which is
printed on check paper.

2. Process the check

Approve the printed check and deliver it to the recipient.

3. Check for satisfactory payment

If the bank shows it cashed, update the database register accordingly.
Otherwise, take appropriate steps to correct the situation.

Usage Notes
-----------

There some features of Raku that make it particularly
attractive for such an accounting programming task:

- Native Unicode support (for multi-language use)
- Rational arithmetic for monetary calculations
- Easily constructed classes
- Powerful regular expressions for input validation
- Named arguments and convenient command-line processing
- Readily available PDF-generation modules
- Flexible handling of configuration data

Another feature, particularly appreciated by Santa's elves, is the
ability to use hyphens in variable, method, and subroutine names.

For example:

```raku
my $check-number = 1290;
my $check-amount = 125.37;
my $payee = 'North Pole Hardware';
```

Other construction details
--------------------------

### MICR — Magnetic Ink Character Recognition

The E-13B character set is a standardized 14-character MICR font
used primarily on bank checks and payment documents in the
United States, Canada, the UK, Australia, and several other
countriesE-13B character set is a standardized 14-character MICR font
used primarily on bank checks and payment documents in the
United States, Canada, the UK, Australia, and several other
countries. See Wikipedia for much more detail.

In addition to the ten decimal digits, the E-13B character set
contains four special symbols. Conveniently, those symbols have
Unicode representations.

```raku
constant TRANSIT = "\x[2446]";
constant ON-US   = "\x[2447]";
constant AMOUNT  = "\x[2448]";
constant DASH    = "\x[2449]";
```

The symbols are:

| Symbol | Name |
| --- | --- |
| ⑆ | Transit |
| ⑇ | On-us |
| ⑈ | Amount |
| ⑉ | Dash |

Unlike ordinary text, MICR characters require careful
positioning in order to be read correctly. Consequently, 
*Checkwriter* provides diagnostic facilities
to examine and modify the placement of individual characters.

Producing a visually attractive check and producing a reliably
machine-readable check are two somewhat different problems!

Although an experimental check printed without magnetic ink was
successfully processed by the target bank, that experience does not guarantee acceptance
by other banks. Users should consult their financial institutions
before using self-printed checks.

The current *Checkwriter* uses the same check pattern for common
elements used for a new checking account. Only the account name,
address, routing and account MICR numbers, and bank name are different
for a new company or bank. That resulting check should be
accetable since the actual design is not critcal in the
machine reading process. 

Here is an example of a check prepared for another company
that would be produced by degault:

   XXXXXXXXXXXX




But in all cases the target institution
should be consulted.

The process followed by the author to get the first check approved was:

1. Select a suitable vendor who would accept the challenge of a
   possible rejected check. Assure him or her that they would be paid
   with a known good check in case of a failure of the new check to be cleared
   at their bank.

2. Have the check pass the local bank's optical scanning process
   successfully. This step took two visits to the local bank.

3. Pay a vendor with the check and remind him or her of the possibilty
   that it could be rejected.

4. See confirmation that the check was accepted in your
   bank as a withdrawal.

The author is happy to help a user
adapt to using the system.


Summary
-------

Raku is a wonderful programming language, and it makes life easy for
many useful tasks as demonstrated by the check creation
and accounting module, *Checkwriter*. Santa was again grateful 
he had approved Raku as the primary computing language
in the modernization of his industry.


Epilogue
--------

Don't forget the "reason for the season:" ✝

As I always end these jottings, in the words of Charles Dickens' Tiny
Tim, "**may God bless Us, Every one!**" [1]

Footnotes
---------

1. *A Christmas Carol*, a short story by Charles Dickens (1812-1870), a well-known and popular Victorian author whose many works include *The Pickwick Papers*, *Oliver Twist*, *David Copperfield*, *Bleak House*, *Great Expectations*, and *A Tale of Two Cities*.
