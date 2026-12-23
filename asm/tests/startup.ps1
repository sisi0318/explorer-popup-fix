#requires -Version 7.0
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
Push-Location -LiteralPath $repo
try {
    . .\build.ps1 -ObjectOnly
    & "$bin\ml64.exe" /nologo /c /Fobuild\startup.obj tests\startup.asm
    if ($LASTEXITCODE) { throw '测试汇编失败' }
    & "$bin\link.exe" /nologo /nodefaultlib /entry:testStart /subsystem:console /out:build\startup-test.exe `
        build\startup.obj build\fix.obj "/libpath:$($sdk.DirectoryName)" kernel32.lib user32.lib shell32.lib advapi32.lib
    if ($LASTEXITCODE) { throw '测试链接失败' }
    $key = 'HKCU:\Software\ExplorerPopupFixAsmTest_46B2E173'
    if (Test-Path -LiteralPath $key) { throw "测试项已存在，保留原内容并停止。" }
    New-Item -Path $key | Out-Null
    try {
        & .\build\startup-test.exe
        if ($LASTEXITCODE) { throw "自启测试未通过，阶段 $LASTEXITCODE" }
        'PASS  startup off -> on -> off'
    } finally {
        [Microsoft.Win32.Registry]::CurrentUser.DeleteSubKeyTree('Software\ExplorerPopupFixAsmTest_46B2E173')
    }
} finally {
    Pop-Location
}
