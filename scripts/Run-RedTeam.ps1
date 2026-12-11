# Run-RedTeam.ps1 - Wayfinder adversarial verification runner (CC red team + CC arbiter).
# Rule: .claude/rules/ledger.md (Appendix C, review stages)   Agents: .claude/agents/red-team.md, plan-arbiter.md
# Design version: NOT wired into the auto loop yet (Run-AutoLoop / Run-Planner wiring is a separate approval).
# ASCII only on purpose (Windows PowerShell 5.1 safe). Prompts live in scripts/redteam/*.txt (UTF-8).
#
# Usage:
#   Gate 1 (plan PR, 6 -> 7):      Run-RedTeam.ps1 -Gate Plan -Pr 2 [-Round 1|2] [-PostComment]
#   Gate 1 arbiter (3rd session):  Run-RedTeam.ps1 -Gate Arbiter -AttackFile <report.md> -RebuttalFile <rebuttal.md> [-Round 1|2]
#   Gate 2 (dev result -> 10):     Run-RedTeam.ps1 -Gate Dev -Pr 19 [-Mode ReadOnly|Full] [-Round 1|2] [-StopFile <path>] [-PostComment]
#                                  -Required: run gate 2 even on tier:low (HW work or service grade A and above)
#   Self test (no gh/git/claude):  Run-RedTeam.ps1 -Gate Dev -ParseOnly <session-output.json>
# What it does (never edits the PR, never merges, never changes labels, never reviews):
#   1. collects only blind inputs (artifact + standard + invariants; no PR body, no author session log)
#   2. checks the PR head out into a throw-away detached worktree (<repo>\.worktrees\redteam-pr<N>)
#   3. starts ONE separate `claude -p` session with a different model (default opus) and a read-only tool list
#   4. parses REDTEAM_RESULT / REDTEAM_LINE_STOP (or ARBITER_RESULT) and writes report.md / result.json
#   5. optional -PostComment: posts the card as a PR comment only if the deny-term output check passes
#   6. optional -StopFile: writes the line-stop marker when the red team reports a security/data/permission critical (G5)
# Gate 3 (report, 12 -> 13) is the Grok-side GB review step and is not run by this script.
# Exit code: 0 pass or skipped, 1 fail, 2 blocked, 3 error. Last stdout line: REDTEAM_SUMMARY {json}
param(
    [Parameter(Mandatory = $true)][ValidateSet('Plan', 'Dev', 'Arbiter')][string]$Gate,
    [int]$Pr = 0,
    [ValidateRange(1, 2)][int]$Round = 1,
    [ValidateSet('ReadOnly', 'Full')][string]$Mode = 'ReadOnly',
    [string]$Model = 'opus',
    [string]$AttackFile = '',
    [string]$RebuttalFile = '',
    [string]$InvariantsFile = '',
    [string]$Repo = '',
    [string]$RepoDir = '',
    [string]$OutDir = '',
    [string]$PromptDir = '',
    [string]$DenyListFile = '',
    [string]$StopFile = '',
    [string]$ParseOnly = '',
    [string]$ClaudeExe = '',
    [string]$GhExe = '',
    [switch]$Required,
    [switch]$PostComment,
    [switch]$AllowClosed,
    [switch]$KeepWorktree,
    [int]$TimeoutMin = 20
)

$ErrorActionPreference = 'Stop'
$Utf8 = New-Object System.Text.UTF8Encoding $false
$MaxDiffChars = 60000
$MaxDocChars = 60000
if ($PromptDir -eq '') { $PromptDir = Join-Path $PSScriptRoot 'redteam' }
if ($OutDir -eq '') { $OutDir = Join-Path ([System.IO.Path]::GetTempPath()) 'redteam-runs' }
if ($DenyListFile -eq '') { $DenyListFile = Join-Path $env:USERPROFILE '.redteam\deny-terms.txt' }

$ts = (Get-Date).ToString('yyyyMMdd-HHmmss')
$runDir = Join-Path $OutDir ('redteam-' + $Gate.ToLower() + '-pr' + $Pr + '-r' + $Round + '-' + $ts)
New-Item -ItemType Directory -Path $runDir -Force | Out-Null
$LogFile = Join-Path $OutDir 'log.txt'
$wt = ''
$wtMade = $false
$script:posted = $false
$script:lineStop = $false

function Write-Log([string]$msg) {
    $line = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss') + ' redteam ' + $msg + [Environment]::NewLine
    [System.IO.File]::AppendAllText($LogFile, $line, $Utf8)
}

function Finish([int]$code, [string]$verdict, [string]$detail, [double]$cost) {
    $sum = [ordered]@{ gate = $Gate; pr = $Pr; round = $Round; verdict = $verdict; exit = $code; lineStop = $script:lineStop; posted = $script:posted; model = $Model; detail = $detail; runDir = $runDir; costUsd = $cost }
    [System.IO.File]::WriteAllText((Join-Path $runDir 'result.json'), ($sum | ConvertTo-Json), $Utf8)
    Write-Log ('gate=' + $Gate + ' PR #' + $Pr + ' round=' + $Round + ' verdict=' + $verdict + ' cost_usd=' + $cost + ' ' + $detail)
    Write-Output ('REDTEAM_SUMMARY ' + ($sum | ConvertTo-Json -Compress))
    exit $code
}

function Quote-Arg([string]$a) {
    if ($a -eq '') { return '""' }
    if ($a -notmatch '[\s"]') { return $a }
    $s = $a -replace '(\\*)"', '$1$1\"'
    $s = $s -replace '(\\+)$', '$1$1'
    return '"' + $s + '"'
}

function Invoke-Proc([string]$exe, [string[]]$arguments, [string]$cwd, [string]$stdin, [int]$timeoutMs) {
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $exe
    $psi.Arguments = (($arguments | ForEach-Object { Quote-Arg $_ }) -join ' ')
    if ($cwd) { $psi.WorkingDirectory = $cwd }
    $psi.UseShellExecute = $false
    $psi.RedirectStandardInput = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.CreateNoWindow = $true
    $psi.StandardOutputEncoding = $Utf8
    $psi.StandardErrorEncoding = $Utf8
    $psi.EnvironmentVariables['GH_PROMPT_DISABLED'] = '1'
    $p = New-Object System.Diagnostics.Process
    $p.StartInfo = $psi
    $null = $p.Start()
    $outTask = $p.StandardOutput.ReadToEndAsync()
    $errTask = $p.StandardError.ReadToEndAsync()
    if ($stdin) {
        $bytes = $Utf8.GetBytes($stdin)
        $p.StandardInput.BaseStream.Write($bytes, 0, $bytes.Length)
        $p.StandardInput.BaseStream.Flush()
    }
    $p.StandardInput.Close()
    $timedOut = $false
    if (-not $p.WaitForExit($timeoutMs)) {
        $timedOut = $true
        & taskkill.exe /T /F /PID $p.Id | Out-Null
        $null = $p.WaitForExit(15000)
    }
    return [pscustomobject]@{ Code = $p.ExitCode; Out = [string]$outTask.Result; Err = [string]$errTask.Result; TimedOut = $timedOut }
}

function Gh([string[]]$a)  { Invoke-Proc $GhExe $a $RepoDir $null 120000 }
function Git([string[]]$a) { Invoke-Proc 'git.exe' $a $RepoDir $null 120000 }

function Read-Text([string]$path, [int]$max) {
    if (-not (Test-Path -LiteralPath $path)) { return $null }
    $t = [System.IO.File]::ReadAllText($path, $Utf8)
    if ($max -gt 0 -and $t.Length -gt $max) { $t = $t.Substring(0, $max) + [Environment]::NewLine + '... (truncated at ' + $max + ' chars; read the rest from the worktree)' }
    return $t
}

# Deny-term output check (public repo protection). The list lives OUTSIDE the repo, one term per line, # for comments.
# Returns -1 when the list is missing (fail closed: no posting), else the number of matched terms.
function Test-Leak([string]$text) {
    if (-not (Test-Path -LiteralPath $DenyListFile)) { return -1 }
    $n = 0
    foreach ($line in [System.IO.File]::ReadAllLines($DenyListFile, $Utf8)) {
        $term = $line.Trim()
        if ($term -eq '' -or $term.StartsWith('#')) { continue }
        if ($text.IndexOf($term, [System.StringComparison]::OrdinalIgnoreCase) -ge 0) { $n++ }
    }
    return $n
}

# Parse a session result text into verdict + line stop. Returns verdict or '' when no marker.
function Get-Verdict([string]$txt) {
    if ($Gate -eq 'Arbiter') {
        $mm = [regex]::Matches($txt, 'ARBITER_RESULT:\s*(pass|fail)\b')
    } else {
        $mm = [regex]::Matches($txt, 'REDTEAM_RESULT:\s*(pass|fail|blocked)\b')
        $ls = [regex]::Matches($txt, 'REDTEAM_LINE_STOP:\s*(yes|no)\b')
        if ($ls.Count -gt 0 -and $ls[$ls.Count - 1].Groups[1].Value -eq 'yes') { $script:lineStop = $true }
    }
    if ($mm.Count -eq 0) { return '' }
    $v = $mm[$mm.Count - 1].Groups[1].Value
    if ($script:lineStop -and $v -eq 'pass') { $v = 'fail' }   # a security/data/permission critical can never pass
    return $v
}

function Complete-Run([string]$txt, [double]$cost, [string]$extra) {
    [System.IO.File]::WriteAllText((Join-Path $runDir 'report.md'), $txt, $Utf8)
    $verdict = Get-Verdict $txt
    if ($verdict -eq '') { Finish 3 'error' ('no result marker ' + $extra) $cost }
    $detail = $extra
    if ($script:lineStop -and $StopFile -ne '') {
        $stopText = 'LINE_STOP ' + (Get-Date).ToString('yyyy-MM-dd HH:mm:ss') + ' gate=' + $Gate + ' pr=' + $Pr + ' round=' + $Round + ' report=' + (Join-Path $runDir 'report.md')
        [System.IO.File]::WriteAllText($StopFile, $stopText, $Utf8)
        $detail += ' stopfile-written'
    }
    $leak = Test-Leak $txt
    if ($leak -lt 0) { $detail += ' denylist-missing' } elseif ($leak -gt 0) { $detail += (' deny-terms=' + $leak) }
    if ($PostComment) {
        if ($Pr -le 0) { $detail += ' post-skipped:no-pr' }
        elseif ($leak -lt 0) { $detail += ' post-skipped:denylist-missing' }
        elseif ($leak -gt 0) { $detail += ' post-blocked:deny-terms' }
        else {
            $c = Gh @('pr', 'comment', "$Pr", '--repo', $Repo, '--body-file', (Join-Path $runDir 'report.md'))
            if ($c.Code -eq 0) { $script:posted = $true } else { $detail += ' post-failed' }
        }
    }
    $code = 3
    if ($verdict -eq 'pass') { $code = 0 } elseif ($verdict -eq 'fail') { $code = 1 } elseif ($verdict -eq 'blocked') { $code = 2 }
    Finish $code $verdict $detail.Trim() $cost
}

function Read-SessionOutput([string]$raw, [int]$exitCode) {
    try {
        $o = $raw | ConvertFrom-Json
        return [pscustomobject]@{ Text = [string]$o.result; Cost = [double]$o.total_cost_usd; Denials = @($o.permission_denials).Count }
    } catch {
        Finish 3 'error' ('unparsable session output, exit ' + $exitCode) 0
    }
}

try {
    # 0. self test path: parse a saved session output, no gh/git/claude
    if ($ParseOnly -ne '') {
        if (-not (Test-Path -LiteralPath $ParseOnly)) { Finish 3 'error' ('ParseOnly file not found: ' + $ParseOnly) 0 }
        $s = Read-SessionOutput ([System.IO.File]::ReadAllText($ParseOnly, $Utf8)) 0
        Complete-Run $s.Text $s.Cost ('parse-only denials=' + $s.Denials)
    }

    # 1. tools and repo
    if ($ClaudeExe -eq '') {
        $cmd = Get-Command claude.exe -ErrorAction SilentlyContinue
        if ($cmd) { $ClaudeExe = $cmd.Source } else { $ClaudeExe = Join-Path $env:APPDATA 'npm\node_modules\@anthropic-ai\claude-code\bin\claude.exe' }
    }
    if (-not (Test-Path -LiteralPath $ClaudeExe)) { Finish 3 'error' ('claude executable not found: ' + $ClaudeExe) 0 }
    if ($GhExe -eq '') {
        $cmd = Get-Command gh.exe -ErrorAction SilentlyContinue
        if ($cmd) { $GhExe = $cmd.Source } else { $GhExe = 'C:\Program Files\GitHub CLI\gh.exe' }
    }
    if ($RepoDir -eq '') { $RepoDir = (& git.exe rev-parse --show-toplevel 2>$null) }
    if (-not $RepoDir -or -not (Test-Path -LiteralPath $RepoDir)) { Finish 3 'error' 'repository folder not found; pass -RepoDir' 0 }
    $RepoDir = (Resolve-Path -LiteralPath $RepoDir).Path
    if ($Gate -ne 'Arbiter' -and $Repo -eq '') {
        $rv = Gh @('repo', 'view', '--json', 'nameWithOwner', '-q', '.nameWithOwner')
        $Repo = $rv.Out.Trim()
        if ($Repo -eq '') { Finish 3 'error' 'could not resolve owner/repo; pass -Repo' 0 }
    }

    $sid = [guid]::NewGuid().ToString()
    $deny = 'Edit,Write,NotebookEdit,Bash,PowerShell,WebFetch,WebSearch'

    if ($Gate -eq 'Arbiter') {
        # 2a. arbiter: attack card + rebuttal only, no tools at all
        $attack = Read-Text $AttackFile 0
        $rebut = Read-Text $RebuttalFile 0
        if ($null -eq $attack -or $null -eq $rebut) { Finish 2 'blocked' 'arbiter needs -AttackFile and -RebuttalFile' 0 }
        $agent = Read-Text (Join-Path $RepoDir '.claude\agents\plan-arbiter.md') 0
        if ($null -eq $agent) { Finish 3 'error' 'missing .claude/agents/plan-arbiter.md' 0 }
        $p = [System.IO.File]::ReadAllText((Join-Path $PromptDir 'prompt-arbiter.txt'), $Utf8)
        $p = $p.Replace('{AGENT}', $agent).Replace('{ATTACK}', $attack).Replace('{REBUTTAL}', $rebut).Replace('{ROUND}', [string]$Round)
        [System.IO.File]::WriteAllText((Join-Path $runDir 'prompt.txt'), $p, $Utf8)
        $cargs = @('-p', '--session-id', $sid, '--permission-mode', 'default', '-n', ('arbiter round ' + $Round), '--output-format', 'json', '--model', $Model, '--disallowedTools', ('Read,Grep,Glob,' + $deny))
        Write-Log ('launching arbiter session ' + $sid + ' model=' + $Model)
        $r = Invoke-Proc $ClaudeExe $cargs $runDir $p ($TimeoutMin * 60 * 1000)
        [System.IO.File]::WriteAllText((Join-Path $runDir 'stdout.json'), $r.Out, $Utf8)
        [System.IO.File]::WriteAllText((Join-Path $runDir 'stderr.txt'), $r.Err, $Utf8)
        if ($r.TimedOut) { Finish 3 'error' ('arbiter session timed out after ' + $TimeoutMin + ' min') 0 }
        $s = Read-SessionOutput $r.Out $r.Code
        Complete-Run $s.Text $s.Cost ('denials=' + $s.Denials)
    }

    # 2b. plan / dev: PR facts (the PR body is read ONLY to find the linked issue; it is never passed on)
    if ($Pr -le 0) { Finish 3 'error' ('-Pr is required for gate ' + $Gate) 0 }
    $v = Gh @('pr', 'view', "$Pr", '--repo', $Repo, '--json', 'number,state,headRefOid,labels,body,url')
    if ($v.Code -ne 0) { Finish 3 'error' ('gh pr view failed: ' + $v.Err.Trim()) 0 }
    $pv = $v.Out | ConvertFrom-Json
    $labels = @($pv.labels | ForEach-Object { $_.name })
    if ($pv.state -ne 'OPEN' -and -not $AllowClosed) { Finish 3 'error' ('PR is ' + $pv.state + '; use -AllowClosed for a read-only test') 0 }
    if ($PostComment -and $pv.state -ne 'OPEN') { Finish 3 'error' '-PostComment only works on an open PR' 0 }
    if ($Gate -eq 'Dev' -and ($labels -contains 'tier:low') -and -not $Required) { Finish 0 'skipped' 'tier:low: gate 2 not required (existing verification only)' 0 }

    $files = (Gh @('pr', 'diff', "$Pr", '--repo', $Repo, '--name-only')).Out.Trim()

    # 3. detached read-only worktree of the PR head
    $wt = Join-Path $RepoDir (".worktrees\redteam-pr$Pr")
    $f = Git @('fetch', 'origin', "pull/$Pr/head")
    if ($f.Code -ne 0) { Finish 3 'error' ('git fetch pull/' + $Pr + '/head failed: ' + $f.Err.Trim()) 0 }
    if (Test-Path -LiteralPath $wt) { $null = Git @('worktree', 'remove', '--force', $wt); $null = Git @('worktree', 'prune') }
    $w = Git @('worktree', 'add', '--detach', $wt, 'FETCH_HEAD')
    if ($w.Code -ne 0) { Finish 3 'error' ('git worktree add failed: ' + $w.Err.Trim()) 0 }
    $wtMade = $true

    # 4. G1 standard first + blind inputs
    if ($Gate -eq 'Plan') {
        $std = Read-Text (Join-Path $wt 'standards\planning.md') 0
        if ($null -eq $std) { Finish 2 'blocked' 'G1: standards/planning.md missing - write the standard first' 0 }
        $docs = ''
        foreach ($d in @(Get-ChildItem -LiteralPath (Join-Path $wt 'planning') -Filter '*.md' -File -ErrorAction SilentlyContinue | Sort-Object Name)) {
            $docs += '===== planning/' + $d.Name + ' =====' + [Environment]::NewLine + [System.IO.File]::ReadAllText($d.FullName, $Utf8) + [Environment]::NewLine
        }
        if ($docs -eq '') { Finish 2 'blocked' 'no planning/*.md documents in the PR head' 0 }
        if ($docs.Length -gt $MaxDocChars) { $docs = $docs.Substring(0, $MaxDocChars) + [Environment]::NewLine + '... (truncated; read the rest from the worktree)' }
        $pm = Read-Text (Join-Path $wt 'planning\templates\premortem.md') 0
        if ($null -eq $pm) { $pm = '(premortem template not found in this repository)' }
        $p = [System.IO.File]::ReadAllText((Join-Path $PromptDir 'prompt-redteam-plan.txt'), $Utf8)
        $p = $p.Replace('{STANDARD}', $std).Replace('{PREMORTEM}', $pm).Replace('{DOCS}', $docs)
    } else {
        $std = Read-Text (Join-Path $wt 'standards\quality.md') 0
        if ($null -eq $std) { Finish 2 'blocked' 'G1: standards/quality.md missing - write the standard first' 0 }
        $spec = ''
        $m = [regex]::Match([string]$pv.body, '(?i)(closes|fixes|resolves)\s+#(\d+)')
        if ($m.Success) {
            $iv = Gh @('issue', 'view', $m.Groups[2].Value, '--repo', $Repo, '--json', 'title,body,comments')
            if ($iv.Code -eq 0) {
                $io = $iv.Out | ConvertFrom-Json
                # spec card comments start with the literal tag [CC-<Korean word for requirements>]
                $cards = @($io.comments | Where-Object { ([string]$_.body).StartsWith('[CC-' + [char]0xC694 + [char]0xAD6C) })
                if ($cards.Count -gt 0) { $spec = [string]$cards[$cards.Count - 1].body } else { $spec = '#' + $m.Groups[2].Value + ' ' + $io.title + [Environment]::NewLine + [string]$io.body }
            }
        }
        if ($spec -eq '') { Finish 2 'blocked' 'no spec card or linked issue (closes #N) - acceptance criteria unknown' 0 }
        $inv = '(no invariants file given)'
        if ($InvariantsFile -ne '') {
            $inv = Read-Text $InvariantsFile 0
            if ($null -eq $inv) { Finish 3 'error' ('invariants file not found: ' + $InvariantsFile) 0 }
        }
        $diff = (Gh @('pr', 'diff', "$Pr", '--repo', $Repo)).Out
        if ($diff.Length -gt $MaxDiffChars) { $diff = $diff.Substring(0, $MaxDiffChars) + [Environment]::NewLine + '... (diff truncated at ' + $MaxDiffChars + ' chars; read the rest from the worktree)' }
        $modeText = 'ReadOnly: Read, Grep, Glob only. Judge test nullification by reading.'
        if ($Mode -eq 'Full') { $modeText = 'Full: Read, Grep, Glob, Edit inside the worktree only, plus test commands (npm test, node --test, python -m pytest) and git diff/status. The worktree is thrown away.' }
        $p = [System.IO.File]::ReadAllText((Join-Path $PromptDir 'prompt-redteam-dev.txt'), $Utf8)
        $p = $p.Replace('{LABELS}', ($labels -join ', ')).Replace('{MODE}', $modeText).Replace('{SPEC}', $spec).Replace('{STANDARD}', $std).Replace('{INVARIANTS}', $inv).Replace('{DIFF}', $diff)
    }
    $p = $p.Replace('{PR}', [string]$Pr).Replace('{SHA}', [string]$pv.headRefOid).Replace('{WORKTREE}', $wt).Replace('{FILES}', $files).Replace('{ROUND}', [string]$Round)
    [System.IO.File]::WriteAllText((Join-Path $runDir 'prompt.txt'), $p, $Utf8)

    # 5. separate session, different model, read-only tools
    $cargs = @('-p', '--session-id', $sid, '--permission-mode', 'default', '-n', ('redteam ' + $Gate + ' PR#' + $Pr), '--output-format', 'json', '--model', $Model)
    if ($Gate -eq 'Dev' -and $Mode -eq 'Full') {
        $cargs += @('--allowedTools', 'Read,Grep,Glob,Edit,PowerShell(npm test:*),PowerShell(npm run test:*),PowerShell(node --test:*),PowerShell(python -m pytest:*),PowerShell(git diff:*),PowerShell(git status:*)')
        $cargs += @('--disallowedTools', 'Write,NotebookEdit,Bash,WebFetch,WebSearch')
    } else {
        $cargs += @('--allowedTools', 'Read,Grep,Glob')
        $cargs += @('--disallowedTools', $deny)
    }
    $before = (Git @('status', '--porcelain')).Out
    Write-Log ('PR #' + $Pr + ' launching red team session ' + $sid + ' gate=' + $Gate + ' model=' + $Model + ' mode=' + $Mode)
    $r = Invoke-Proc $ClaudeExe $cargs $wt $p ($TimeoutMin * 60 * 1000)
    [System.IO.File]::WriteAllText((Join-Path $runDir 'stdout.json'), $r.Out, $Utf8)
    [System.IO.File]::WriteAllText((Join-Path $runDir 'stderr.txt'), $r.Err, $Utf8)
    $after = (Git @('status', '--porcelain')).Out
    if ($before -ne $after) { Finish 3 'error' 'main working tree changed during the session - check edits outside the worktree' 0 }
    if ($r.TimedOut) { Finish 3 'error' ('red team session timed out after ' + $TimeoutMin + ' min') 0 }
    $s = Read-SessionOutput $r.Out $r.Code
    Complete-Run $s.Text $s.Cost ('denials=' + $s.Denials)
} catch {
    Finish 3 'error' ('UNHANDLED: ' + $_.Exception.Message + ' at line ' + $_.InvocationInfo.ScriptLineNumber) 0
} finally {
    if ($wtMade -and -not $KeepWorktree) {
        $null = Git @('worktree', 'remove', '--force', $wt)
        if (Test-Path -LiteralPath $wt) { Remove-Item -LiteralPath $wt -Recurse -Force -ErrorAction SilentlyContinue }
        $null = Git @('worktree', 'prune')
    }
}
