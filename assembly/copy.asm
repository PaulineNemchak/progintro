default rel
%include "kernel.asm"

openwr_flags    equ 601h

section .bss
buffer  resb    4096
bufsize equ $-buffer

argc    resq    1
argvp   resq    1

fdsrc   resq    1
fddest  resq    1

section .data
helpmsg db  'Usage: copy <src> <dest>', 10
helplen equ $-helpmsg
err1msg db  "Couldn't open source file for reading", 10
err1len equ $-err1msg
err2msg db  "Couldn't open destination file for writing", 10
err2len equ $-err2msg

section .text
global _start
_start:
    mov [argc], rdi
    mov [argvp], rsi
    cmp dword [argc], 3
    je .args_count_ok
    lea rsi, [helpmsg]
    kernel 4, 2, rsi, helplen
    kernel 1, 1
.args_count_ok:
    ; open the source file
    mov rsi, [argvp]
    mov rdi, [rsi+8]
    kernel 5, rdi, 0 ; O_RDONLY
    cmp eax, -1
    jne .source_open_ok
    lea rsi, [err1msg]
    kernel 4, 2, rsi, err1len
    kernel 1, 2
.source_open_ok:
    mov [fdsrc], rax
    ; now open the destination
    mov rsi, [argvp]
    mov rdi, [rsi+16]
    kernel 5, rdi, openwr_flags, 0666o
    cmp eax, -1
    jne .dest_open_ok
    lea rsi, [err2msg]
    kernel 4, 2, rsi, err2len
    kernel 1, 3
.dest_open_ok:
    mov [fddest], rax

again:
    lea rsi, [buffer]
    kernel 3, [fdsrc], rsi, bufsize
    cmp rax, 0
    jle .end_of_file
    kernel 4, [fddest], rsi, rax
    jmp again

.end_of_file:
    kernel 6, [fdsrc]
    kernel 6, [fddest]
    kernel 1, 0