[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$RepoRoot,
    [string]$ExpectedCommit,
    [string]$UpdateMarker
)

$ErrorActionPreference = "Stop"

function Fail([string]$Message) { throw "ASSERTION FAILED: $Message" }

Write-Host "Windows: $([Environment]::OSVersion.Version)"
Write-Host "User: $env:USERNAME"
Write-Host "PowerShell: $($PSVersionTable.PSVersion)"
Write-Host "Execution policy: $(Get-ExecutionPolicy)"
Write-Host "Execution policies:"
Get-ExecutionPolicy -List | Format-Table -AutoSize | Out-Host

if ((Get-ExecutionPolicy) -eq "AllSigned") { Fail "normal-policy test unexpectedly has AllSigned effective" }

function Invoke-Chezmoi([string[]]$Arguments) {
    $output = @(& chezmoi.exe @Arguments 2>&1)
    if ($LASTEXITCODE -ne 0) { Fail "chezmoi $($Arguments -join ' ') failed: $($output -join [Environment]::NewLine)" }
    return $output
}

function Assert-CleanChezMoi {
    # Always-run scripts appear as "R" and create-only files may legitimately
    # differ in the first status column. Only the second column means apply
    # still has work to do.
    $status = @(Invoke-Chezmoi @("status", "--exclude=scripts"))
    $pending = @($status | Where-Object {
        $line = [string]$_
        $line.Length -ge 2 -and $line[1] -ne ' '
    })
    if ($pending.Count -ne 0) { Fail "chezmoi has pending target changes: $($pending -join [Environment]::NewLine)" }
}

Write-Host "chezmoi: $((chezmoi.exe --version) -join ' ')"
$sourcePath = ((Invoke-Chezmoi @("source-path")) -join "").Trim()
Write-Host "chezmoi source-path: $sourcePath"
if (-not (Test-Path -LiteralPath $sourcePath)) { Fail "chezmoi source path does not exist: $sourcePath" }

$expectedWorkingTree = [IO.Path]::GetFullPath((Join-Path $HOME ".dotfiles")).TrimEnd([IO.Path]::DirectorySeparatorChar)
$workingTree = ((Invoke-Chezmoi @("execute-template", "{{ .chezmoi.workingTree }}")) -join "").Trim()
$actualWorkingTree = [IO.Path]::GetFullPath($workingTree).TrimEnd([IO.Path]::DirectorySeparatorChar)
if (-not $actualWorkingTree.Equals($expectedWorkingTree, [StringComparison]::OrdinalIgnoreCase)) {
    Fail "chezmoi working tree is $actualWorkingTree, expected $expectedWorkingTree"
}
$expectedSourcePath = [IO.Path]::GetFullPath((Join-Path $expectedWorkingTree "home")).TrimEnd([IO.Path]::DirectorySeparatorChar)
$actualSourcePath = [IO.Path]::GetFullPath($sourcePath).TrimEnd([IO.Path]::DirectorySeparatorChar)
if (-not $actualSourcePath.Equals($expectedSourcePath, [StringComparison]::OrdinalIgnoreCase)) {
    Fail "chezmoi source path is $actualSourcePath, expected $expectedSourcePath"
}

$requiredFiles = @(
    (Join-Path $HOME ".gitconfig"),
    (Join-Path $HOME ".gitconfig.local"),
    (Join-Path $HOME ".fdignore"),
    (Join-Path $HOME ".wslconfig"),
    (Join-Path $HOME ".config\starship\config.toml"),
    (Join-Path $HOME ".codex\AGENTS.md"),
    (Join-Path $HOME ".codex\skills\mule-munit\SKILL.md"),
    (Join-Path $HOME ".codex\skills\mule-munit\agents\openai.yaml"),
    (Join-Path $HOME ".config\pwsh\env.ps1"),
    (Join-Path $HOME ".config\pwsh\lib\helpers.ps1"),
    (Join-Path $HOME ".config\pwsh\lib\aliases.ps1"),
    $PROFILE.CurrentUserAllHosts
)
foreach ($path in $requiredFiles) {
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { Fail "expected deployed file is missing: $path" }
}

$gitConfig = Join-Path $HOME ".gitconfig"
$credentialHelper = (& git config --no-includes --file $gitConfig --get credential.helper)
if ($LASTEXITCODE -ne 0 -or $credentialHelper -ne "manager") { Fail "Windows credential helper is not manager" }
$githubAccountFiltering = (& git config --no-includes --file $gitConfig --get credential.gitHubAccountFiltering)
if ($LASTEXITCODE -ne 0 -or $githubAccountFiltering -ne "false") { Fail "Windows GCM GitHub account filtering must be disabled" }

# Exercise migration with a comment-only create-only file and a simulated SSH agent.
$migration = Join-Path $RepoRoot "home\run_after_95-initialize-gitconfig-local.cmd"
$fixture = Join-Path $env:RUNNER_TEMP ("gitconfig-migration-" + [Guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Path $fixture -Force | Out-Null
$oldUserProfile = $env:USERPROFILE
$oldPath = $env:PATH
$oldPathExt = $env:PATHEXT
$oldFakeExit = $env:FAKE_SSH_ADD_EXIT
try {
    $localConfig = Join-Path $fixture ".gitconfig.local"
    Set-Content -LiteralPath (Join-Path $fixture "ssh-add.cmd") -Encoding ascii -Value @("@echo off", "exit /b %FAKE_SSH_ADD_EXIT%")
    $env:USERPROFILE = $fixture
    $env:PATH = "$fixture;$oldPath"
    $env:PATHEXT = ".CMD;$oldPathExt"
    $env:FAKE_SSH_ADD_EXIT = "0"
    Set-Content -LiteralPath $localConfig -Value "# Machine-specific settings"
    & $migration
    if ($LASTEXITCODE -ne 0) { Fail "comment-only gitconfig migration failed" }
    if ((& git config --no-includes --file $localConfig --get commit.gpgsign) -ne "true") { Fail "comment-only gitconfig did not enable SSH signing" }

    Set-Content -LiteralPath $localConfig -Value @("[user]", "    name = preserved", "[gpg]", "    format = openpgp", "[commit]", "    gpgsign = false", "[tag]", "    gpgsign = false")
    & $migration
    if ($LASTEXITCODE -ne 0) { Fail "existing gitconfig migration failed" }
    if ((& git config --no-includes --file $localConfig --get user.name) -ne "preserved") { Fail "existing user settings were lost" }
    if ((& git config --no-includes --file $localConfig --get gpg.format) -ne "ssh") { Fail "existing config did not switch to SSH signing" }
    if ((& git config --no-includes --file $localConfig --get commit.gpgsign) -ne "true") { Fail "existing config did not enable commit signing" }
    if ((& git config --no-includes --file $localConfig --get tag.gpgsign) -ne "true") { Fail "existing config did not enable tag signing" }

    Set-Content -LiteralPath $localConfig -Value @("[user]", "    name = preserved", "[commit]", "    gpgsign = false")
    $env:FAKE_SSH_ADD_EXIT = "1"
    & $migration
    if ($LASTEXITCODE -ne 0) { Fail "migration without agent keys failed" }
    if ((& git config --no-includes --file $localConfig --get user.name) -ne "preserved") { Fail "existing user settings changed without agent keys" }
    if ((& git config --no-includes --file $localConfig --get commit.gpgsign) -ne "false") { Fail "SSH signing was enabled without agent keys" }
}
finally {
    $env:USERPROFILE = $oldUserProfile
    $env:PATH = $oldPath
    $env:PATHEXT = $oldPathExt
    $env:FAKE_SSH_ADD_EXIT = $oldFakeExit
    Remove-Item -LiteralPath $fixture -Recurse -Force -ErrorAction SilentlyContinue
}

$runtimeFiles = @(
    (Join-Path $HOME ".config\pwsh\env.ps1"),
    (Join-Path $HOME ".config\pwsh\lib\helpers.ps1"),
    (Join-Path $HOME ".config\pwsh\lib\aliases.ps1"),
    $PROFILE.CurrentUserAllHosts
)
foreach ($path in $runtimeFiles) {
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { Fail "PowerShell runtime file is missing: $path" }
    $item = Get-Item -LiteralPath $path -Force
    if (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
        Fail "PowerShell runtime file remained a reparse point after deployment: $path"
    }
}

if ($ExpectedCommit) {
    $sourceCommit = ((git -C $sourcePath rev-parse HEAD) -join "").Trim()
    if ($LASTEXITCODE -ne 0 -or $sourceCommit -ne $ExpectedCommit) { Fail "source commit $sourceCommit is not expected commit $ExpectedCommit" }
}

$managedAppsPath = Join-Path $RepoRoot "scripts\windows\managed-apps.csv"
$coreApps = @(Import-Csv -LiteralPath $managedAppsPath | Where-Object Category -eq "core")
foreach ($app in $coreApps) {
    if ([string]::IsNullOrWhiteSpace($app.Alias)) { continue }
    if (-not (Get-Command -Name $app.Alias -ErrorAction SilentlyContinue)) {
        Fail "baseline CLI tool is unavailable: $($app.Alias)"
    }
}
& mise which starship *> $null
if ($LASTEXITCODE -ne 0) {
    Fail "starship is not managed by mise"
}

Invoke-Chezmoi @("apply") | Out-Host
Invoke-Chezmoi @("apply") | Out-Host
Assert-CleanChezMoi

$configMarker = "ci-create-only-$([Guid]::NewGuid().ToString('N'))"
$rulesMarker = "ci-create-only-rule-$([Guid]::NewGuid().ToString('N'))"
Add-Content -LiteralPath (Join-Path $HOME ".codex\config.toml") -Value $configMarker
Add-Content -LiteralPath (Join-Path $HOME ".codex\rules\default.rules") -Value $rulesMarker
Invoke-Chezmoi @("apply") | Out-Host
if (-not ((Get-Content (Join-Path $HOME ".codex\config.toml") -Raw) -match [regex]::Escape($configMarker))) { Fail "chezmoi overwrote create-only config.toml" }
if (-not ((Get-Content (Join-Path $HOME ".codex\rules\default.rules") -Raw) -match [regex]::Escape($rulesMarker))) { Fail "chezmoi overwrote create-only default.rules" }
Assert-CleanChezMoi

if ($UpdateMarker) {
    if (-not ((Get-Content (Join-Path $HOME ".fdignore") -Raw) -match [regex]::Escape($UpdateMarker))) { Fail "update marker did not reach .fdignore" }
}

foreach ($module in @(Get-Content -LiteralPath (Join-Path $RepoRoot "scripts\windows\managed-modules.txt") | Where-Object { $_.Trim() -and -not $_.Trim().StartsWith('#') })) {
    if ($module -eq "git-aliases") {
        Import-Module $module -Force -DisableNameChecking -ErrorAction Stop
    }
    else {
        Import-Module $module -Force -ErrorAction Stop
    }
}

$certificateSubject = "CN=jsilverdev Dotfiles Code Signing"
$certificate = @(Get-ChildItem Cert:\CurrentUser\My | Where-Object Subject -eq $certificateSubject)
if ($certificate.Count -ne 0) { Fail "normal-policy run unexpectedly created a dotfiles signing certificate" }

$sourceStatus = @(git -C $sourcePath status --porcelain)
if ($LASTEXITCODE -ne 0 -or $sourceStatus.Count -ne 0) { Fail "chezmoi source Git tree is dirty: $($sourceStatus -join [Environment]::NewLine)" }
$repoStatus = @(git -C $RepoRoot status --porcelain)
if ($LASTEXITCODE -ne 0 -or $repoStatus.Count -ne 0) { Fail "Actions checkout Git tree is dirty: $($repoStatus -join [Environment]::NewLine)" }
$signatureMatches = @(git -C $RepoRoot grep -n "^# SIG # Begin signature block" -- "*.ps1")
if ($LASTEXITCODE -eq 0 -or $signatureMatches.Count -ne 0) { Fail "repository PowerShell source contains an Authenticode signature block" }

$profileOutput = @(& pwsh.exe -Command "Write-Output 'profile-ok'" 2>&1)
if ($LASTEXITCODE -ne 0 -or -not ($profileOutput -contains "profile-ok")) { Fail "PowerShell profile startup failed: $($profileOutput -join [Environment]::NewLine)" }

Write-Host "Windows normal-policy assertions passed."
