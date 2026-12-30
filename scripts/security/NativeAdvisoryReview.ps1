# Fingerprint advisory content across Windows PowerShell and PowerShell 7.
# Skip feed timestamps, match UUIDs and translations. Changes to affected
# versions, status, impact, references or English descriptions require review.
function Add-NvdField {
    param([Text.StringBuilder]$Buffer, [object]$Value)
    if ($null -eq $Value) {
        [void]$Buffer.Append('null;')
    } elseif ($Value -is [array]) {
        [void]$Buffer.Append('[')
        foreach ($Element in $Value) { Add-NvdField $Buffer $Element }
        [void]$Buffer.Append(']')
    } elseif ($Value -is [pscustomobject]) {
        [void]$Buffer.Append('{')
        [string[]]$Names = @($Value.PSObject.Properties | ForEach-Object Name)
        [Array]::Sort($Names, [StringComparer]::Ordinal)
        foreach ($Name in $Names) {
            if ($Name -in 'timestamp','matchCriteriaId') { continue }
            [void]$Buffer.Append($Name).Append('=')
            Add-NvdField $Buffer $Value.$Name
        }
        [void]$Buffer.Append('}')
    } else {
        # ConvertFrom-Json produces decimal scores on 5.1 and doubles on 7.
        if ($Value -is [decimal]) { $Value = [double]$Value }
        $Text = [Convert]::ToString($Value, [Globalization.CultureInfo]::InvariantCulture)
        [void]$Buffer.Append($Text.Length).Append(':').Append($Text)
    }
}

function Get-NvdReviewSignature {
    param([Parameter(Mandatory)]$Cve)
    $Buffer = [Text.StringBuilder]::new()
    foreach ($Key in 'id','vulnStatus','cveTags','affected','configurations','metrics','weaknesses','references') {
        if ($Cve.PSObject.Properties[$Key]) {
            [void]$Buffer.Append($Key).Append('=')
            Add-NvdField $Buffer $Cve.$Key
        }
    }
    $English = @($Cve.descriptions | Where-Object lang -eq 'en' | ForEach-Object value)
    if (-not $English.Count) { throw "No English review text for $($Cve.id)." }
    Add-NvdField $Buffer $English
    $Sha = [Security.Cryptography.SHA256]::Create()
    try {
        $Digest = $Sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($Buffer.ToString()))
        [BitConverter]::ToString($Digest).Replace('-', '').ToLowerInvariant()
    }
    finally { $Sha.Dispose() }
}

function Confirm-NvdReview {
    param([Parameter(Mandatory)]$Feed, [Parameter(Mandatory)]$Review)
    if ($Feed.version -ne '2.0' -or $Feed.startIndex -ne 0 -or $Feed.totalResults -lt 1 -or
        $Feed.totalResults -ne @($Feed.vulnerabilities).Count) {
        throw 'The NVD response is incomplete. Review API pagination before releasing.'
    }
    $Expected = @{}
    foreach ($Record in $Review) {
        if ($Record.id -notmatch '^CVE-[0-9]{4}-[0-9]{4,}$' -or $Expected.ContainsKey($Record.id) -or
            $Record.sha256 -notmatch '^[0-9a-f]{64}$' -or [string]::IsNullOrWhiteSpace($Record.reason) -or
            $Record.decision -notin 'outside-range','not-shipped','fixed','backport','restricted') {
            throw "Missing, duplicate or unresolved local review for $($Record.id)."
        }
        $Expected[$Record.id] = $Record
    }
    $Failures = @()
    $Warnings = @{}
    foreach ($Entry in $Feed.vulnerabilities) {
        $Id = $Entry.cve.id
        if (-not $Expected.ContainsKey($Id)) {
            $Failures += "$Id (new or duplicate)"
            continue
        }
        $Record = $Expected[$Id]
        $Expected.Remove($Id)
        if ((Get-NvdReviewSignature $Entry.cve) -ne $Record.sha256) {
            $Failures += "$Id (revised)"
        } elseif ($Record.decision -eq 'restricted') {
            if (-not $Warnings.ContainsKey($Record.reason)) { $Warnings[$Record.reason] = @() }
            $Warnings[$Record.reason] += $Id
        }
    }
    foreach ($Id in $Expected.Keys) { $Failures += "$Id (missing from feed)" }
    foreach ($Message in $Warnings.Keys) {
        Write-Warning "$Message ($($Warnings[$Message] -join ', '))"
    }
    if ($Failures.Count) {
        throw "llama.cpp security review required before release. $($Failures -join ', '). Check https://nvd.nist.gov/vuln/search and scripts/security/README.md."
    }
    Write-Host "Reviewed $($Feed.totalResults) NVD records for llama.cpp. No new or revised advisories."
}
