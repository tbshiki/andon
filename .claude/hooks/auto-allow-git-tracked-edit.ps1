#Requires -Version 5.1

# PreToolUse hook: allows Edit/Write automatically for files that Git tracks.
# For untracked files, ignored files and files outside the repository, it returns no decision and leaves them to the normal permission flow.
# Files under .claude/ and .github/ are not allowed automatically even if they are tracked. They decide the permissions of the AI
# (this hook itself and the deny settings) and the CI, so they must not be changed without asking.
# AGENTS.md and CLAUDE.md (in subfolders too) are not allowed automatically either. They hold the rules for the AI,
# and a change to them also applies to later sessions.
# -Root selects the repository in which to check whether a file is tracked (default: the root of the Claude Code project).
# This lets the hook work for this repository too when it is inside another repository and the outer one is opened as the root.
param([string]$Root)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2.0
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

try {
    # Claude Code sends UTF-8. [Console]::In reads with the code page of the console, which breaks Japanese paths,
    # so read the bytes as UTF-8
    $stdin = New-Object System.IO.MemoryStream
    [Console]::OpenStandardInput().CopyTo($stdin)
    $payload = [System.Text.Encoding]::UTF8.GetString($stdin.ToArray()).TrimStart([char]0xFEFF) | ConvertFrom-Json
    $filePath = [string]$payload.tool_input.file_path
    if ([string]::IsNullOrWhiteSpace($filePath)) { exit 0 }

    $root = $Root
    if ([string]::IsNullOrWhiteSpace($root)) { $root = $env:CLAUDE_PROJECT_DIR }
    if ([string]::IsNullOrWhiteSpace($root)) {
        $root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    }

    # --literal-pathspecs: does not treat [ ] * ? as wildcards (so that an untracked [a]b.ps1 does not match a tracked ab.ps1)
    # --full-name -z: returns the path relative to the root of the repository, without quotes around it
    $previousPreference = $ErrorActionPreference
    $ErrorActionPreference = 'SilentlyContinue'
    $listed = & git -C $root --literal-pathspecs ls-files --error-unmatch --full-name -z -- $filePath 2>$null
    $isTracked = $LASTEXITCODE -eq 0
    $ErrorActionPreference = $previousPreference
    if (-not $isTracked) { exit 0 }

    foreach ($relative in ([string]($listed -join '')).Split([char]0)) {
        if ($relative -imatch '^\.(claude|github)/|(^|/)(AGENTS|CLAUDE)\.md$') { exit 0 }
    }

    @{
        hookSpecificOutput = @{
            hookEventName            = 'PreToolUse'
            permissionDecision       = 'allow'
            permissionDecisionReason = 'Allowed automatically because Git tracks the file'
        }
    } | ConvertTo-Json -Compress -Depth 4
    exit 0
}
catch {
    exit 0
}
