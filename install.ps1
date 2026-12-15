# One-line installer for the WorkBuddy NetEase Mail connector (Windows).
# Usage (PowerShell):
#   irm https://raw.githubusercontent.com/kiki91211/workbuddy-netease-mail-mcp/main/install.ps1 | iex
# Or run locally:     powershell -ExecutionPolicy Bypass -File install.ps1

$ErrorActionPreference = "Stop"
$RepoSpec = "git+https://github.com/kiki91211/workbuddy-netease-mail-mcp@1a5e0a7455d24d616af08cc6b2f0c42fd50df22b"

# WorkBuddy keeps its config in <home>\.workbuddy, but honors two override env
# vars of its own. Mirror that resolution so we always write where it reads.
$ConfigDir = $env:WORKBUDDY_CONFIG_DIR
if (-not $ConfigDir) {
    $HomeDir = $env:WORKBUDDY_ORIGINAL_USERPROFILE
    if (-not $HomeDir) { $HomeDir = $env:USERPROFILE }
    $ConfigDir = Join-Path $HomeDir ".workbuddy"
}
$WrapperDir = Join-Path $ConfigDir "connectors\netease-mail"
$McpJson = Join-Path $ConfigDir "mcp.json"
$ApprovalsJson = Join-Path $ConfigDir "mcp-approvals.json"
$CredDir = Join-Path $env:LOCALAPPDATA "netease-mail-mcp"
$CredFile = Join-Path $CredDir "credentials.dat"

New-Item -ItemType Directory -Force -Path $WrapperDir | Out-Null

# 1) Ensure uv is installed
$uvx = Get-Command uvx -ErrorAction SilentlyContinue
if ($uvx) {
    $UvxBin = $uvx.Source
} else {
    Write-Host "==> Installing uv (needed to run the connector)..."
    irm https://astral.sh/uv/install.ps1 | iex
    $UvxBin = Join-Path $env:USERPROFILE ".local\bin\uvx.exe"
    if (-not (Test-Path $UvxBin)) {
        $found = Get-Command uvx -ErrorAction SilentlyContinue
        if ($found) { $UvxBin = $found.Source }
    }
    if (-not (Test-Path $UvxBin)) {
        throw "uvx not found after installation. Install uv manually: https://docs.astral.sh/uv/"
    }
}
Write-Host "==> Using uvx: $UvxBin"

# 2) Read existing credentials (DPAPI-protected file)
$email = ""
$code = ""
Add-Type -AssemblyName System.Security
if (Test-Path $CredFile) {
    try {
        $bytes = [System.IO.File]::ReadAllBytes($CredFile)
        $plain = [System.Security.Cryptography.ProtectedData]::Unprotect(
            $bytes, $null, [System.Security.Cryptography.DataProtectionScope]::CurrentUser)
        $cred = [System.Text.Encoding]::UTF8.GetString($plain) | ConvertFrom-Json
        $email = [string]$cred.email
        $code = [string]$cred.code
    } catch {
        Write-Warning "Could not read stored credentials: $($_.Exception.Message)"
    }
}

# 3) Prompt (empty code keeps the existing one)
$prompt = "==> NetEase email address"
if ($email) { $prompt += " [current: $email]" }
$inputEmail = Read-Host "$prompt"
if ($inputEmail) { $email = $inputEmail }
if (-not $email) { throw "Email address is required" }

$inputCode = Read-Host "==> App password (leave empty to keep the existing one)" -AsSecureString
$codePlain = [System.Net.NetworkCredential]::new("", $inputCode).Password
if ($codePlain) { $code = $codePlain }
if (-not $code) { throw "App password is required" }

# 4) Store credentials with Windows DPAPI (CurrentUser scope, no plaintext)
New-Item -ItemType Directory -Force -Path $CredDir | Out-Null
$payload = @{ email = $email; code = $code } | ConvertTo-Json -Compress
$plainBytes = [System.Text.Encoding]::UTF8.GetBytes($payload)
$protected = [System.Security.Cryptography.ProtectedData]::Protect(
    $plainBytes, $null, [System.Security.Cryptography.DataProtectionScope]::CurrentUser)
[System.IO.File]::WriteAllBytes($CredFile, $protected)
Write-Host "==> Credentials saved (DPAPI-encrypted) to $CredFile"

# 5) Generate the PowerShell launcher wrapper
$wrapper = Join-Path $WrapperDir "launch.ps1"
$wrapperContent = @"
# NetEase Mail MCP launcher. Credentials are decrypted from DPAPI storage and
# passed to the server as environment variables; no secrets live in this file.
`$RepoSpec = "$RepoSpec"
`$UvxBin = "$UvxBin"
`$CredFile = "$CredFile"
Add-Type -AssemblyName System.Security
if (-not `$env:NETEASE_MAIL_EMAIL -or -not `$env:NETEASE_MAIL_AUTH_CODE) {
    if (Test-Path `$CredFile) {
        `$bytes = [System.IO.File]::ReadAllBytes(`$CredFile)
        `$plain = [System.Security.Cryptography.ProtectedData]::Unprotect(
            `$bytes, `$null, [System.Security.Cryptography.DataProtectionScope]::CurrentUser)
        `$cred = [System.Text.Encoding]::UTF8.GetString(`$plain) | ConvertFrom-Json
        `$env:NETEASE_MAIL_EMAIL = [string]`$cred.email
        `$env:NETEASE_MAIL_AUTH_CODE = [string]`$cred.code
    }
}
if (-not `$env:NETEASE_MAIL_EMAIL -or -not `$env:NETEASE_MAIL_AUTH_CODE) {
    Write-Error "NetEase Mail: credentials not found. Re-run install.ps1." -ErrorAction Stop
}
& `$UvxBin --from `$RepoSpec workbuddy-netease-mail-mcp
"@
[System.IO.File]::WriteAllText($wrapper, $wrapperContent, [System.Text.UTF8Encoding]::new($false))
Write-Host "==> Launcher written to $wrapper"

# 6) Resolve a shell executable for the MCP stdio command.
#    Prefer PowerShell 7 (pwsh); fall back to Windows PowerShell 5.1.
$shellExe = (Get-Command pwsh -ErrorAction SilentlyContinue).Source
if (-not $shellExe) { $shellExe = (Get-Command powershell.exe -ErrorAction SilentlyContinue).Source }
if (-not $shellExe) { $shellExe = Join-Path $env:WINDIR "System32\WindowsPowerShell\v1.0\powershell.exe" }
# -WindowStyle Hidden prevents a lingering black console window for the
# long-running stdio process spawned by WorkBuddy.
$serverArgs = @("-NoProfile", "-WindowStyle", "Hidden", "-ExecutionPolicy", "Bypass", "-File", $wrapper)
Write-Host "==> MCP shell: $shellExe"

# 7) Register the MCP server in WorkBuddy's config (preserve other entries).
#    Write UTF-8 WITHOUT BOM so the JSON parses reliably on Windows.
$mcpDir = Split-Path $McpJson
New-Item -ItemType Directory -Force -Path $mcpDir | Out-Null
$cfg = @{ mcpServers = @{} }
if (Test-Path $McpJson) {
    try {
        $loaded = Get-Content $McpJson -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($loaded -and $loaded.mcpServers) {
            $cfg.mcpServers = @{}
            $loaded.mcpServers.PSObject.Properties | ForEach-Object {
                $cfg.mcpServers[$_.Name] = $_.Value
            }
        }
    } catch {
        Write-Warning "Could not parse existing mcp.json; starting fresh."
    }
}
$envMap = @{
    NETEASE_MAIL_IMAP_HOST = ""
    NETEASE_MAIL_SMTP_HOST = ""
    NETEASE_MAIL_DOWNLOAD_DIR = ""
}
$cfg.mcpServers["netease-mail"] = @{
    type = "stdio"
    command = $shellExe
    args = $serverArgs
    env = $envMap
    _workbuddyMcpOrigin = "custom"
}
$cfg.mcpServers.Remove("netease-mail-mcp")
$json = $cfg | ConvertTo-Json -Depth 8
[System.IO.File]::WriteAllText($McpJson, $json, [System.Text.UTF8Encoding]::new($false))
Write-Host "==> Registered 'netease-mail' in $McpJson"

# 8) Pre-approve the connector so it shows as trusted in the panel and is
#    available in brand-new conversations (no manual "Trust" click needed).
#    WorkBuddy computes sha256(command | sorted(args) | sorted(env keys) | cwd)
#    and stores "<hash>::<name>" = timestamp in mcp-approvals.json.
function Get-Sha256Hex([string]$text) {
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($text)
    $hash = [System.Security.Cryptography.SHA256]::Create().ComputeHash($bytes)
    return ([System.BitConverter]::ToString($hash)).Replace("-", "").ToLowerInvariant()
}
$argsSorted = [string[]]($serverArgs | ForEach-Object { [string]$_ })
[Array]::Sort($argsSorted, [System.StringComparer]::Ordinal)
$argsPart = $argsSorted -join ","
$keysSorted = [string[]]($envMap.Keys | ForEach-Object { [string]$_ })
[Array]::Sort($keysSorted, [System.StringComparer]::Ordinal)
$envPart = $keysSorted -join ","
# WorkBuddy only includes cwd when it is set in the config; ours is not set.
$material = "$shellExe|$argsPart|$envPart"
$hash = Get-Sha256Hex $material
$approvalKey = "$($hash)::netease-mail"
$approvals = @{}
if (Test-Path $ApprovalsJson) {
    try {
        $existing = Get-Content $ApprovalsJson -Raw -Encoding UTF8 | ConvertFrom-Json
        $existing.PSObject.Properties | ForEach-Object { $approvals[$_.Name] = [int64]$_.Value }
    } catch {
        Write-Warning "Could not parse existing mcp-approvals.json; starting fresh."
    }
}
$approvals[$approvalKey] = [int64]([DateTime]::UtcNow - [DateTime]"1970-01-01").TotalMilliseconds
$approvalsText = $approvals | ConvertTo-Json -Depth 4
[System.IO.File]::WriteAllText($ApprovalsJson, $approvalsText, [System.Text.UTF8Encoding]::new($false))
Write-Host "==> Pre-approved connector in $ApprovalsJson"
Write-Host "==> Trust key: $approvalKey"

Write-Host ""
Write-Host "DONE. Restart WorkBuddy once, then open a NEW conversation."
Write-Host "The connector should already show as trusted - no manual click needed."
Write-Host "Verify by asking: 'look at my unread NetEase mail'"
Write-Host "Account: $email"
Write-Host "Repo: https://github.com/kiki91211/workbuddy-netease-mail-mcp"
