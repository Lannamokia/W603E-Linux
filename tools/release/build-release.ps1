# RC2_POWER1 re-build entry point. Run from PowerShell 7, with a new short ASCII J: path.
# Example: .\tools\release\build-release.ps1 -Work J:\w603e-rc2-power1-new
# For the separate SC8886 test image: .\tools\release\build-release.ps1 -Test15 -Work J:\w603e-full-test15
# -Next: use the separate root prepared by prepare-smb.sh, same verified #15 boot.
# -Mesa: independent #16 Panfrost + SMB, after assemble-mesa16.sh.
# No connected device needed. Refuses existing work or release output paths.
param([Parameter(Mandatory=$true)][string]$Work,
      [switch]$Test15,
      [switch]$Next,
      [switch]$Mesa,
      [string]$Bin='C:\temp\rkdev337\RKDevTool_v3.37_for_window\bin',
      [string]$SevenZip='C:\Program Files\7-Zip\7z.exe')
$ErrorActionPreference='Stop'
if (($Test15 -and $Next) -or ($Mesa -and ($Test15 -or $Next))) { throw 'Choose only one release profile' }
$tag='W603E_V2_Debian13_KDE_RK612_20261229_RC2_POWER1'
if ($Test15 -or $Next) { $tag='W603E_V2_Debian13_KDE_RK612_20261229_TEST15_SC8886' }
if ($Next) { $tag+='_SMB' }
if ($Mesa) { $tag='W603E_V2_Debian13_KDE_RK612_20261229_TEST16_MESA_SMB_R5' }
$project=(Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$dist=Join-Path $project "out\$tag"
if ($Work -notmatch '^J:\\[A-Za-z0-9_-]+$'){throw 'Use a fresh J:\short-name working directory'}
foreach ($path in $dist,"$dist.7z","$dist.7z.sha256",$Work) {
    if (Test-Path -LiteralPath $path){throw "Refusing to overwrite: $path"}
}
if ((Get-PSDrive J).Free -lt 38GB){throw 'Need at least 38 GiB of free space on J:'}
foreach ($path in "$Bin\RKImageMaker.exe","$Bin\AFPTool.exe",$SevenZip) {
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)){throw "Missing tool: $path"}
}
$null=Get-Command python,wsl
$null=New-Item -ItemType Directory -Path $Work,"$Work\checks"
$profileName=if ($Mesa) { "mesa16" } elseif ($Next) { "test15-smb" } elseif ($Test15) { "test15" } else { "power1" }
$linuxWork='/mnt/j/'+(Split-Path $Work -Leaf)
Push-Location $project
try {
    & wsl -d Debian -u root -- bash tools/release/build-rootfs.sh $linuxWork $profileName | Tee-Object -FilePath "$Work\checks\build.log"
    if ($LASTEXITCODE -ne 0){throw 'Rootfs generation failed'}
    & "$PSScriptRoot\pack-rkfw.ps1" -Work $Work -Bin $Bin -Test15:($Test15 -or $Next) -Mesa:$Mesa
    $null=New-Item -ItemType Directory -Path $dist,"$Work\rkfw-unpacked","$Work\rkaf-unpacked"
    [IO.File]::Copy("$Work\pack\update.img","$dist\update.img",$false)
    Push-Location $Work
    try {
        & "$Bin\RKImageMaker.exe" -unpack '.\pack\update.img' '.\rkfw-unpacked' | Tee-Object -FilePath '.\checks\maker-unpack.log'
        if ($LASTEXITCODE -ne 0){throw 'RKFW extraction failed'}
        & "$Bin\AFPTool.exe" -unpack '.\rkfw-unpacked\firmware.img' '.\rkaf-unpacked' | Tee-Object -FilePath '.\checks\afp-unpack.log'
        if ($LASTEXITCODE -ne 0){throw 'RKAF extraction failed'}
    } finally {Pop-Location}
    & python -u "$PSScriptRoot\verify-rkfw.py" $Work $dist $profileName | Tee-Object -FilePath "$Work\checks\verified.txt"
    if ($LASTEXITCODE -ne 0){throw 'RKFW verification failed'}
    & wsl -d Debian -u root -- unshare -m --propagation private bash tools/release/validate-extracted.sh $linuxWork $profileName | Tee-Object -FilePath "$Work\checks\extracted.log"
    if ($LASTEXITCODE -ne 0){throw 'Extracted rootfs smoke test failed'}
    & "$PSScriptRoot\publish.ps1" -Work $Work -SevenZip $SevenZip -Test15:$Test15 -Next:$Next -Mesa:$Mesa
    if ($Mesa) {
        & wsl -d Debian -u root -e bash tools/release/clean-mesa16-objects.sh
        if ($LASTEXITCODE -ne 0) {Write-Warning 'Release verified, but the WSL build cache was not trimmed.'}
    }
} finally {Pop-Location}
