# setup-rust.ps1 - Installation / verification de la toolchain Rust (Windows, MSVC)
# Lancer :  powershell -ExecutionPolicy Bypass -File "$env:USERPROFILE\.cargo\setup-rust.ps1"
# Log    :  %USERPROFILE%\.cargo\setup-rust.log

$ErrorActionPreference = 'Continue'
$CargoBin   = Join-Path $env:USERPROFILE '.cargo\bin'
$Project    = 'D:\Projects\zigzag'
$LogFile    = Join-Path $env:USERPROFILE '.cargo\setup-rust.log'
$Results    = [ordered]@{}

Start-Transcript -Path $LogFile -Force | Out-Null

function Step($t) { Write-Host ""; Write-Host "==== $t ====" -ForegroundColor Cyan }
function Ok($m)   { Write-Host "  [OK]  $m" -ForegroundColor Green }
function Warn($m) { Write-Host "  [!!]  $m" -ForegroundColor Yellow }
function Bad($m)  { Write-Host "  [KO]  $m" -ForegroundColor Red }
function Run {
    param([string]$Exe, [string[]]$ArgList)
    Write-Host "  > $Exe $($ArgList -join ' ')" -ForegroundColor DarkGray
    & $Exe @ArgList 2>&1 | ForEach-Object { Write-Host "    $_" }
    return $LASTEXITCODE
}
function Reload-Path {
    $env:Path = [Environment]::GetEnvironmentVariable('Path','Machine') + ';' +
                [Environment]::GetEnvironmentVariable('Path','User')
}

# ---------------------------------------------------------------------------
Step "1. Detection de l'existant"
foreach ($exe in 'rustup','cargo','rustc','rustup-init') {
    $w = where.exe $exe 2>$null
    if ($w) { Ok "where.exe $exe -> $($w -join ', ')" } else { Warn "where.exe $exe -> introuvable dans le PATH" }
}
$rustupExe = Join-Path $CargoBin 'rustup.exe'
$cargoExe  = Join-Path $CargoBin 'cargo.exe'
Write-Host "  $rustupExe : $(Test-Path $rustupExe)"
Write-Host "  $cargoExe  : $(Test-Path $cargoExe)"
foreach ($pf in $env:ProgramFiles, ${env:ProgramFiles(x86)}) {
    if ($pf -and (Test-Path (Join-Path $pf 'Rust'))) { Warn "Installation MSI detectee : $pf\Rust (peut entrer en conflit avec rustup)" }
}
$hasWinget = [bool](Get-Command winget -ErrorAction SilentlyContinue)
if ($hasWinget) {
    $wl = winget list --exact --id Rustlang.Rustup --accept-source-agreements 2>$null | Out-String
    if ($wl -match 'Rustlang.Rustup') { Ok "winget : Rustlang.Rustup enregistre" } else { Write-Host "  winget : Rustlang.Rustup non enregistre" }
}

# ---------------------------------------------------------------------------
Step "2. Installation / initialisation de rustup + toolchain stable"
if (-not (Test-Path $rustupExe)) {
    $initLocal = @("$env:USERPROFILE\Downloads\rustup-init.exe", "$env:TEMP\rustup-init.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1
    if ($initLocal) {
        Write-Host "  rustup-init.exe trouve : $initLocal"
        Run $initLocal @('-y','--default-toolchain','stable','--profile','default') | Out-Null
    } elseif ($hasWinget) {
        Run 'winget' @('install','--exact','--id','Rustlang.Rustup','--force','--silent','--accept-source-agreements','--accept-package-agreements') | Out-Null
    } else {
        $dst = Join-Path $env:TEMP 'rustup-init.exe'
        Write-Host "  Telechargement de l'installateur officiel (static.rust-lang.org)..."
        Invoke-WebRequest 'https://static.rust-lang.org/rustup/dist/x86_64-pc-windows-msvc/rustup-init.exe' -OutFile $dst -UseBasicParsing
        Run $dst @('-y','--default-toolchain','stable','--profile','default') | Out-Null
    }
} else {
    Ok "rustup.exe deja present, pas de reinstallation"
}
if (Test-Path $rustupExe) {
    Run $rustupExe @('toolchain','install','stable','--profile','default') | Out-Null
    Run $rustupExe @('default','stable') | Out-Null
    $Results['rustup / toolchain stable'] = 'OK'
} else {
    Bad "rustup.exe toujours absent apres installation"
    $Results['rustup / toolchain stable'] = 'ECHEC'
}

# ---------------------------------------------------------------------------
Step "3. Prerequis MSVC (link.exe + Windows SDK)"
$vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
$vcPath = $null
if (Test-Path $vswhere) {
    $vcPath = & $vswhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath 2>$null
}
$linkExe = $null
if ($vcPath) {
    $linkExe = Get-ChildItem -Path (Join-Path $vcPath 'VC\Tools\MSVC') -Recurse -Filter link.exe -ErrorAction SilentlyContinue |
               Where-Object { $_.FullName -match 'Hostx64\\x64' } | Select-Object -First 1
}
$rcExe = Get-ChildItem -Path (Join-Path ${env:ProgramFiles(x86)} 'Windows Kits\10\bin') -Recurse -Filter rc.exe -ErrorAction SilentlyContinue |
         Where-Object { $_.FullName -match '\\x64\\' } | Select-Object -First 1

if ($linkExe) { Ok "MSVC : $($linkExe.FullName)" } else { Bad "MSVC link.exe introuvable (outils C++ x64/x86 manquants)" }
if ($rcExe)   { Ok "Windows SDK : $($rcExe.FullName)" } else { Warn "Windows SDK (rc.exe) introuvable - utilise par build.rs (winresource) de zigzag" }

if (-not $linkExe -or -not $rcExe) {
    Warn "Visual Studio Build Tools avec la charge 'Developpement desktop en C++' est requis (~6-8 Go, droits admin)."
    $ans = Read-Host "  Installer maintenant via winget ? (O/N)"
    if ($ans -match '^[oOyY]') {
        Run 'winget' @('install','--exact','--id','Microsoft.VisualStudio.2022.BuildTools','--accept-source-agreements','--accept-package-agreements',
                       '--override','--wait --passive --add Microsoft.VisualStudio.Workload.VCTools --includeRecommended') | Out-Null
        $Results['MSVC Build Tools'] = 'installe (verifier ci-dessous)'
    } else {
        $Results['MSVC Build Tools'] = 'MANQUANT (installation refusee)'
    }
} else {
    $Results['MSVC Build Tools'] = 'OK'
}

# ---------------------------------------------------------------------------
Step "4. PATH utilisateur permanent"
$userPath = [Environment]::GetEnvironmentVariable('Path','User')
$entries  = @()
if ($userPath) { $entries = $userPath -split ';' | Where-Object { $_ -ne '' } }
$present = $entries | Where-Object {
    $e = [Environment]::ExpandEnvironmentVariables($_).TrimEnd('\')
    $e -ieq $CargoBin.TrimEnd('\')
}
if ($present) {
    Ok "$CargoBin deja dans le PATH utilisateur"
} else {
    $newPath = (@($entries) + $CargoBin) -join ';'
    [Environment]::SetEnvironmentVariable('Path', $newPath, 'User')
    Ok "Ajoute au PATH utilisateur : $CargoBin"
}
Reload-Path
$Results['PATH utilisateur'] = 'OK'

# ---------------------------------------------------------------------------
Step "5. Verification finale"
foreach ($t in 'rustup','rustc','cargo') {
    $v = & $t --version 2>&1 | Select-Object -First 1
    if ($LASTEXITCODE -eq 0) { Ok "$t --version -> $v"; $Results["$t --version"] = "$v" }
    else { Bad "$t --version a echoue : $v"; $Results["$t --version"] = 'ECHEC' }
}
if (Test-Path $Project) {
    Push-Location $Project
    $code = Run 'cargo' @('check')
    Pop-Location
    if ($code -eq 0) { Ok "cargo check dans $Project : succes"; $Results['cargo check zigzag'] = 'OK' }
    else { Bad "cargo check a echoue (code $code)"; $Results['cargo check zigzag'] = "ECHEC (code $code)" }
} else {
    Warn "$Project introuvable"; $Results['cargo check zigzag'] = 'projet introuvable'
}

# ---------------------------------------------------------------------------
Step "Resume"
$Results.GetEnumerator() | ForEach-Object { Write-Host ("  {0,-28} {1}" -f $_.Key, $_.Value) }
Write-Host ""
Write-Host "Log complet : $LogFile"
Write-Host "Ouvre un NOUVEAU terminal pour que le PATH soit pris en compte partout (VS Code compris)."
Stop-Transcript | Out-Null
