;; 64-bit macOS version (book original is 32-bit Linux).
;; Build:  nasm -f macho64 match.asm && clang -e _start match.o -o match
default rel
global _start

section .text

;
;  [rbp+16] is pointer to string
;  [rbp+24] is pointer to pattern
;  returns eax==0 for false, eax==1 for true
;
match:
		push rbp
		mov rbp, rsp
		sub rsp, 8		; local I (index) is [rbp-8]
		push rsi		; we use rsi, rdi and rax,
		push rdi		; but rax is changed anyway
		mov rsi, [rbp+16]	; rsi always points to the string
		mov rdi, [rbp+24]	; rdi -------------------- pattern
.again:
		cmp byte [rdi], 0	; pattern end?
		jne .not_end
		cmp byte [rsi], 0	; string end?
		jne .false		; out of range
		jmp .true
.not_end:
		cmp byte [rdi], '*'
		jne .not_star
					; now the "star cycle" begins
		mov qword [rbp-8], 0	; I := 0
.star_loop:
					; prepare the recursive call
		mov rax, rdi		; second arg of match is pattern+1
		inc rax
		push rax
		mov rax, rsi		; first arg of match is string+I
		add rax, [rbp-8]
		push rax
		call match
		add rsp, 16		; remove params from stack
		test eax, eax		; what is returned, true or false?
		jnz .true		; if 1, then match is found, return 1
		mov rax, [rbp-8]
		cmp byte [rsi+rax], 0	; may be string ended?
		je .false		; if so, no more possibilities to try
		inc qword [rbp-8]	; I := I + 1
		jmp .star_loop		; try the next possibility
.not_star:
		mov al, [rdi]		; we already know pattern isn't ended
		cmp al, '?'
		je .quest
		cmp al, [rsi]		; if the string's over, this cmp fails
		jne .false		; as well as if the chars differ
		jmp .go_on
.quest:
		cmp byte [rsi], 0	; we only need to check for string end
		jz .false
.go_on:
		inc rsi
		inc rdi
		jmp .again
.true:
		mov eax, 1
		jmp .quit
.false:
		xor eax, eax
.quit:
		pop rdi
		pop rsi
		mov rsp, rbp
		pop rbp
		ret



;
;  MAIN PROGRAM
;  macOS (LC_MAIN) calls _start like main: edi = argc, rsi = argv
;
_start:
		cmp edi, 3
		jne wrong_args
		mov rax, [rsi+8]	; argv[1]
		mov rdx, [rsi+16]	; argv[2]
		mov [string], rax
		mov [pattern], rdx

		push rdx
		push rax
		call match
		add rsp, 16
		test eax, eax
		jz print_no

		lea rsi, [m_yes]	; print yes
		mov edx, 4
		jmp print
print_no:			; print no
		lea rsi, [m_no]
		mov edx, 4
		jmp print
wrong_args:			; say wrong args
		lea rsi, [m_wrong]
		mov edx, m_wrong_len
print:
		mov edi, 1		; stdout
		mov eax, 0x2000004	; write
		syscall

quit:
		xor edi, edi		; exit code 0
		mov eax, 0x2000001	; exit
		syscall

section .bss

string		resq	1
pattern		resq	1

section .data

m_yes		db	"YES", 10
m_no		db	"NO ", 10
m_wrong		db	"wrong arguments count, must be 2", 10
m_wrong_len	equ	$-m_wrong
