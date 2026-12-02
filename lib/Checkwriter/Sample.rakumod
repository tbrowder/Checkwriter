unit module Checkwriter::Sample;

sub sample-account(--> Hash) is export {
    return %(
        name                => 'Santa Claus Industries',
        address             => '1 Snow Hill Way',
        'city-state-zip'    => 'North Pole',
        'bank-name'         => 'North Pole Bank & Trust',
        'bank-address'      => '',
        routing             => '000000000',
        account             => '0000000000',
        'next-check-number' => '5001',
    );
}
