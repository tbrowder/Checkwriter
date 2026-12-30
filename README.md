[![Actions Status](https://github.com/tbrowder/Checkwriter/actions/workflows/linux.yml/badge.svg)](https://github.com/tbrowder/Checkwriter/actions) [![Actions Status](https://github.com/tbrowder/Checkwriter/actions/workflows/macos.yml/badge.svg)](https://github.com/tbrowder/Checkwriter/actions) [![Actions Status](https://github.com/tbrowder/Checkwriter/actions/workflows/windows.yml/badge.svg)](https://github.com/tbrowder/Checkwriter/actions)

NAME
====

Checkwriter - Create PDF checks and maintain a local SQLite check register.

DESCRIPTION
===========

Checkwriter is a Raku application for preparing personal and business checks as PDF documents. It supports multiple account layouts, interactive check creation, check-number management, reprinting and voiding pending checks, recording issued and cashed checks, and batch printing from a payee list.

The default output uses US Letter paper with one check at the top of the page, for single-check security stock. The PDF uses the bundled Nimra E-13B MICR font; users do not have to supply or select a separate MICR font.

Checkwriter is intended for US-style checks. Printed MICR characters and check layouts still need to be evaluated by the user's financial institution. A PDF that looks correct is not a guarantee of bank acceptance.

See [Technical information](./TECHNICAL.md) for layout and MICR details.

SYNOPSIS
========

From an installed distribution:

    checkwriter -h
    checkwriter -p sample.pdf
    checkwriter -a=h check.pdf
    checkwriter -s
    checkwriter -r reprint.pdf
    checkwriter -c
    checkwriter -v
    checkwriter -k=5001

From the source repository, before installation, use `raku -Ilib bin/checkwriter` in place of `checkwriter`.

The repository also includes a batch-printing helper:

    bin/checkwriter-batch payees.txt

Run that helper from the repository root. It is separate from the `checkwriter` executable listed for installation in `META6.json`.

INSTALLATION
============

Install a suitable Raku compiler and the `zef` package manager. Once the distribution has been published, the intended installation command is:

    zef install Checkwriter

Until publication, clone the source repository and install or test locally:

    git clone https://github.com/tbrowder/Checkwriter.git
    cd Checkwriter
    zef test .
    zef install .

Runtime Raku dependencies are declared in `META6.json`. Checkwriter bundles its MICR font at `resources/fonts/Nimra-Regular.otf`, together with the font's licensing information. No external MICR font installation or font selection option is required. Other operating-system libraries may be required by the PDF dependencies; consult their installation diagnostics if `zef` reports a missing native library.

PUBLIC SAMPLE CHECK
===================

Create a fictional, non-negotiable example before configuring an actual account:

    checkwriter -p sample.pdf

The sample uses Santa's North Pole Bank & Trust and dummy banking details. It does not require a private account configuration and does not consume a real check number. It is for layout evaluation only; do not attempt to deposit or negotiate it.

PRIVATE ACCOUNT CONFIGURATION
=============================

Account information is kept outside the public distribution, by default under the user's private directory:

    ~/.checkwriter/accounts/

Each configured account has its own directory and an `account.json` file. The local SQLite register is stored as `register.sqlite` in that account's directory. For example using Hancock Whitney as one's bank:

    ~/.checkwriter/accounts/hancock-whitney/account.json
    ~/.checkwriter/accounts/hancock-whitney/register.sqlite

The account JSON contains private information used to render checks, including the account holder's name and address, bank details, and routing and account numbers. Do **NOT** copy real account files, register databases, backup files, or completed checks into a public Git repository.

The currently supported account-layout selectors are:

<table class="pod-table">
<tbody>
<tr> <td>Selector</td> <td>Layout</td> </tr> <tr> <td>h</td> <td>Hancock Whitney (default)</td> </tr> <tr> <td>f</td> <td>Fidelity</td> </tr> <tr> <td>s</td> <td>Charles Schwab</td> </tr>
</tbody>
</table>

These names identify available layout codes. Users must supply their own valid account data, verify institution-specific requirements, and obtain their bank's approval when necessary. (The author is happy to help if need be.)

The `CHECKWRITER_PRIVATE` environment variable can override the private data root for controlled testing. Avoid setting this variable for ordinary production use unless its target and contents are deliberately configured. **Never experiment with check numbering against a live register**.

CREATING AND MANAGING CHECKS
============================

Create a check
--------------

    checkwriter -a=h check.pdf # 'h' is a code for the target account

The interactive program asks for the date, payee, amount, memo, and appropriate transaction information. It writes the PDF and records a pending check in the selected account's SQLite register. The register, rather than a copied JSON field, controls subsequent check numbers.

Only one check may be pending at a time in an account. Review the PDF before marking it issued. Keep output PDFs secure: they may display sensitive financial information.

Show check status
-----------------

    checkwriter -s

Displays the pending-check state and the next check number for the selected account. Add `-a=X` to select another account with code X..

Reprint or resolve a pending check
----------------------------------

    checkwriter -r replacement.pdf
    checkwriter -c
    checkwriter -v

`-r` regenerates the pending check without creating a second register entry. `-c` confirms that the pending check was issued (consumed), and records its payment. `-v` voids a pending check; a voided pending check is not entered as a payment. These operations may request confirmation from the user.

Do not use `-c` merely because a PDF was generated. Confirm that the corresponding check has actually been issued.

Mark a check as cashed
----------------------

    checkwriter -k=5001

Marks an issued check as cashed in the register. Clearing a check must not record a second payment for the same check.

Check states
------------

    pending  -> consumed -> cashed
        |
        +----> voided

A check number is not reused merely because a check is voided.

BATCH PRINTING
==============

The repository includes `bin/checkwriter-batch`, a Bash helper for creating a series of checks with a common date, amount, and memo. The payees come from a UTF-8 plain-text file with one payee per line. Empty lines and lines beginning with `#` are ignored.

For example, `payees.txt` might contain:

    # Example recipients; use fictional names when testing
    Arthur P. Snowfield
    Clara M. Winterbrook
    Benjamin T. Evergreen
    Eleanor F. Frostwood

From the repository root, run:

    bin/checkwriter-batch payees.txt

The helper displays the payee list and asks for confirmation. It then prompts for the shared values, generates each check separately, and asks for approval before recording each check as issued. Generated PDFs are placed in a dated `batch-checks-YYYY-MM-DD` directory by default.

If processing stops after a PDF is created but before issuance is confirmed, the corresponding check remains pending. Review its status and reprint or void it before attempting another check. The batch script must not be used to bypass this register safeguard.

Batch printing is an interactive repository utility, not yet advertised as a separately installed command. Its current implementation invokes `raku -Ilib bin/checkwriter`, so run it from a source checkout with Bash and the required Raku modules available. It operates on the default account selection; verify that this is the intended account before running a real batch.

REGISTER AND BACKUPS
====================

Each account's `register.sqlite` stores check records and financial transactions. The register tracks pending, consumed, voided, and cashed checks and maintains the next available number. Checkwriter also provides register operations for balances and deposits through its Raku modules.

Financial changes are coordinated with database locking and SQLite transactions, and the register implementation creates validated SQLite backups as part of protected financial operations. These protections do not replace independent backups of the complete private account directory.

Keep backups secure and test restoration before relying on them. Never publish database files or backup archives containing real account data.

PRINTING REQUIREMENTS
=====================

  * Use US Letter paper and check stock appropriate to the selected layout.

  * Print at **100%** with **no scaling**. In print dialogs, disable options such as "Fit to page" or "Shrink to printable area". Where supported by CUPS, use `print-scaling=none`.

  * For the tested Office Depot single-check stock, the check's bottom tear line is 3-41/64 inches below the top edge of the sheet. Verify the physical stock before relying on this measurement.

  * MICR placement is measured relative to the check's bottom cut/tear line, not merely the bottom of the Letter sheet. Do not assume that a visually centered MICR line is machine-readable.

  * Check the physical printed size, alignment, and bank acceptability before issuing checks. Ordinary laser-printer toner is not necessarily magnetic MICR toner; ask the institution about its requirements.

The included font is embedded in generated PDFs, but successful font embedding does not itself establish MICR reader compatibility.

TECHNICAL INFORMATION
=====================

See [TECHNICAL](./TECHNICAL.md) for the details of layout geometry, MICR characters and positioning, font handling, and PDF construction.

LIMITATIONS AND FUTURE WORK
===========================

Checkwriter currently targets US-style checks and the layouts explicitly implemented in the distribution. Other paper formats, institutions, currencies, and international check conventions require additional work and validation. Suggestions and tested contributions are welcome.

Note the author's three banks are represented in the current distribution. The process of getting a satisfactory process for a bank is a bit involved. This package will continue to be updated as improvements are made.

CONTRIBUTING
============

Bug reports, corrections, feature requests, and pull requests are welcome at [Checkwriter on GitHub](https://github.com/tbrowder/Checkwriter). When filing reports or attaching sample PDFs, remove or replace routing numbers, account numbers, addresses, signatures, and other private data.

LICENSE AND COPYRIGHT
=====================

Checkwriter is distributed under the Artistic License 2.0. See [LICENSE](./LICENSE).

The bundled Nimra font has its own license in `resources/fonts/OFL.txt`.

© 2020-2026, Thomas M. Browder, Jr. <tbrowder@acm.org>

