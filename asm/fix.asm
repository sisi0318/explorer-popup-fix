option casemap:none

; x64 Win32. No CRT. All calls use the SDK import libraries.
imports macro names:vararg
    for api,<names>
        extern __imp_&api:qword
    endm
endm
extern __ImageBase:byte
imports GetModuleFileNameW,SetProcessDpiAwarenessContext
imports RegGetValueW,RegSetKeyValueW,RegDeleteKeyValueW,Shell_NotifyIconW
imports FindWindowExW,CreateWindowExW,RegisterClassW,RegisterWindowMessageW
imports PostMessageW,PostQuitMessage,GetMessageW,DispatchMessageW,DefWindowProcW
imports DestroyWindow,SetWinEventHook,UnhookWinEvent,SetTimer,KillTimer
imports CreateIcon,DestroyIcon,MessageBoxW,CreatePopupMenu,AppendMenuW
imports TrackPopupMenu,DestroyMenu,SetForegroundWindow,GetCursorPos
imports GetWindowThreadProcessId,GetWindow,EnumChildWindows,GetClassNameW
imports GetGUIThreadInfo,IsWindowVisible,IsIconic,GetWindowRect,WindowFromPoint,ShowWindowAsync

save macro reg
    push reg
    .pushreg reg
endm
reserve macro amount
    sub rsp,amount
    .allocstack amount
    .endprolog
endm
wide macro id,chars
    id label word
    forc ch,<chars>
        dw '&ch'
    endm
    dw 0
endm

WM_TRAY       equ 8001h
WM_SCAN       equ 8002h
WM_TIMER      equ 113h
WM_CLOSE      equ 10h
RESTORE_EVENT equ 17h
ICON_DELETE   equ 2
HKCU          equ 0FFFFFFFF80000001h
CMD_SCAN      equ 1
CMD_EXIT      equ 2
CMD_STARTUP   equ 3

.const
wide trayClass,ExplorerPopupFix.Tray
wide taskbarMsg,TaskbarCreated
wide rootClass,CabinetWClass
wide viewClass,SHELLDLL_DefView
wide inputClass,InputSiteWindowClass
wide popupClass,Microsoft.UI.Content.PopupWindowSiteBridge
wide runKey,Software\Microsoft\Windows\CurrentVersion\Run
wide runName,ExplorerPopupFix
uiTitle dw 08D44h,06E90h,07BA1h,07406h,05668h,05F39h,07A97h,04FEEh,0590Dh,0   ; 资源管理器弹窗修复
uiTray dw 08D44h,06E90h,07BA1h,07406h,05668h,05F39h,07A97h,04FEEh,0590Dh,' ','(','A','S','M',')',' ',0B7h,' ',070B9h,051FBh,067E5h,0770Bh,083DCh,05355h,0   ; 资源管理器弹窗修复 (ASM) · 点击查看菜单
TIP_WORDS equ ($ - uiTray) / 2
uiScan dw 068C0h,067E5h,053EFh,089C1h,07A97h,053E3h,0   ; 检查可见窗口
uiBoot dw 05F00h,0673Ah,081EAh,0542Fh,0   ; 开机自启
uiExit dw 09000h,051FAh,05F39h,07A97h,04FEEh,0590Dh,0   ; 退出弹窗修复
errWindow dw 065E0h,06CD5h,0521Bh,05EFAh,06258h,076D8h,07A97h,053E3h,03002h,0   ; 无法创建托盘窗口。
errHook dw 065E0h,06CD5h,076D1h,0542Ch,07A97h,053E3h,08FD8h,0539Fh,04E8Bh,04EF6h,03002h,0   ; 无法监听窗口还原事件。
errTray dw 065E0h,06CD5h,06DFBh,052A0h,06258h,076D8h,056FEh,06807h,03002h,0   ; 无法添加托盘图标。
errStartup dw 065E0h,06CD5h,066F4h,06539h,081EAh,0542Fh,0FF0Ch,08BF7h,068C0h,067E5h,08DEFh,05F84h,0548Ch,0542Fh,052A8h,09879h,06743h,09650h,03002h,0   ; 无法更改自启，请检查路径和启动项权限。
iconAnd db 0FFh,0FFh,80h,1,24 dup(0),80h,1,0FFh,0FFh
iconXor db 0,0,0,0,3Fh,0FCh,43h,0FEh,0,0,7Fh,0FEh,7Fh,0E6h,7Fh,0CEh
        db 7Fh,9Eh,73h,3Eh,78h,7Eh,7Ch,0FEh,7Fh,0FEh,3Fh,0FCh,0,0,0,0

.data?
; Persistent Win32 structures are zero-initialized by the loader.
wc          db 72 dup(?)
instance    equ qword ptr [wc+24]
nid         db 976 dup(?)
tray        equ qword ptr [nid+8]
hIcon       equ qword ptr [nid+32]
msgBuf      db 48 dup(?)
taskbarID   dd ?
bootBytes   dd ?
bootCmd     dw 261 dup(?)
savedCmd    dw 261 dup(?)

.code
Start proc frame
    save rbx
    reserve 96
    mov rcx,-4
    call __imp_SetProcessDpiAwarenessContext
    xor ecx,ecx
    xor edx,edx
    lea r8,trayClass
    xor r9d,r9d
    call __imp_FindWindowExW
    test rax,rax
    jz first
    mov rcx,rax
    mov edx,WM_SCAN
    call post
    jmp finished
first:
    lea rax,__ImageBase
    mov instance,rax
    lea rcx,taskbarMsg
    call __imp_RegisterWindowMessageW
    mov taskbarID,eax
    lea rax,WndProc
    mov qword ptr [wc+8],rax
    lea rax,trayClass
    mov qword ptr [wc+64],rax
    lea rcx,wc
    call __imp_RegisterClassW

    xorps xmm0,xmm0
    movaps [rsp+32],xmm0
    movaps [rsp+48],xmm0
    movaps [rsp+64],xmm0
    movaps [rsp+80],xmm0
    mov rax,instance
    mov [rsp+80],rax
    mov ecx,80h                   ; WS_EX_TOOLWINDOW
    lea rdx,trayClass
    lea r8,uiTitle
    mov r9d,80000000h             ; WS_POPUP
    call __imp_CreateWindowExW
    lea rdx,errWindow
    test rax,rax
    jz failed
    mov tray,rax
    mov ecx,RESTORE_EVENT
    mov edx,ecx
    xor r8d,r8d
    lea r9,OnRestore
    xorps xmm0,xmm0
    movaps [rsp+32],xmm0
    mov dword ptr [rsp+48],2      ; OUTOFCONTEXT | SKIPOWNPROCESS
    call __imp_SetWinEventHook
    lea rdx,errHook
    test rax,rax
    jz failed
    mov rbx,rax
    call addIcon
    test eax,eax
    jnz installed
    mov rcx,rbx
    call __imp_UnhookWinEvent
    lea rdx,errTray
failed:
    xor ecx,ecx
    call report
    mov eax,1
    jmp returnCode
installed:
    call scan
pump:
    lea rcx,msgBuf
    xor edx,edx
    xor r8d,r8d
    xor r9d,r9d
    call __imp_GetMessageW
    test eax,eax
    jle cleanup
    lea rcx,msgBuf
    call __imp_DispatchMessageW
    jmp pump
cleanup:
    mov rcx,rbx
    call __imp_UnhookWinEvent
    mov ecx,ICON_DELETE
    lea rdx,nid
    call __imp_Shell_NotifyIconW
    mov rcx,tray
    call __imp_DestroyWindow
finished:
    xor eax,eax
returnCode:
    add rsp,96
    pop rbx
    ret
Start endp

report proc
    lea r8,uiTitle
    mov r9d,10h
    jmp __imp_MessageBoxW
report endp

post proc
    xor r8d,r8d
    xor r9d,r9d
    jmp __imp_PostMessageW
post endp

addIcon proc frame
    save rsi
    save rdi
    save rbx
    reserve 64
    mov dword ptr [nid],976
    mov dword ptr [nid+16],1
    mov dword ptr [nid+20],7
    mov dword ptr [nid+24],WM_TRAY
    lea rsi,uiTray
    lea rdi,[nid+40]
    mov ecx,TIP_WORDS
    rep movsw
    mov rcx,instance
    mov edx,16
    mov r8d,edx
    mov r9d,1
    mov [rsp+32],r9
    lea rax,iconAnd
    mov [rsp+40],rax
    lea rax,iconXor
    mov [rsp+48],rax
    call __imp_CreateIcon
    mov hIcon,rax
    xor ecx,ecx
    lea rdx,nid
    call __imp_Shell_NotifyIconW
    mov ebx,eax
    mov rcx,hIcon
    call __imp_DestroyIcon
    mov eax,ebx
    add rsp,64
    pop rbx
    pop rdi
    pop rsi
    ret
addIcon endp

WndProc proc frame
    save rbx
    reserve 32
    cmp edx,WM_TIMER
    je timer
    cmp edx,WM_TRAY
    je click
    cmp edx,WM_SCAN
    je manual
    cmp edx,WM_CLOSE
    je quit
    cmp edx,taskbarID
    je taskbar
    call __imp_DefWindowProcW
    jmp result
timer:
    mov rbx,r8
    mov rdx,r8
    call __imp_KillTimer
    mov rcx,rbx
    call repair
    jmp handled
click:
    cmp r9d,202h
    je openMenu
    cmp r9d,205h
    jne handled
openMenu:
    call showMenu
    jmp handled
manual:
    call scan
    jmp handled
taskbar:
    call addIcon
    jmp handled
quit:
    xor ecx,ecx
    call __imp_PostQuitMessage
handled:
    xor eax,eax
result:
    add rsp,32
    pop rbx
    ret
WndProc endp

OnRestore proc frame
    save rbx
    reserve 32
    mov rbx,r8
    mov rcx,r8
    lea rdx,rootClass
    call classIs
    test al,al
    jz done
    ; MINIMIZEEND precedes the restored view. Each HWND gets its own one-shot timer.
    mov rcx,tray
    mov rdx,rbx
    mov r8d,250
    xor r9d,r9d
    call __imp_SetTimer
done:
    add rsp,32
    pop rbx
    ret
OnRestore endp

classIs proc frame
    save rsi
    save rdi
    reserve 88
    mov rsi,rdx
    lea rdi,[rsp+32]
    mov rdx,rdi
    mov r8d,24
    call __imp_GetClassNameW
    test eax,eax
    jz done
    lea ecx,[rax+1]              ; compare the terminating zero as well
    repe cmpsw
    sete al
done:
    add rsp,88
    pop rdi
    pop rsi
    ret
classIs endp

scan proc frame
    save rbx
    reserve 32
    xor ebx,ebx
again:
    xor ecx,ecx
    mov rdx,rbx
    lea r8,rootClass
    xor r9d,r9d
    call __imp_FindWindowExW
    test rax,rax
    jz done
    mov rbx,rax
    mov rcx,rax
    call repair
    jmp again
done:
    add rsp,32
    pop rbx
    ret
scan endp

; rbx = Explorer root, rsi = candidate popup, edi = window thread.
; The GUITHREADINFO buffer at rsp+32 is reused for both RECTs.
repair proc frame
    save rbx
    save rsi
    save rdi
    reserve 112
    mov rbx,rcx
    call __imp_IsIconic
    test eax,eax
    jnz done
    mov rcx,rbx
    call __imp_IsWindowVisible
    test eax,eax
    jz done
    mov rcx,rbx
    xor edx,edx
    call __imp_GetWindowThreadProcessId
    mov edi,eax
    xor esi,esi
again:
    xor ecx,ecx
    mov rdx,rsi
    lea r8,popupClass
    xor r9d,r9d
    call __imp_FindWindowExW
    test rax,rax
    jz done
    mov rsi,rax
    mov rcx,rax
    call __imp_IsWindowVisible
    test eax,eax
    jz again
    mov rcx,rsi
    mov edx,4
    call __imp_GetWindow
    cmp rax,rbx
    jne again
    mov rcx,rsi
    xor edx,edx
    call __imp_GetWindowThreadProcessId
    cmp eax,edi
    jne again

    mov dword ptr [rsp+32],72
    mov ecx,edi
    lea rdx,[rsp+32]
    call __imp_GetGUIThreadInfo
    test eax,eax
    jz done
    mov rcx,[rsp+48]
    lea rdx,inputClass
    call classIs
    test al,al
    jnz done

    mov rcx,rbx
    lea rdx,findView
    lea r8,[rsp+32]
    xorps xmm0,xmm0
    movaps [r8],xmm0
    call __imp_EnumChildWindows
    mov rcx,rsi
    lea rdx,[rsp+48]
    call __imp_GetWindowRect
    test eax,eax
    jz again
    lea rcx,[rsp+32]
    call overlapHit
    cmp rax,rsi
    jne again
    mov rcx,rsi
    xor edx,edx
    call __imp_ShowWindowAsync
done:
    add rsp,112
    pop rdi
    pop rsi
    pop rbx
    ret
repair endp

findView proc frame
    save rbx
    save rsi
    reserve 40
    mov rbx,rcx
    mov rsi,rdx
    call __imp_IsWindowVisible
    test eax,eax
    jz skip
    mov rcx,rbx
    lea rdx,viewClass
    call classIs
    test al,al
    jz skip
    mov rcx,rbx
    mov rdx,rsi
    call __imp_GetWindowRect
    test eax,eax
    setz al
    movzx eax,al
    jmp done
skip:
    mov eax,1
done:
    add rsp,40
    pop rsi
    pop rbx
    ret
findView endp

; Signed pixel coordinates can be negative on a secondary monitor.
; Round toward zero, as i32::midpoint does for a negative odd sum.
midpoint macro dst,other
    add dst,other
    mov r11d,dst
    shr r11d,31
    add dst,r11d
    sar dst,1
endm

; RCX points to {view, popup}. Only a popup starting above the list and
; crossing its horizontal midpoint can block the address suggestions area.
overlapHit proc
    mov r8d,[rcx+4]
    cmp [rcx+20],r8d
    jge miss
    mov r9d,[rcx+12]
    cmp r9d,[rcx+28]
    cmovg r9d,[rcx+28]
    cmp r9d,r8d
    jle miss
    mov eax,[rcx]
    mov edx,[rcx+8]
    mov r10d,eax
    midpoint r10d,edx
    cmp eax,[rcx+16]
    cmovl eax,[rcx+16]
    cmp edx,[rcx+24]
    cmovg edx,[rcx+24]
    cmp eax,r10d
    jge miss
    cmp edx,r10d
    jle miss
    midpoint eax,edx
    midpoint r8d,r9d
    shl r8,32
    or rax,r8
    mov rcx,rax
    jmp __imp_WindowFromPoint
miss:
    xor eax,eax
    ret
overlapHit endp

; RegGetValueW and RegSetKeyValueW use byte counts including NUL.
; The 260-character Run command includes both quotes.
readStartup proc frame
    save rdi
    save rsi
    reserve 72
    xor ecx,ecx
    mov bootBytes,ecx
    lea rdi,bootCmd
    lea rdx,[rdi+2]
    mov r8d,259
    call __imp_GetModuleFileNameW
    or eax,eax
    jz offState
    cmp eax,259
    jae offState
    mov word ptr [rdi],34
    mov dword ptr [rdi+rax*2+2],34
    lea eax,[rax*2+6]
    mov bootBytes,eax
    lea rsi,savedCmd
    mov rcx,HKCU
    lea rdx,runKey
    lea r8,runName
    mov r9d,2                    ; RRF_RT_REG_SZ
    xor eax,eax
    mov [rsp+32],rax
    mov [rsp+40],rsi
    mov dword ptr [rsp+56],522
    lea rax,[rsp+56]
    mov [rsp+48],rax
    call __imp_RegGetValueW
    test eax,eax
    jnz offState
    mov ecx,bootBytes
    cmp ecx,[rsp+56]
    jne offState
    repe cmpsb
    jne offState
    mov eax,8                    ; MF_CHECKED
    jmp done
offState:
    xor eax,eax
done:
    add rsp,72
    pop rsi
    pop rdi
    ret
readStartup endp

showMenu proc frame
    save rbx
    save rsi
    save rdi
    reserve 64
    call readStartup
    mov esi,eax
    call __imp_CreatePopupMenu
    mov rbx,rax
    mov rcx,rbx
    xor edx,edx
    mov r8d,CMD_SCAN
    lea r9,uiScan
    call __imp_AppendMenuW
    mov rcx,rbx
    mov edx,esi
    mov r8d,CMD_STARTUP
    lea r9,uiBoot
    call __imp_AppendMenuW
    mov rcx,rbx
    mov edx,800h
    xor r8d,r8d
    xor r9d,r9d
    call __imp_AppendMenuW
    mov rcx,rbx
    xor edx,edx
    mov r8d,CMD_EXIT
    lea r9,uiExit
    call __imp_AppendMenuW
    lea rcx,[rsp+56]
    call __imp_GetCursorPos
    mov rcx,tray
    call __imp_SetForegroundWindow
    mov rcx,rbx
    mov edx,122h
    mov r8d,[rsp+56]
    mov r9d,[rsp+60]
    xor eax,eax
    mov [rsp+32],rax
    mov [rsp+48],rax
    mov rax,tray
    mov [rsp+40],rax
    call __imp_TrackPopupMenu
    mov edi,eax
    mov rcx,rbx
    call __imp_DestroyMenu
    mov rcx,tray
    xor edx,edx
    call post
    cmp edi,CMD_SCAN
    je manual
    cmp edi,CMD_EXIT
    je quit
    cmp edi,CMD_STARTUP
    jne done
    mov ecx,esi
    call toggleStartup
    test eax,eax
    jz done
    mov rcx,tray
    lea rdx,errStartup
    call report
    jmp done
manual:
    mov rcx,tray
    mov edx,WM_SCAN
    call post
    jmp done
quit:
    xor ecx,ecx
    call __imp_PostQuitMessage
done:
    add rsp,64
    pop rdi
    pop rsi
    pop rbx
    ret
showMenu endp

; ECX is the menu check state returned by readStartup. Never write on launch.
toggleStartup proc frame
    reserve 56
    test ecx,ecx
    mov rcx,HKCU
    lea rdx,runKey
    lea r8,runName
    jnz disable
    mov eax,bootBytes
    test eax,eax
    jz invalid
    mov [rsp+40],eax
    lea rax,bootCmd
    mov [rsp+32],rax
    mov r9d,1
    call __imp_RegSetKeyValueW
    jmp done
invalid:
    mov eax,206                  ; ERROR_FILENAME_EXCED_RANGE
    jmp done
disable:
    call __imp_RegDeleteKeyValueW
done:
    add rsp,56
    ret
toggleStartup endp
end
