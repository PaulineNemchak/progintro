default rel
global _start

section .data
msg db  "Hello world", 10
msg_len equ $-msg

section .text
_start: mov     eax, 0x2000004  ; write
        mov     edi, 1  ; stdout
        lea     rsi, [msg]
        mov     edx, msg_len
        syscall

        mov     eax, 0x2000001  ; exit
        mov     edi, 0  ; success code
        syscall