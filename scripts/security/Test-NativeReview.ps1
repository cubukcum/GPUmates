# Exercise release decisions without a network request or a copy of a CVE feed.
[CmdletBinding()]
param()
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'NativeAdvisoryReview.ps1')

function New-ExampleFeed {
    [pscustomobject]@{
        version = '2.0'
        totalResults = 1
        startIndex = 0
        vulnerabilities = @([pscustomobject]@{
            cve = [pscustomobject]@{
                id = 'CVE-2099-0001'
                descriptions = @([pscustomobject]@{ lang = 'en'; value = 'Example advisory' })
                configurations = @([pscustomobject]@{ versionEndExcluding = 'b100' })
            }
        })
    }
}

$Review = [pscustomobject]@{
    id = 'CVE-2099-0001'
    decision = 'outside-range'
    reason = 'Example only.'
    sha256 = Get-NvdReviewSignature (New-ExampleFeed).vulnerabilities[0].cve
}
Confirm-NvdReview -Feed (New-ExampleFeed) -Review $Review 6>$null

foreach ($Case in 'new','description','range','truncated','missing','unresolved') {
    $Feed = New-ExampleFeed
    $Records = @($Review.PSObject.Copy())
    switch ($Case) {
        'new' {
            $Other = (New-ExampleFeed).vulnerabilities[0]
            $Other.cve.id = 'CVE-2099-0002'
            $Feed.vulnerabilities += $Other
            $Feed.totalResults++
            $Expected = 'new or duplicate'
        }
        'description' {
            $Feed.vulnerabilities[0].cve.descriptions[0].value = 'Revised'
            $Expected = 'revised'
        }
        'range' {
            $Feed.vulnerabilities[0].cve.configurations[0].versionEndExcluding = 'b999'
            $Expected = 'revised'
        }
        'truncated' {
            $Feed.totalResults++
            $Expected = 'incomplete'
        }
        'missing' {
            $Other = $Review.PSObject.Copy()
            $Other.id = 'CVE-2099-0002'
            $Records += $Other
            $Expected = 'missing from feed'
        }
        'unresolved' {
            $Records[0].decision = 'open'
            $Expected = 'unresolved'
        }
    }
    try { Confirm-NvdReview -Feed $Feed -Review $Records }
    catch {
        if ($_.Exception.Message -notmatch $Expected) { throw }
        continue
    }
    throw "Expected the release gate to reject the $Case example."
}
Write-Host '[PASS] Native advisory review rejects unreviewed changes and incomplete data.'
