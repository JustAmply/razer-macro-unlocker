$ErrorActionPreference = 'Stop'
$repo = Split-Path $PSScriptRoot -Parent
$temporary = [IO.Path]::GetFullPath([IO.Path]::GetTempPath())
$fixture = Join-Path $temporary ('razer-bundle-test-' + [guid]::NewGuid().ToString('N'))
$scripts = Join-Path $fixture 'checkout with spaces/scripts'
$build = Join-Path $scripts 'build-razer-app.ps1'
$result = Join-Path $fixture 'checkout with spaces/dist/RazerMacroUnlocker'
$editor = @(
    'RazerMacroUnlocker.exe', 'RazerMacroUnlocker.dll', 'RazerMacroUnlocker.Core.dll',
    'RazerMacroUnlocker.deps.json', 'RazerMacroUnlocker.runtimeconfig.json',
    'Microsoft.ui.xaml.dll', 'Microsoft.WinUI.dll', 'resources.pri',
    'Assets/RazerMacroUnlocker.ico', 'Assets/RazerMacroUnlocker.png'
)
$hostFiles = @(
    'RazerMacroUnlocker.Host.exe', 'RazerMacroUnlocker.Host.dll', 'RazerMacroUnlocker.Core.dll',
    'RazerMacroUnlocker.Host.deps.json', 'RazerMacroUnlocker.Host.runtimeconfig.json',
    'VirtualDesktopAccessor.dll', 'LICENSE-VirtualDesktopAccessor.txt'
)
$runtimeFiles = @('coreclr.dll', 'hostfxr.dll', 'hostpolicy.dll', 'System.Private.CoreLib.dll')
$global:RazerBundleTest = @{ Editor = $editor; HostFiles = $hostFiles; RuntimeFiles = $runtimeFiles }

function Write-FixtureFile([string]$Path) {
    $state = $global:RazerBundleTest
    [IO.Directory]::CreateDirectory((Split-Path $Path -Parent)) | Out-Null
    if ($Path -like "*$($state.Missing)") {
        if ($state.Defect -eq 'directory') { [IO.Directory]::CreateDirectory($Path) | Out-Null }
        if ($state.Defect -eq 'empty') { [IO.File]::WriteAllText($Path, '') }
        return
    }
    [IO.File]::WriteAllText($Path, $state.Payload)
}

function dotnet {
    $state = $global:RazerBundleTest
    $isEditor = (Split-Path $args[1] -Leaf) -eq 'RazerMacroUnlocker.WinUI.csproj'
    $state.Publishes.Add($(if ($isEditor) { 'editor' } else { 'host' }))
    $expectedMode = $state.SelfContained.ToString().ToLowerInvariant()
    $global:LASTEXITCODE = 0
    if ($args[0] -ne 'publish' -or $args[3] -ne 'Release' -or $args[5] -ne 'win-x64' -or
        $args[7] -ne $expectedMode -or $args[8] -ne '-o') {
        throw 'Unexpected publish invocation.'
    }
    if ($isEditor -and $state.Defect -eq 'publish') { $global:LASTEXITCODE = 37; return }
    $files = if ($isEditor) { $state.Editor } else { $state.HostFiles }
    if ($state.SelfContained) {
        $files += $state.RuntimeFiles
        if (-not $isEditor) { $files += 'System.Windows.Forms.dll' }
    }
    foreach ($name in $files) { Write-FixtureFile (Join-Path $args[9] $name) }
}

function Invoke-BundleTestPython {
    $global:LASTEXITCODE = 0
    if ($args[0] -eq '-m' -and $args[1] -eq 'PyInstaller') {
        $destination = $args[[Array]::IndexOf($args, '--distpath') + 1]
        Write-FixtureFile (Join-Path $destination 'RazerMacroUnlocker.Keyboard.exe')
    } elseif ($args[0] -notlike '*smoke_exe.py') {
        throw 'Unexpected Python invocation.'
    }
}

function Get-BundleFileHashes([string]$Directory) {
    $hashes = @{}
    if (Test-Path -LiteralPath $Directory -PathType Container) {
        foreach ($file in Get-ChildItem -LiteralPath $Directory -File -Recurse -Force) {
            $relative = [IO.Path]::GetRelativePath($Directory, $file.FullName)
            $hashes[$relative] = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash
        }
    }
    return $hashes
}

function Invoke-BundleTest([string]$Missing, [string]$Defect, [bool]$SelfContained = $false) {
    $state = $global:RazerBundleTest
    $state.Missing = if ($Missing) { $Missing } else { '<no omission>' }
    $state.Defect = $Defect
    $state.SelfContained = $SelfContained
    $state.Payload = [guid]::NewGuid().ToString('N')
    $state.Publishes = [Collections.Generic.List[string]]::new()
    $messages = [Collections.Generic.List[string]]::new()
    $failure = $null
    $previousExitCode = $global:LASTEXITCODE
    try { & $build -Python Invoke-BundleTestPython -SelfContained:$SelfContained *>&1 | ForEach-Object { $messages.Add([string]$_) } }
    catch { $failure = $_.Exception.Message }
    finally { $global:LASTEXITCODE = $previousExitCode }
    $ready = @($messages -match '^Ready:').Count -ne 0
    if ($Missing -or $Defect -eq 'publish') {
        $expected = if ($Missing) { $Missing } else { 'editor build failed (37)' }
        if ($ready -or -not $failure -or -not $failure.Contains($expected)) {
            throw "Expected failure naming $expected. Got: $failure"
        }
        $previous = $state.PreviousBundle
        $current = Get-BundleFileHashes $result
        $paths = @($previous.Keys) + @($current.Keys)
        $changed = $paths | Sort-Object -Unique | Where-Object { $previous[$_] -ne $current[$_] }
        if ($changed) { throw "A failed build changed the previous bundle: $($changed -join ', ')." }
        if ($Defect -eq 'publish' -and $state.Publishes -contains 'host') { throw 'Editor failure did not stop publish.' }
        return
    }
    $expectedFiles = $editor + @(($hostFiles + 'RazerMacroUnlocker.Keyboard.exe') | ForEach-Object { "runtime/$_" })
    if ($SelfContained) {
        $expectedFiles += $runtimeFiles + @($runtimeFiles | ForEach-Object { "runtime/$_" }) + 'runtime/System.Windows.Forms.dll'
    }
    if ($failure -or -not $ready) { throw "Complete fixture build failed: $failure" }
    foreach ($name in $expectedFiles) {
        if ([IO.File]::ReadAllText((Join-Path $result $name)) -ne $state.Payload) { throw "Missing fresh $name." }
    }
    $state.PreviousBundle = Get-BundleFileHashes $result
}

function Test-RedirectedDist {
    $checkout = Join-Path $fixture 'redirected checkout'
    $redirectedScripts = Join-Path $checkout 'scripts'
    $redirectedDist = Join-Path $checkout 'dist'
    $target = Join-Path $fixture 'dist target'
    $sentinel = Join-Path $target 'keep.txt'
    [IO.Directory]::CreateDirectory($redirectedScripts) | Out-Null
    [IO.Directory]::CreateDirectory($target) | Out-Null
    Copy-Item -LiteralPath $build,(Join-Path $scripts 'setup-razer-app.ps1') -Destination $redirectedScripts
    [IO.File]::WriteAllText($sentinel, 'original')
    New-Item -ItemType Junction -Path $redirectedDist -Target $target | Out-Null
    try {
        $failure = $null
        try { & (Join-Path $redirectedScripts 'build-razer-app.ps1') -Python Invoke-BundleTestPython }
        catch { $failure = $_.Exception.Message }
        if ($failure -notlike 'Expected a local build output directory:*' -or
            -not $failure.Contains($redirectedDist) -or
            @(Get-ChildItem -LiteralPath $target -Force).Count -ne 1 -or
            [IO.File]::ReadAllText($sentinel) -ne 'original') {
            throw "Expected the redirected dist directory to be rejected before writes. Got: $failure"
        }
    }
    finally { [IO.Directory]::Delete($redirectedDist) }
}

try {
    [IO.Directory]::CreateDirectory($scripts) | Out-Null
    Copy-Item -LiteralPath (Join-Path $repo 'scripts/build-razer-app.ps1') -Destination $build
    [IO.File]::WriteAllText((Join-Path $scripts 'setup-razer-app.ps1'), '')
    Push-Location -LiteralPath $fixture
    try {
        Invoke-BundleTest '' ''
        Invoke-BundleTest '' '' $true
        foreach ($name in @('RazerMacroUnlocker.exe', 'resources.pri', 'RazerMacroUnlocker.Host.exe',
                            'RazerMacroUnlocker.Keyboard.exe', 'VirtualDesktopAccessor.dll', 'LICENSE-VirtualDesktopAccessor.txt')) {
            Invoke-BundleTest $name 'missing'
        }
        Invoke-BundleTest 'RazerMacroUnlocker.exe' 'empty'
        Invoke-BundleTest 'RazerMacroUnlocker.Host.exe' 'directory'
        Invoke-BundleTest 'System.Windows.Forms.dll' 'missing' $true
        Invoke-BundleTest '' 'publish'
        Test-RedirectedDist
    }
    finally { Pop-Location }
    Write-Host 'App bundle checks passed.'
}
finally {
    Remove-Variable -Name RazerBundleTest -Scope Global
    if (Test-Path -LiteralPath $fixture) {
        $resolved = (Resolve-Path -LiteralPath $fixture).ProviderPath
        if ([IO.Path]::GetDirectoryName($resolved) -eq [IO.Path]::TrimEndingDirectorySeparator($temporary)) {
            Remove-Item -LiteralPath $resolved -Recurse -Force
        }
    }
}
