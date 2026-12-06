param(
    [Parameter(Mandatory = $true)]
    [ValidateSet(
        "project-orchestrator",
        "risk-reviewer",
        "flutter-frontend",
        "fastapi-backend",
        "database-engineer",
        "ai-workflow",
        "qa-verifier",
        "security-reviewer"
    )]
    [string]$AgentId,

    [Parameter(Mandatory = $true)]
    [ValidateNotNullOrEmpty()]
    [string]$Prompt,

    [switch]$Preview
)

$ErrorActionPreference = "Stop"

$policy = @{
    "project-orchestrator" = @{ effort = "medium"; model = "gemini-4-hydrogen-medium" }
    "risk-reviewer"        = @{ effort = "medium"; model = "gemini-4-hydrogen-medium" }
    "flutter-frontend"     = @{ effort = "low";    model = "gemini-4-hydrogen-low" }
    "fastapi-backend"      = @{ effort = "low";    model = "gemini-4-hydrogen-low" }
    "database-engineer"    = @{ effort = "low";    model = "gemini-4-hydrogen-low" }
    "ai-workflow"          = @{ effort = "low";    model = "gemini-4-hydrogen-low" }
    "qa-verifier"          = @{ effort = "medium"; model = "gemini-4-hydrogen-medium" }
    "security-reviewer"    = @{ effort = "medium"; model = "gemini-4-hydrogen-medium" }
}

$selection = $policy[$AgentId]
if ($Preview) {
    [PSCustomObject]@{
        agent = $AgentId
        model = $selection.model
        effort = $selection.effort
    } | ConvertTo-Json -Compress
    return
}

$agy = Get-Command "agy" -ErrorAction SilentlyContinue
if (-not $agy) {
    throw "Antigravity CLI 'agy' was not found. Install/configure it only with user approval."
}

if ($AgentId -in @("flutter-frontend", "fastapi-backend", "database-engineer", "ai-workflow")) {
    throw "Implementation specialists run as orchestrator subagents. Dispatch project-orchestrator as the primary agent; it will delegate approved work."
}
Write-Host "Dispatching $AgentId with Gemini 4 Hydrogen ($($selection.effort))."
$repoRoot = Split-Path -Parent $PSScriptRoot
$dispatchExitCode = 1
Push-Location $repoRoot
try {
    & $agy.Source --print $Prompt --agent $AgentId --model $selection.model --effort $selection.effort
    $dispatchExitCode = $LASTEXITCODE
}
finally {
    Pop-Location
}
exit $dispatchExitCode

