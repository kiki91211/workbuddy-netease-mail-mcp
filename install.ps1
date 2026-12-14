# One-line installer for the WorkBuddy NetEase Mail connector (Windows).
# Usage (PowerShell):
#   irm https://raw.githubusercontent.com/kiki91211/workbuddy-netease-mail-mcp/main/install.ps1 | iex
# Or run locally:     powershell -ExecutionPolicy Bypass -File install.ps1

$ErrorActionPreference = "Stop"
$RepoSpec = "git+https://github.com/kiki91211/workbuddy-netease-mail-mcp@1a5e0a7455d24d616af08cc6b2f0c42fd50df22b"
$WrapperDir = Join-Path $env:USERPROFILE ".workbuddy\connectors\netease-mail"
$McpJson = Join-Path $env:USERPROFILE ".workbuddy\mcp.json"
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

# 6) Register the MCP server in WorkBuddy's config (preserve other entries)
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
$cfg.mcpServers["netease-mail"] = @{
    type = "stdio"
    command = "powershell.exe"
    args = @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", $wrapper)
    env = @{
        NETEASE_MAIL_IMAP_HOST = ""
        NETEASE_MAIL_SMTP_HOST = ""
        NETEASE_MAIL_DOWNLOAD_DIR = ""
    }
    _workbuddyMcpOrigin = "custom"
}
$cfg.mcpServers.Remove("netease-mail-mcp")
$cfg | ConvertTo-Json -Depth 8 | Set-Content $McpJson -Encoding UTF8
Write-Host "==> Registered 'netease-mail' in $McpJson"

# 7) Pre-warm the uvx cache
Write-Host "==> Preparing connector (first run may take a minute)..."
try {
    $init = '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{}}'
    $init | & $UvxBin --from $RepoSpec workbuddy-netease-mail-mcp 2>$null | Out-Null
} catch {
    Write-Warning "Pre-warm skipped: $($_.Exception.Message)"
}

Write-Host ""
Write-Host "DONE. Restart WorkBuddy, then trust the 'netease-mail' connector if prompted."
Write-Host "Account: $email"
Write-Host "Repo: https://github.com/kiki91211/workbuddy-netease-mail-mcp"
