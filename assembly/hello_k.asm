default rel
%include "kernel.asm"

section .data
msg db  "Hello world", 10
msg_len equ $-msg

section .text
global _start
_start: lea rsi, [msg]
        kernel 4, 1, rsi, msg_len
        kernel 1, 0