default rel
global _start

section .text

nlstr   db  10, 0

strlen:     ; arg1 == address of the string
        push rbp
        mov rbp, rsp
        xor eax, eax
        mov rcx, [rbp+16]    ; arg1
.lp:    cmp byte [rax+rcx], 0
        jz .quit
        inc rax
        jmp short .lp
.quit:  pop rbp
        ret

print_str:      ; arg1 == address of the string
        push rbp
        mov rbp, rsp
        push rbx            ; will be spoiled
        push rsi
        mov rbx, [rbp+16]    ; arg1
        push rbx            ; (and in ebx as well)
        call strlen
        add rsp, 8          ; the length is now in eax
        mov edx, eax        ; edx now contains the length
        mov rsi, rbx        ; arg1; was stored in ebx
        mov edi, 1          ; stdout
        mov eax, 0x2000004          ; write
        syscall

        pop rsi
        pop rbx
        mov rsp, rbp
        pop rbp
        ret

_start:
        mov ebx, edi      ; argc
again:  push qword [esi]    ; argv[i]
        call print_str
        add rsp, 8
        lea rax, [nlstr]
        push rax
        call print_str
        add rsp, 8
        add rsi, 8
        dec ebx
        jnz again
        mov edi, 0          ; success
        mov eax, 0x2000001          ; exit
        syscall