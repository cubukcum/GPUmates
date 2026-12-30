# Reviewing llama.cpp advisories

Run `scripts\Test-NativeAdvisories.ps1` from PowerShell. The release check requests the live [NVD CVE feed](https://services.nvd.nist.gov/rest/json/cves/2.0?keywordSearch=llama.cpp&resultsPerPage=2000) for llama.cpp. It retries temporary service errors twice. A failed request, partial feed, new entry, removed entry or material revision blocks the release. Run `scripts\security\Test-NativeReview.ps1` for offline decision tests.

The [review table](llama-b13810.csv) covers the 71 matching records retrieved on 30 December 2026 for [b13810](https://github.com/ggml-org/llama.cpp/releases/tag/b13810). Each row records the review decision, evidence and a digest of the source record. It includes incidental matches such as the Linux kernel and the Python bindings. It does not cover drivers, Windows or every possible unreported vulnerability. GPUmates also checks the source commit against OSV and verifies the packaged files separately.

## Remaining restrictions

Six reports refer to older builds with incomplete evidence about applicability to b13810. The gate repeats these warnings on each build. These precautions matter even if the comparison passes.

* Accept RPC traffic only from the designated main PC on a private, trusted network. Upstream still [warns against using RPC on open networks](https://github.com/ggml-org/llama.cpp/blob/master/tools/rpc/README.md). Debian records [78147](https://security-tracker.debian.org/tracker/CVE-2026-78147), [78148](https://security-tracker.debian.org/tracker/CVE-2026-78148) and [86317](https://security-tracker.debian.org/tracker/CVE-2026-86317) as undetermined for its 1.2.0 package.
* Only accept requests from trusted clients. [PR 30242](https://github.com/ggml-org/llama.cpp/pull/30242) added JSON depth limits. Coverage of [CVE-2026-17501](https://security-tracker.debian.org/tracker/CVE-2026-17501) remains uncertain, and Debian flags its 1.2.0 package. [CVE-2026-116467](https://security-tracker.debian.org/tracker/CVE-2026-116467) concerns the Mirostat sampler.
* Load models and templates only from trusted sources. The status of [CVE-2026-18581](https://security-tracker.debian.org/tracker/CVE-2026-18581) remains uncertain.

GPUmates applies [the proposed RPC bounds fix](https://github.com/ggml-org/llama.cpp/pull/35110) and [the proposed model loader fix](https://github.com/ggml-org/llama.cpp/pull/34572) locally. The corresponding `backport` decisions apply only to the patched build. [PR 26939](https://github.com/ggml-org/llama.cpp/pull/26939) explicitly resolves issue 25284, the pattern handling issue tracked separately as CVE-2026-17500. [Debian's grammar review](https://security-tracker.debian.org/tracker/CVE-2026-2069) identifies the fix for CVE-2026-2069 in b8467.

## Handling a changed record

1. Look up the ID at [NVD](https://nvd.nist.gov/vuln/search) and follow its vendor references. Check the affected component, version ranges, current commit and any backports. For a missing record, confirm withdrawal or a scope change before editing the table.
2. If a finding affects the release, fix it or disable the affected code path and test the change. Keep the build blocked while a new finding is unresolved. Document the evidence in the row. Reserve `restricted` for reviewed, uncertain applicability to an older report with concrete operating restrictions.
3. Recalculate only the reviewed entry with the commands below. The digest includes English descriptions, status, affected products, versions, configurations, metrics, weaknesses, tags and references. It excludes feed timestamps and translation-only edits.
4. Run the offline decision tests and the full release checks. When changing the pinned runtime, review affected ranges and the backports again.

```powershell
. .\scripts\security\NativeAdvisoryReview.ps1
$Id = 'CVE-2026-17501'
$Response = Invoke-WebRequest -UseBasicParsing -Uri 'https://services.nvd.nist.gov/rest/json/cves/2.0?keywordSearch=llama.cpp&resultsPerPage=2000'
$Feed = [Text.Encoding]::UTF8.GetString($Response.RawContentStream.ToArray()) | ConvertFrom-Json
$Match = @($Feed.vulnerabilities | Where-Object { $_.cve.id -eq $Id })
if ($Match.Count -ne 1) { throw "Expected one $Id record" }
Get-NvdReviewSignature $Match[0].cve
```

This product uses data from the NVD API but is not endorsed or certified by the NVD.
