#requires -Version 7.0
param([switch]$Msvc, [switch]$ObjectOnly)
$ErrorActionPreference = 'Stop'
$vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
$vs = & $vswhere -latest -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
if (!$vs) { throw '需要 Visual Studio 的 x64 C++ 生成工具。' }
$version = (Get-Content -LiteralPath "$vs\VC\Auxiliary\Build\Microsoft.VCToolsVersion.default.txt" -Raw).Trim()
$bin = "$vs\VC\Tools\MSVC\$version\bin\Hostx64\x64"
$kits = Get-ItemPropertyValue 'HKLM:\SOFTWARE\Microsoft\Windows Kits\Installed Roots' -Name KitsRoot10
$sdk = Get-ChildItem -Path "$kits\Lib\*\um\x64\user32.lib" |
    Sort-Object { [version]$_.Directory.Parent.Parent.Name } -Descending | Select-Object -First 1
if (!$sdk) { throw '需要 Windows SDK 的 x64 导入库。' }

Push-Location -LiteralPath $PSScriptRoot
try {
    New-Item -ItemType Directory -Path build -Force | Out-Null
    & "$bin\ml64.exe" /nologo /c /Fobuild\fix.obj fix.asm
    if ($LASTEXITCODE) { throw '汇编失败' }
    if ($ObjectOnly) { return }
    $options = @(
        '/nologo', '/machine:x64', '/subsystem:windows', '/entry:Start', '/nodefaultlib',
        '/incremental:no', '/opt:ref,icf', '/dynamicbase', '/highentropyva', '/nxcompat', '/fixed:no',
        '/merge:.pdata=.rdata', '/out:explorer-popup-fix-asm.exe', 'build\fix.obj',
        "/libpath:$($sdk.DirectoryName)", 'kernel32.lib', 'user32.lib', 'shell32.lib', 'advapi32.lib'
    )
    if ($Msvc) {
        & "$bin\link.exe" @options
    } else {
        & as.exe --32 -o build\dos.obj dos.s
        if ($LASTEXITCODE) { throw 'DOS stub 汇编失败' }
        & objcopy.exe -O binary -j .text build\dos.obj build\dos.exe
        if ($LASTEXITCODE) { throw 'DOS stub 导出失败' }
        $link = Get-Command lld-link.exe -ErrorAction SilentlyContinue
        if ($link) {
            & $link.Source @options /stub:build\dos.exe
        } else {
            $lld = Join-Path (rustc --print sysroot) 'lib\rustlib\x86_64-pc-windows-msvc\bin\rust-lld.exe'
            & $lld -flavor link @options /stub:build\dos.exe
        }
    }
    if ($LASTEXITCODE) { throw '链接失败' }
    Get-Item -LiteralPath .\explorer-popup-fix-asm.exe | Select-Object FullName, Length
} finally {
    Pop-Location
}
