param([Parameter(Mandatory=$true)][string]$Work,
      [switch]$Test15,
      [switch]$Next,
      [switch]$Mesa,
      [string]$SevenZip='C:\Program Files\7-Zip\7z.exe')
$ErrorActionPreference='Stop'
if (($Test15 -and $Next) -or ($Mesa -and ($Test15 -or $Next))) { throw 'Choose only one release profile' }
$tag='W603E_V2_Debian13_KDE_RK612_20261229_RC2_POWER1'
if ($Test15 -or $Next) { $tag='W603E_V2_Debian13_KDE_RK612_20261229_TEST15_SC8886' }
if ($Next) { $tag+='_SMB' }
if ($Mesa) { $tag='W603E_V2_Debian13_KDE_RK612_20261229_TEST16_MESA_SMB_R5' }
$parent=(Resolve-Path (Join-Path $PSScriptRoot '..\..\out')).Path
$dist=Join-Path $parent $tag
$checks=Join-Path $Work 'checks'
$utf8=[Text.UTF8Encoding]::new($false)
$log=Get-Content -LiteralPath (Join-Path $checks 'verified.txt') -Raw
if ($log -notmatch '(?m)^PASS: RKFW' -or $log -notmatch '(?m)^([a-f0-9]{64}) (\d+) update.img\s*$'){throw 'Run verify-rkfw.py first'}
$sha=$Matches[1]; $size=[long]$Matches[2]
$archive=Join-Path $parent "$tag.7z"
foreach ($file in $archive,"$archive.sha256",(Join-Path $dist 'SHA256SUMS.txt'),(Join-Path $dist 'BUILDINFO.txt'),(Join-Path $dist 'packages.tsv'),(Join-Path $dist 'README_zh-CN.txt')) {
    if(Test-Path -LiteralPath $file){throw "Refusing to overwrite: $file"}
}
$img=Join-Path $dist 'update.img'
if ((Get-Item $img).Length -ne $size -or (Get-FileHash $img).Hash -ne $sha){throw 'Delivery image changed'}
$readme='README_zh-CN.txt'
if ($Test15 -or $Next) {
    if ($log -notmatch 'TEST15_SC8886' -or $log -notmatch 'native V2 SC8886') {throw 'Not a verified #15 image'}
    $readme='README_test15_zh-CN.txt'
}
if ($Mesa.IsPresent -ne ($log -match 'TEST16_MESA_SMB_R5')) {throw 'Mesa profile mismatch'}
if ($Mesa) {
    if ($log -notmatch '#16 .*native V2 SC8886.*Mesa 26.1.6.*Panfrost.*KIO SMB' -or
        !(Select-String -Quiet -SimpleMatch -Path (Join-Path $checks 'extracted.log') -Pattern 'PASS: ARM64 dynamic loader, Moonlight, surfaceless EGL/GLES')) {throw 'Unverified Mesa image'}
    foreach ($marker in 'PASS: system Rockchip VA-API', 'PASS: KIO SMB account', 'PASS: MT7663S R4', 'PASS: Xwayland scoped PRIME', 'PASS: VLC private VA-API', 'PASS: Chrome private VA-API', 'PASS: zstd zram', 'PASS: ARM64 swap startup', 'VLC version 3.0.24', 'PASS: Discover, Flatpak', 'PASS: wiliwili desktop launcher', 'PASS: ARM64 wiliwili desktop actions', 'PASS: KDE first-login desktop', 'PASS official extracted rootfs') {
        if (!(Select-String -Quiet -SimpleMatch -Path (Join-Path $checks 'extracted.log') -Pattern $marker)) {throw "Missing R5 acceptance check: $marker"}
    }
    $readme='README_mesa16_zh-CN.txt'
}
if ($Next.IsPresent -ne ($log -match 'TEST15_SC8886_SMB')) {throw 'SMB profile mismatch'}
if ($Next) {
    $text=[IO.File]::ReadAllText((Join-Path $PSScriptRoot $readme)).Replace('TEST15_SC8886','TEST15_SC8886_SMB')
    $text+=[IO.File]::ReadAllText((Join-Path $PSScriptRoot 'README_smb.inc'))
    [IO.File]::WriteAllText((Join-Path $dist 'README_zh-CN.txt'),$text,$utf8)
} else {
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot $readme) -Destination (Join-Path $dist 'README_zh-CN.txt')
}
$packages=@(Get-Content -LiteralPath (Join-Path $checks 'packages.tsv') | Where-Object { $_.EndsWith("`tinstalled") })
if ($packages.Count -lt 1000) {throw 'Package list incomplete'}
[IO.File]::WriteAllLines((Join-Path $dist 'packages.tsv'),[string[]](@("package`tversion`tarchitecture`tstatus")+$packages),$utf8)
$log+="`r`nInstalled Debian packages: $($packages.Count)`r`nOffline checks only. Board cold boot NOT verified.`r`n"
[IO.File]::WriteAllText((Join-Path $dist 'BUILDINFO.txt'),$log,$utf8)
$lines=@("$sha  update.img")
foreach($n in 'README_zh-CN.txt','BUILDINFO.txt','packages.tsv'){
    $lines+="$( (Get-FileHash (Join-Path $dist $n)).Hash.ToLowerInvariant() )  $n"
}
[IO.File]::WriteAllText((Join-Path $dist 'SHA256SUMS.txt'),($lines -join "`n")+"`n",$utf8)
if (@(Get-ChildItem $dist -Force).Count -ne 5){throw 'Unexpected release file'}
Push-Location $parent
try {
    & $SevenZip a -t7z -mx=5 -m0=lzma2 -md=24m -mmt=10 -ms=off -bsp0 -bd "$tag.7z" "$tag\" | Tee-Object -FilePath (Join-Path $checks '7z-create.log')
    if ($LASTEXITCODE -ne 0){throw '7-Zip creation failed'}
    & $SevenZip t -bsp0 -bd "$tag.7z" | Tee-Object -FilePath (Join-Path $checks '7z-test.log')
    if ($LASTEXITCODE -ne 0){throw '7-Zip integrity test failed'}
    $zipHash=(Get-FileHash $archive).Hash.ToLowerInvariant()
    [IO.File]::WriteAllText("$archive.sha256","$zipHash  $tag.7z`n",$utf8)
    Write-Output "$zipHash  $tag.7z"
    Write-Output "ARCHIVE_OK $((Get-Item $archive).Length) bytes"
} finally {Pop-Location}
