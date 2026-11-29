# Test-RunRedTeam.ps1 - stand-alone self test for scripts/Run-RedTeam.ps1 (no gh, git or claude calls).
# Runs the parser on saved session outputs (fixtures) and checks exit code, verdict, line stop and the deny-term check.
# Usage: powershell -File scripts/redteam/Test-RunRedTeam.ps1     Exit code 0 = all cases passed.
$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
$runner = Join-Path (Split-Path $here -Parent) 'Run-RedTeam.ps1'
$fx = Join-Path $here 'fixtures'
$tmp = Join-Path ([System.IO.Path]::GetTempPath()) ('redteam-selftest-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $tmp -Force | Out-Null
$deny = Join-Path $tmp 'deny-terms.txt'
[System.IO.File]::WriteAllText($deny, "# sample list`r`nsample-deny-term`r`n", (New-Object System.Text.UTF8Encoding $false))
$stop = Join-Path $tmp 'line-stop.txt'
$exe = (Get-Process -Id $PID).Path

$cases = @(
    @{ name = 'pass';       gate = 'Dev';     file = 'pass.json';         exit = 0; verdict = 'pass';    lineStop = $false; detail = '' },
    @{ name = 'fail';       gate = 'Dev';     file = 'fail.json';         exit = 1; verdict = 'fail';    lineStop = $false; detail = '' },
    @{ name = 'blocked';    gate = 'Plan';    file = 'blocked.json';      exit = 2; verdict = 'blocked'; lineStop = $false; detail = '' },
    @{ name = 'line-stop';  gate = 'Dev';     file = 'linestop.json';     exit = 1; verdict = 'fail';    lineStop = $true;  detail = 'stopfile-written' },
    @{ name = 'no-marker';  gate = 'Dev';     file = 'nomarker.json';     exit = 3; verdict = 'error';   lineStop = $false; detail = '' },
    @{ name = 'deny-term';  gate = 'Dev';     file = 'leak.json';         exit = 0; verdict = 'pass';    lineStop = $false; detail = 'deny-terms=1' },
    @{ name = 'arbiter';    gate = 'Arbiter'; file = 'arbiter-pass.json'; exit = 0; verdict = 'pass';    lineStop = $false; detail = '' }
)

$failed = 0
foreach ($c in $cases) {
    $out = & $exe -NoProfile -ExecutionPolicy Bypass -File $runner -Gate $c.gate -ParseOnly (Join-Path $fx $c.file) -OutDir $tmp -DenyListFile $deny -StopFile $stop
    $code = $LASTEXITCODE
    $line = @($out | Where-Object { "$_".StartsWith('REDTEAM_SUMMARY ') }) | Select-Object -Last 1
    $ok = $false
    if ($line) {
        $s = ("$line".Substring(16)) | ConvertFrom-Json
        $ok = ($code -eq $c.exit) -and ($s.verdict -eq $c.verdict) -and ([bool]$s.lineStop -eq $c.lineStop)
        if ($c.detail -ne '') { $ok = $ok -and ("$($s.detail)".Contains($c.detail)) }
    }
    if ($ok) { Write-Output ('PASS ' + $c.name) } else { $failed++; Write-Output ('FAIL ' + $c.name + ' exit=' + $code + ' summary=' + $line) }
}
if (-not (Test-Path -LiteralPath $stop)) { $failed++; Write-Output 'FAIL stop file was not written' } else { Write-Output 'PASS stop file written' }
Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
Write-Output ('SELFTEST failed=' + $failed)
exit $failed
