option casemap:none
extern readStartup:proc, toggleStartup:proc
extern __imp_RegOpenKeyExW:qword, __imp_RegOverridePredefKey:qword
extern __imp_RegCloseKey:qword, __imp_ExitProcess:qword
HKCU equ 0FFFFFFFF80000001h
.const
scratch label word
    forc ch,<Software\ExplorerPopupFixAsmTest_46B2E173>
        dw '&ch'
    endm
    dw 0
.code
; The test can only open the pre-created scratch key. Do not call the
; production toggle until HKCU is redirected for this test process.
testStart proc frame
    push rbx
    .pushreg rbx
    sub rsp,48
    .allocstack 48
    .endprolog
    mov ebx,1
    mov rcx,HKCU
    lea rdx,scratch
    xor r8d,r8d
    mov r9d,2001Fh
    lea rax,[rsp+40]
    mov [rsp+32],rax
    call __imp_RegOpenKeyExW
    test eax,eax
    jnz finish
    mov rcx,HKCU
    mov rdx,[rsp+40]
    call __imp_RegOverridePredefKey
    test eax,eax
    jnz close
    inc ebx
    call readStartup
    test eax,eax
    jnz restore
    inc ebx
    mov ecx,eax
    call toggleStartup
    test eax,eax
    jnz restore
    inc ebx
    call readStartup
    cmp eax,8
    jne restore
    inc ebx
    mov ecx,eax
    call toggleStartup
    test eax,eax
    jnz restore
    inc ebx
    call readStartup
    test eax,eax
    jnz restore
    xor ebx,ebx
restore:
    mov rcx,HKCU
    xor edx,edx
    call __imp_RegOverridePredefKey
close:
    mov rcx,[rsp+40]
    call __imp_RegCloseKey
finish:
    mov ecx,ebx
    call __imp_ExitProcess
testStart endp
end
