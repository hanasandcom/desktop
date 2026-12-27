# Run after flutter build windows --release. Supply the exact Partner Center
# identity, publisher DN and publisher display name before Store submission.
[CmdletBinding()]
param(
    [ValidatePattern('^[A-Za-z0-9.-]{3,50}$')]
    [string] $Identity = 'Example.HanasandDesktopTest',
    [ValidateNotNullOrEmpty()]
    [string] $Publisher = 'CN=Example Test Publisher',
    [ValidateNotNullOrEmpty()]
    [string] $PublisherDisplayName = 'Example Test Publisher'
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$release = Join-Path $root 'build\windows\x64\runner\Release'
$output = Join-Path $root 'build\Hanasand-Desktop-x64.msix'
foreach ($file in 'hanasand_desktop.exe', 'flutter_windows.dll', 'data\app.so', 'data\icudtl.dat') {
    if (-not (Test-Path -LiteralPath (Join-Path $release $file) -PathType Leaf)) {
        throw "Missing $file in $release. Build the Flutter Windows x64 release first."
    }
}

$pubspec = Get-Content -LiteralPath (Join-Path $root 'pubspec.yaml') -Raw
if ($pubspec -notmatch '(?m)^version:[ \t]*(\d+)\.(\d+)\.(\d+)(?:\+[\w.-]+)?[ \t]*(?:#.*)?\r?$') {
    throw 'Expected a numeric x.y.z version with optional build metadata in pubspec.yaml.'
}
$version = '{0}.{1}.{2}.0' -f [uint16]$Matches[1], [uint16]$Matches[2], [uint16]$Matches[3]

$kits = Get-ItemPropertyValue -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows Kits\Installed Roots' -Name KitsRoot10 -ErrorAction SilentlyContinue
if (-not $kits) {
    $kits = Join-Path ${env:ProgramFiles(x86)} 'Windows Kits\10'
}
$makeAppx = Get-ChildItem -LiteralPath (Join-Path $kits 'bin') -Directory |
    Where-Object { $_.Name -match '^10\.0\.\d+\.\d+$' } |
    Sort-Object { [version]$_.Name } -Descending |
    ForEach-Object { Join-Path $_.FullName 'x64\makeappx.exe' } |
    Where-Object { Test-Path -LiteralPath $_ -PathType Leaf } |
    Select-Object -First 1
if (-not $makeAppx) {
    throw 'MakeAppx.exe was not found. Install a Windows 10 or 11 SDK with x64 packaging tools.'
}

Add-Type -AssemblyName System.Drawing
$work = Join-Path (Join-Path $root 'build') ('msix-' + [guid]::NewGuid().ToString('N'))
$layout = Join-Path $work 'layout'
$assets = Join-Path $layout 'Assets'
$package = Join-Path $work 'unsigned.msix'
New-Item -ItemType Directory -Path $assets -Force | Out-Null
try {
    # Keep DLLs, native assets and Flutter data adjacent to the executable.
    Copy-Item -LiteralPath $release -Destination (Join-Path $layout 'App') -Recurse
    $source = [System.Drawing.Image]::FromFile((Join-Path $PSScriptRoot 'hanasand.png'))
    try {
        foreach ($size in 44, 50, 150) {
            $bitmap = [System.Drawing.Bitmap]::new($size, $size)
            try {
                $graphics = [System.Drawing.Graphics]::FromImage($bitmap)
                try {
                    $graphics.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
                    $graphics.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
                    $graphics.DrawImage($source, 0, 0, $size, $size)
                } finally {
                    $graphics.Dispose()
                }
                $bitmap.Save((Join-Path $assets "Logo$size.png"), [System.Drawing.Imaging.ImageFormat]::Png)
            } finally {
                $bitmap.Dispose()
            }
        }
    } finally {
        $source.Dispose()
    }

    $publisherDN = [System.Security.SecurityElement]::Escape($Publisher)
    $display = [System.Security.SecurityElement]::Escape($PublisherDisplayName)
    $manifest = @"
<?xml version="1.0" encoding="utf-8"?>
<Package xmlns="http://schemas.microsoft.com/appx/manifest/foundation/windows10"
         xmlns:uap="http://schemas.microsoft.com/appx/manifest/uap/windows10"
         xmlns:rescap="http://schemas.microsoft.com/appx/manifest/foundation/windows10/restrictedcapabilities"
         IgnorableNamespaces="uap rescap">
  <Identity Name="$Identity" Publisher="$publisherDN" Version="$version" ProcessorArchitecture="x64" />
  <Properties>
    <DisplayName>Hanasand Desktop</DisplayName>
    <PublisherDisplayName>$display</PublisherDisplayName>
    <Logo>Assets\Logo50.png</Logo>
  </Properties>
  <Dependencies>
    <TargetDeviceFamily Name="Windows.Desktop" MinVersion="10.0.19041.0" MaxVersionTested="10.0.26100.0" />
    <PackageDependency Name="Microsoft.VCLibs.140.00.UWPDesktop"
      Publisher="CN=Microsoft Corporation, O=Microsoft Corporation, L=Redmond, S=Washington, C=US"
      MinVersion="14.0.30704.0" />
  </Dependencies>
  <Resources>
    <Resource Language="en-US" />
    <Resource Language="nb-NO" />
    <Resource Language="es-ES" />
  </Resources>
  <Applications>
    <Application Id="HanasandDesktop" Executable="App\hanasand_desktop.exe" EntryPoint="Windows.FullTrustApplication">
      <uap:VisualElements DisplayName="Hanasand Desktop" Description="Hanasand Desktop"
        Square150x150Logo="Assets\Logo150.png" Square44x44Logo="Assets\Logo44.png" BackgroundColor="transparent" />
      <Extensions>
        <uap:Extension Category="windows.protocol">
          <uap:Protocol Name="hanasand">
            <uap:DisplayName>Hanasand sign-in</uap:DisplayName>
          </uap:Protocol>
        </uap:Extension>
        <uap:Extension Category="windows.protocol">
          <uap:Protocol Name="hanasand-desktop">
            <uap:DisplayName>Hanasand desktop sign-in</uap:DisplayName>
          </uap:Protocol>
        </uap:Extension>
      </Extensions>
    </Application>
  </Applications>
  <Capabilities>
    <rescap:Capability Name="runFullTrust" />
  </Capabilities>
</Package>
"@
    [System.IO.File]::WriteAllText((Join-Path $layout 'AppxManifest.xml'), $manifest, [System.Text.UTF8Encoding]::new($false))
    & $makeAppx pack /d $layout /p $package
    if ($LASTEXITCODE -ne 0) {
        throw "MakeAppx failed with exit code $LASTEXITCODE."
    }
    Move-Item -LiteralPath $package -Destination $output -Force
    Write-Output "Unsigned MSIX $version created at $output"
} finally {
    Remove-Item -LiteralPath $work -Recurse -Force
}
