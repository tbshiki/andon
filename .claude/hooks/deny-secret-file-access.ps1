#Requires -Version 5.1

# PreToolUse hook: blocks shell commands (Bash / PowerShell) that refer to files with secrets
# (.env, *.key, *.pem, secrets.*, .credentials.json, .codex/auth.json).
# .env.example is allowed. Property references such as process.env are not blocked by mistake
# (".env" right after a word character does not count as a path).
# An uppercase ".Key" right after a variable or a bracket, as in $e.Key and $a[0].Key of PowerShell, does not count as a key file either.
# A lowercase ".key" is not left out, because it can be a file name, as in $name.key of bash.
# The expression ${{ secrets.GITHUB_TOKEN }} of GitHub Actions is not a file, so it does not count as secrets.*.
# This only checks the text of the command with regular expressions. It is an extra safeguard that can be bypassed by splitting strings or using variables.
# Do not treat it as a permission boundary. Do not allow commands that read files automatically in .claude/settings.json.

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2.0
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

function Deny([string]$reason) {
    @{
        hookSpecificOutput = @{
            hookEventName            = 'PreToolUse'
            permissionDecision       = 'deny'
            permissionDecisionReason = $reason
        }
    } | ConvertTo-Json -Compress -Depth 4
    exit 0
}

try {
    # Claude Code sends UTF-8. [Console]::In reads with the code page of the console, which breaks Japanese,
    # so read the bytes as UTF-8
    $stdin = New-Object System.IO.MemoryStream
    [Console]::OpenStandardInput().CopyTo($stdin)
    $payload = [System.Text.Encoding]::UTF8.GetString($stdin.ToArray()).TrimStart([char]0xFEFF) | ConvertFrom-Json
    $command = [string]$payload.tool_input.command
    if ([string]::IsNullOrWhiteSpace($command)) { exit 0 }

    # Remove .env.example, which is allowed, before checking
    $scrubbed = $command -ireplace '\.env\.example', ''

    if ($scrubbed -imatch '(^|[^\w-])\.env(\.|\b)') {
        Deny 'Access to .env files is not allowed (the rule in AGENTS.md that protects secrets)'
    }
    # Remove only the property reference ".Key" (case-sensitive) before checking
    $keyScrubbed = $scrubbed -creplace '(\$[\w:]+(\.\w+)*|[)\]])\.Key\b', ''
    if ($keyScrubbed -imatch '\.(key|pem)(\b|$)') {
        Deny 'Access to key files (*.key / *.pem) is not allowed (the rule in AGENTS.md that protects secrets)'
    }
    # What is inside ${{ ... }} is an expression of GitHub Actions, so remove it before checking
    $expressionScrubbed = $scrubbed -replace '\$\{\{[\s\S]*?\}\}', ''
    if ($expressionScrubbed -imatch '(^|[^\w-])secrets\.\w') {
        Deny 'Access to secrets.* files is not allowed (the rule in AGENTS.md that protects secrets)'
    }
    if ($scrubbed -imatch '\.credentials\.json\b') {
        Deny 'Access to the file with credentials (.credentials.json) is not allowed (the rule in AGENTS.md that protects secrets)'
    }
    if ($scrubbed -imatch '\.codex[\\/]auth\.json\b') {
        Deny 'Access to the file with the Codex credentials (.codex/auth.json) is not allowed (the rule in AGENTS.md that protects secrets)'
    }
    exit 0
}
catch {
    exit 0
}
