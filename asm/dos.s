# The linker's /stub accepts a real-mode DOS program. Keep the complete
# DOS header and report the platform requirement on non-Windows DOS.
.section .text
.code16
hdr:
    .ascii "MZ"
    .word file_end-hdr, 1, 0, 4, 16, 16, 1, 256, 0, 0, 0, 64, 0
    .org 64
start:
    pushw %cs
    popw %ds
    movw $(message-start), %dx
    movb $9, %ah
    int $0x21
    movw $0x4c01, %ax
    int $0x21
message:
    .ascii "Win64\r\n$"
    .org 88
file_end:
