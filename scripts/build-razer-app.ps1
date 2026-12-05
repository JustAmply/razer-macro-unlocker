param([switch]$SelfContained, [string]$Python = 'python')
$ErrorActionPreference = 'Stop'
$repo = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))

function Assert-BundleFiles([string]$Directory, [string[]]$Names) {
    foreach ($name in $Names) {
        $path = Join-Path $Directory $name
        $item = Get-Item -LiteralPath $path -ErrorAction SilentlyContinue
        if ($item -isnot [IO.FileInfo] -or $item.Length -eq 0 -or
            ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            throw "Expected a nonempty build output file: $path"
        }
    }
}

$dist = Join-Path $repo 'dist'
$output = Join-Path $dist 'RazerMacroUnlocker'
foreach ($directory in @($dist, $output)) {
    $item = Get-Item -LiteralPath $directory -ErrorAction SilentlyContinue
    if ($item -and (-not $item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint))) {
        throw "Expected a local build output directory: $directory"
    }
}
[IO.Directory]::CreateDirectory($dist) | Out-Null
$lock = [IO.File]::Open((Join-Path $dist '.app-build.lock'), 'OpenOrCreate', 'ReadWrite', 'None')
$stage = Join-Path $dist ('.app-build-' + [guid]::NewGuid().ToString('N'))
$preserveBackup = $false
try {
    [IO.Directory]::CreateDirectory($stage) | Out-Null
    & (Join-Path $PSScriptRoot 'setup-razer-app.ps1')
    $selfContainedValue = $SelfContained.IsPresent.ToString().ToLowerInvariant()
    $bundle = Join-Path $stage 'app'
    $runtime = Join-Path $bundle 'runtime'
    $keyboardOutput = Join-Path $stage 'keyboard'
    $keyboardName = 'RazerMacroUnlocker.Keyboard.exe'
    $keyboard = Join-Path $keyboardOutput $keyboardName
    $editorFiles = @(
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
    if ($SelfContained) {
        $runtimeFiles = @('coreclr.dll', 'hostfxr.dll', 'hostpolicy.dll', 'System.Private.CoreLib.dll')
        $editorFiles += $runtimeFiles
        $hostFiles += $runtimeFiles + 'System.Windows.Forms.dll'
    }

    & $Python -m PyInstaller --clean --noconfirm --onefile --noconsole --name RazerMacroUnlocker.Keyboard --distpath $keyboardOutput --workpath (Join-Path $stage 'keyboard-work') --specpath $stage --exclude-module ssl --exclude-module _ssl --exclude-module hashlib --exclude-module _hashlib (Join-Path $repo 'razer_unlocker.pyw')
    if ($LASTEXITCODE -ne 0) { throw 'Keyboard helper build failed. Install scripts/requirements-build.txt for the selected Python interpreter.' }
    Assert-BundleFiles $keyboardOutput $keyboardName
    & $Python (Join-Path $repo 'scripts/smoke_exe.py') $keyboard
    if ($LASTEXITCODE -ne 0) { throw 'Keyboard helper smoke test failed.' }

    dotnet publish (Join-Path $repo 'src/RazerMacroUnlocker.WinUI/RazerMacroUnlocker.WinUI.csproj') -c Release -r win-x64 --self-contained $selfContainedValue -o $bundle
    if ($LASTEXITCODE -ne 0) { throw "RazerMacroUnlocker editor build failed ($LASTEXITCODE)." }
    Assert-BundleFiles $bundle $editorFiles

    dotnet publish (Join-Path $repo 'src/RazerMacroUnlocker/RazerMacroUnlocker.csproj') -c Release -r win-x64 --self-contained $selfContainedValue -o $runtime
    if ($LASTEXITCODE -ne 0) { throw "RazerMacroUnlocker host build failed ($LASTEXITCODE)." }
    Copy-Item -LiteralPath $keyboard -Destination (Join-Path $runtime $keyboardName)
    Assert-BundleFiles $runtime ($hostFiles + $keyboardName)

    $backup = Join-Path $stage 'previous'
    if ([IO.Directory]::Exists($output)) {
        try { [IO.Directory]::Move($output, $backup) }
        catch { throw "Could not replace '$output'. Close any running copy from that folder and check write access. $($_.Exception.Message)" }
    }
    try { [IO.Directory]::Move($bundle, $output) }
    catch {
        if ([IO.Directory]::Exists($backup)) {
            $preserveBackup = $true
            try { [IO.Directory]::Move($backup, $output) }
            catch { throw "Could not restore the previous app bundle. It is still at '$backup'. $($_.Exception.Message)" }
            $preserveBackup = $false
        }
        throw
    }
    Write-Host "Ready: $(Join-Path $output 'RazerMacroUnlocker.exe')"
}
finally {
    try {
        if (-not $preserveBackup -and (Test-Path -LiteralPath $stage)) {
            $resolved = (Resolve-Path -LiteralPath $stage).ProviderPath
            if ([IO.Path]::GetDirectoryName($resolved) -eq $dist -and
                (Split-Path $resolved -Leaf) -like '.app-build-*') {
                Remove-Item -LiteralPath $resolved -Recurse -Force -ErrorAction Continue
            }
        }
    }
    finally { $lock.Dispose() }
}
