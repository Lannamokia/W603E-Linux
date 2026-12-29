# Run after build-rootfs.sh from an elevated WSL Debian root shell has completed.
# Only produces files; no device access. Use a new ASCII work path for each build.
param([Parameter(Mandatory=$true)][string]$Work,
      [switch]$Test15,
      [switch]$Mesa,
      [string]$Bin='C:\temp\rkdev337\RKDevTool_v3.37_for_window\bin')
$ErrorActionPreference='Stop'
$workDir=(Resolve-Path -LiteralPath $Work).Path
if ($workDir -notmatch '^[A-Za-z]:\\[A-Za-z0-9_\\-]+$') {throw 'Use an ASCII path without spaces.'}
$pack=Join-Path $workDir 'pack'
$checks=Join-Path $workDir 'checks'
$afp=Join-Path $Bin 'AFPTool.exe'
$maker=Join-Path $Bin 'RKImageMaker.exe'
foreach ($n in 'update.raw.img','update.img') {
    if(Test-Path -LiteralPath (Join-Path $pack $n)){throw "Refusing to overwrite $n"}
}
function Run-Checked([string]$Tool,[string[]]$Params,[string]$Log) {
    & $Tool @Params 2>&1 | Tee-Object -FilePath (Join-Path $checks $Log)
    if ($LASTEXITCODE -ne 0) {throw "$Tool returned $LASTEXITCODE"}
}
Push-Location $pack
try {
    foreach ($n in 'package-file','parameter.txt','MiniLoaderAll.bin','uboot.img','misc.img','resource.img','boot.img','rootfs.img') {
        if ((Get-Item -LiteralPath $n).Length -lt 1) {throw "Empty: $n"}
    }
    if ((Get-FileHash rootfs.img).Hash -ne (Get-Content (Join-Path $checks 'rootfs.sha256') -Raw).Trim()){throw 'rootfs mismatch'}
    if ($Test15 -and $Mesa) {throw 'Conflicting boot profiles'}
    if ($Test15 -or $Mesa) {
        $manifest=if ($Mesa) {'mesa16.sha256'} else {'test15.sha256'}
        $pins=Get-Content -LiteralPath (Join-Path $PSScriptRoot $manifest)
        if ($pins.Count -ne 2) { throw 'Invalid boot manifest' }
        foreach ($name in 'boot.img','resource.img') {
            if ($pins -notcontains "$((Get-FileHash $name).Hash)  $name") {throw "Boot manifest mismatch: $name"}
        }
    } elseif ((Get-FileHash boot.img).Hash -ne 'c4e12cca908e4977388dc4d45b89167c47daab784cd139d96f56ccc370735f10'){throw 'boot mismatch'}
    foreach ($entry in @(@('uboot.img',8MB),@('misc.img',4MB),@('resource.img',16MB),@('boot.img',128MB))) {
        if ((Get-Item -LiteralPath $entry[0]).Length -gt $entry[1]) {throw "Partition overflow: $($entry[0])"}
    }
    Run-Checked $afp @('-pack','./','update.raw.img') 'afp-pack.log'
    if ((Get-Item update.raw.img).Length -le (Get-Item rootfs.img).Length) {throw 'Truncated RKAF'}
    Run-Checked $maker @('-RK3568','MiniLoaderAll.bin','update.raw.img','update.img','-os_type:androidos') 'maker-pack.log'
    if ((Get-Item update.img).Length -ne ((Get-Item update.raw.img).Length + (Get-Item MiniLoaderAll.bin).Length + 134)) {throw 'Incorrect RKFW length'}
    Write-Output 'RKFW_PACK_OK'
} finally {Pop-Location}
