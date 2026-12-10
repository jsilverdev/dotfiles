# Regression checks for the WinGet lifecycle and safe terminal settings merge.
$ErrorActionPreference = "Stop"
$repo = (Resolve-Path (Join-Path $PSScriptRoot "../..")).Path
$source = Join-Path $repo "install.ps1"
$tokens = $null
$parseErrors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile($source, [ref]$tokens, [ref]$parseErrors)
if ($parseErrors.Count -ne 0) { throw "install.ps1 contains parser errors." }

# Load function definitions only; never execute the installer itself.
foreach ($name in @("Test-WinGetPackageInstalled", "Install-WithWinget", "Merge-WindowsTerminalSettings", "Install-OptionalApps")) {
    $definition = $ast.Find({ param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $name }, $true)
    if ($null -eq $definition) { throw "Missing function $name." }
    . ([scriptblock]::Create($definition.Extent.Text))
}
$WinGetNoApplicationsFound = -1978335212
$WinGetUpdateNotApplicable = -1978335189
$script:responses = [System.Collections.Generic.Queue[int]]::new()
$script:calls = [System.Collections.Generic.List[string]]::new()
function winget {
    $script:calls.Add(($args -join " "))
    if ($script:responses.Count -eq 0) { throw "Unexpected winget call: $($args -join ' ')" }
    $global:LASTEXITCODE = $script:responses.Dequeue()
}
function Assert([bool]$Condition, [string]$Message) { if (-not $Condition) { throw $Message } }

# Missing package: install it, rather than treating errors as 'not installed'.
$script:responses.Enqueue($WinGetNoApplicationsFound)
$script:responses.Enqueue(0)
Install-WithWinget -AppId "Fixture.Example" -Alias "__dotfiles_test_absent__" -Scope user
Assert ($script:calls.Count -eq 2 -and $script:calls[0].StartsWith("list ") -and $script:calls[1].StartsWith("install ")) "Missing-package path did not install."
$script:calls.Clear()

# A failed lookup must not trigger an unintended installation.
$script:responses.Enqueue(5)
$failed = $false
try { Install-WithWinget -AppId "Fixture.Example" -Alias "__dotfiles_test_absent__" } catch { $failed = $true }
Assert ($failed -and $script:calls.Count -eq 1) "Failed lookup did not stop installation."
$script:calls.Clear()

# Installed / unchanged, already-current, and successfully updated paths.
$script:responses.Enqueue(0)
Install-WithWinget -AppId "Fixture.Example" -Alias "__dotfiles_test_absent__"
Assert ($script:calls.Count -eq 1) "Installed package should not reinstall."
$script:calls.Clear()
$script:responses.Enqueue(0)
$script:responses.Enqueue($WinGetUpdateNotApplicable)
Install-WithWinget -AppId "Fixture.Example" -Alias "__dotfiles_test_absent__" -Update
Assert ($script:calls.Count -eq 2 -and $script:calls[1].StartsWith("upgrade ")) "No-update outcome was not handled."
$script:calls.Clear()
$script:responses.Enqueue(0)
$script:responses.Enqueue(0)
Install-WithWinget -AppId "Fixture.Example" -Alias "__dotfiles_test_absent__" -Update
Assert ($script:calls.Count -eq 2) "Upgrade path failed."
$script:calls.Clear()

# The executable can be installed (for example via mise) even when WinGet
# cannot match the package ID for an upgrade. This is not an installer failure.
function __dotfiles_test_present__ { }
$script:calls.Clear()
$script:responses.Enqueue($WinGetNoApplicationsFound)
Install-WithWinget -AppId "Fixture.Example" -Alias "__dotfiles_test_present__" -Update
Assert ($script:calls.Count -eq 1 -and $script:calls[0].StartsWith("upgrade ")) "Unrecognized package upgrade must be skipped."
Assert ($script:responses.Count -eq 0) "Unrecognized package upgrade left unexpected responses."
$script:calls.Clear()

# Unexpected upgrade errors must propagate.
$script:responses.Enqueue(0)
$script:responses.Enqueue(7)
$failed = $false
try { Install-WithWinget -AppId "Fixture.Example" -Alias "__dotfiles_test_absent__" -Update } catch { $failed = $true }
Assert $failed "Unexpected upgrade error was swallowed."

# Atomic replacement: invalid JSON must leave the original settings untouched.
if (Get-Command jq -ErrorAction SilentlyContinue) {
    $fixture = Join-Path ([IO.Path]::GetTempPath()) ("dotfiles-terminal-" + [guid]::NewGuid().ToString("N"))
    New-Item -ItemType Directory -Path $fixture | Out-Null
    try {
        $target = Join-Path $fixture "settings.json"
        $config = Join-Path $fixture "config.json"
        $original = '{"theme":"dark","profiles":{"defaults":{"old":true}}}'
        [IO.File]::WriteAllText($target, $original)
        [IO.File]::WriteAllText($config, '{"profiles":{"defaults":{"font":{"face":"Caskaydia"}}}}')
        Merge-WindowsTerminalSettings -Source $config -Destination $target
        $updated = Get-Content -LiteralPath $target -Raw | ConvertFrom-Json
        Assert ($updated.theme -eq "dark" -and $updated.profiles.defaults.font.face -eq "Caskaydia") "Terminal merge lost settings."
        $before = [IO.File]::ReadAllText($target)
        [IO.File]::WriteAllText($config, '{invalid')
        $failed = $false
        try { Merge-WindowsTerminalSettings -Source $config -Destination $target 2>$null } catch { $failed = $true }
        Assert ($failed -and [IO.File]::ReadAllText($target) -eq $before) "Failed merge modified original settings."
    }
    finally {
        Remove-Item -LiteralPath $fixture -Recurse -Force -ErrorAction SilentlyContinue
    }
}
else { throw "jq is required for terminal merge regression tests." }
# The interactive options are tested with synthetic manifest entries. No real
# applications or WSL are installed by these regression tests.
$script:optionalCalls = [System.Collections.Generic.List[string]]::new()
$script:optionalPrompts = 0
$script:refreshCalls = 0
$script:optionalInput = ""
$ManagedApps = @(
    [pscustomobject]@{ Category = "optional"; Name = "Fixture One"; AppId = "Fixture.One"; Alias = ""; Scope = "user" },
    [pscustomobject]@{ Category = "optional"; Name = "Fixture Two"; AppId = "Fixture.Two"; Alias = ""; Scope = "" },
    [pscustomobject]@{ Category = "core"; Name = "Not Optional"; AppId = "Fixture.Core"; Alias = "fixture"; Scope = "user" }
)
function Read-Host {
    param([string]$Prompt)
    $script:optionalPrompts++
    return $script:optionalInput
}
function Install-WithWinget {
    param([string]$AppId, [string]$Alias, [string]$Scope, [switch]$Update)
    $script:optionalCalls.Add("$AppId/$($Update.IsPresent)")
}
function Refresh-Path { $script:refreshCalls++ }

$NonInteractive = $false
$Update = $false
$script:optionalInput = "2,1-2,2,99,invalid"
Install-OptionalApps
Assert (($script:optionalCalls -join ",") -eq "Fixture.One/False,Fixture.Two/False") "Interactive selection did not deduplicate, order, or filter indices."
Assert ($script:optionalPrompts -eq 1 -and $script:refreshCalls -eq 1) "Interactive selection did not prompt and refresh exactly once."

$script:optionalCalls.Clear()
$Update = $true
$script:optionalInput = "2"
Install-OptionalApps
Assert (($script:optionalCalls -join ",") -eq "Fixture.Two/True") "Interactive update did not forward the Update switch."

$script:optionalCalls.Clear()
$script:optionalInput = "0,4,nonsense,2-1"
Install-OptionalApps
Assert ($script:optionalCalls.Count -eq 0) "Invalid interactive choices started an install."

$script:optionalCalls.Clear()
$NonInteractive = $true
$promptCount = $script:optionalPrompts
$refreshCount = $script:refreshCalls
Install-OptionalApps
Assert ($script:optionalCalls.Count -eq 0 -and $script:optionalPrompts -eq $promptCount -and $script:refreshCalls -eq $refreshCount) "Non-interactive mode prompted or installed optional applications."

# A handled negative test can leave a nonzero native jq exit code in
# LASTEXITCODE; signal success explicitly only after every assertion passed.
Write-Host "WinGet and Windows Terminal regression tests passed."
exit 0
