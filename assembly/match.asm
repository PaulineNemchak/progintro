;; 64-bit macOS version (book original is 32-bit Linux).
;; Build:  nasm -f macho64 match.asm && clang -e _start match.o -o match
;;
;;=============================================================================
;;  DIFFERENCES FROM match_32.asm  (search for "DIFF" to find each spot)
;;=============================================================================
;;  The algorithm is exactly the same. Everything that changed comes from
;;  three facts:
;;    A. 64-bit CPU mode: registers and addresses are 8 bytes, not 4.
;;    B. macOS, not Linux: different system calls and a different way the
;;       program receives argc/argv.
;;    C. macOS 64-bit programs must be position-independent (they can be
;;       loaded at any address), so absolute addresses of labels can't be
;;       baked into instructions.
;;
;;  DIFF 1 (C)  "default rel" (new line below).
;;      Makes every [label] memory access RIP-relative: the address is
;;      computed as "this instruction's address + distance to label".
;;      That works wherever the program is loaded. Without it the macOS
;;      linker rejects [string], [pattern] etc.
;;
;;  DIFF 2 (A)  Register names: eax->rax, esi->rsi, edi->rdi, ebp->rbp,
;;      esp->rsp.  The "r" registers are the 64-bit versions; the "e"
;;      names still exist and mean the LOWER 32 bits of the same register:
;;          rax = [ upper 32 bits | eax ]      eax = [ .. | ax ],  ax = [ah|al]
;;      Pointers are 64-bit now, so anything holding an address must use
;;      the r-name. (64-bit mode also adds new registers r8..r15; not used.)
;;
;;  DIFF 3 (A)  push/pop/call/ret move rsp by 8 instead of 4.
;;      You cannot "push eax" in 64-bit mode at all; only 64-bit pushes.
;;      So every stack offset doubles:
;;          32-bit          64-bit
;;          [ebp+12] pattern [rbp+24]
;;          [ebp+8]  string  [rbp+16]
;;          [ebp+4]  ret.addr[rbp+8]
;;          [ebp]    old ebp [rbp]
;;          [ebp-4]  I       [rbp-8]
;;      and removing two arguments is "add rsp, 16" instead of "add esp, 8".
;;
;;  DIFF 4 (A)  Local variable I is a qword (8 bytes) instead of a dword.
;;      It is added to a 64-bit pointer ("add rax, [rbp-8]"), and the
;;      operand sizes of add must match, so I has to be 8 bytes too.
;;      In .bss, "resq" (reserve quadword) replaces "resd" for the same
;;      reason: string/pattern hold 8-byte pointers.
;;
;;  DIFF 5 (A)  Some instructions intentionally still use 32-bit names:
;;      "test eax, eax", "mov eax, 1", "xor eax, eax", "mov edx, 4",
;;      "mov edi, 1". Rule of 64-bit mode: writing a 32-bit register
;;      ZEROES the upper 32 bits of the full register. So "mov eax, 1"
;;      makes rax = 1, "xor eax, eax" makes rax = 0. The 32-bit forms are
;;      shorter to encode, and they are fine for small numbers (not for
;;      pointers). Writing al/ax does NOT clear the upper bits.
;;
;;  DIFF 6 (B)  How _start gets argc/argv.
;;      Linux: the kernel jumps to _start with the stack holding
;;          [esp]=argc, [esp+4]=argv[0], [esp+8]=argv[1], ...
;;          so the 32-bit version uses pop to read them.
;;      macOS (linked with clang -e _start): _start is CALLED like C's main,
;;          following the 64-bit calling convention:
;;          edi = argc, rsi = address of the argv array.
;;          The stack top holds a return address, not argc, so no pops.
;;          argv is an array of 8-byte pointers: argv[1] is at [rsi+8],
;;          argv[2] at [rsi+16].
;;
;;  DIFF 7 (B)  System calls.
;;                    32-bit Linux             64-bit macOS
;;      instruction   int 80h                  syscall
;;      number in     eax                      eax/rax
;;      write         4                        0x2000004
;;      exit          1                        0x2000001
;;      arg 1         ebx  (fd / exit code)    rdi
;;      arg 2         ecx  (buffer address)    rsi
;;      arg 3         edx  (length)            rdx
;;      0x2000000 means "BSD (Unix) system call class" on macOS; 4 and 1
;;      are the same Unix numbers as on Linux i386. Note: syscall itself
;;      destroys rcx and r11.
;;
;;  DIFF 8 (C)  "lea rsi, [m_yes]" instead of "mov ecx, m_yes".
;;      "mov ecx, m_yes" puts the label's absolute address into the
;;      instruction - not allowed in position-independent code.
;;      lea = "load effective address": it computes the address in [ ]
;;      (RIP-relative thanks to default rel) and stores the address itself,
;;      without reading memory.
;;
;;  DIFF 9 (style, not required)
;;      - The three printing blocks share one "print:" tail (each branch only
;;        sets rsi/edx, then jumps there) instead of repeating 4 lines 3 times.
;;        After print, code just falls through into quit - no "jmp quit".
;;      - "jne near .false" became "jne .false": modern NASM picks the short
;;        or near jump size by itself; "near" was only needed in old NASM.
;;      - In the star loop, "add eax, [ebp-4]" became "mov rax, [rbp-8]".
;;        Both give rax = I there (rax was 0 after the test), mov is clearer.
;;
;;  Things that did NOT change: the algorithm, labels, flags and how
;;  cmp/test/je/jne/jz/jnz/inc/xor work, byte compares ([rdi], al),
;;  and the .data section.
;;  (Note: match keeps the book's own convention - args on the stack - not
;;  the standard 64-bit one (args in rdi, rsi). That's fine because only
;;  our own code calls match.)
;;=============================================================================

default rel		; DIFF 1: RIP-relative addressing (needed on macOS)
global _start

section .text

;
;  [rbp+16] is pointer to string	; DIFF 3: was [ebp+8]  (8-byte slots)
;  [rbp+24] is pointer to pattern	; DIFF 3: was [ebp+12]
;  returns eax==0 for false, eax==1 for true
;
match:
		push rbp		; DIFF 2: rbp/rsp instead of ebp/esp
		mov rbp, rsp
		sub rsp, 8		; local I (index) is [rbp-8]
					; DIFF 4: 8 bytes, was "sub esp, 4"/[ebp-4]
		push rsi		; we use rsi, rdi and rax,
		push rdi		; but rax is changed anyway
		mov rsi, [rbp+16]	; rsi always points to the string
		mov rdi, [rbp+24]	; rdi -------------------- pattern
					; DIFF 3: offsets 16/24, were 8/12
.again:
		cmp byte [rdi], 0	; pattern end?
		jne .not_end
		cmp byte [rsi], 0	; string end?
		jne .false		; out of range
					; DIFF 9: no "near" needed
		jmp .true
.not_end:
		cmp byte [rdi], '*'
		jne .not_star
					; now the "star cycle" begins
		mov qword [rbp-8], 0	; I := 0   DIFF 4: qword, was dword
.star_loop:
					; prepare the recursive call
		mov rax, rdi		; second arg of match is pattern+1
		inc rax
		push rax		; DIFF 3: pushes 8 bytes
		mov rax, rsi		; first arg of match is string+I
		add rax, [rbp-8]
		push rax
		call match
		add rsp, 16		; remove params from stack
					; DIFF 3: 2 args * 8 bytes, was 8
		test eax, eax		; what is returned, true or false?
					; DIFF 5: eax is enough, result is 0/1
		jnz .true		; if 1, then match is found, return 1
		mov rax, [rbp-8]	; DIFF 9: was "add eax, [ebp-4]"
		cmp byte [rsi+rax], 0	; may be string ended?
		je .false		; if so, no more possibilities to try
		inc qword [rbp-8]	; I := I + 1   DIFF 4: qword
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
		mov eax, 1		; DIFF 5: also sets upper half of rax to 0
		jmp .quit
.false:
		xor eax, eax		; DIFF 5: rax = 0 too
.quit:
		pop rdi
		pop rsi
		mov rsp, rbp
		pop rbp
		ret



;
;  MAIN PROGRAM
;  macOS (LC_MAIN) calls _start like main: edi = argc, rsi = argv
;  DIFF 6: Linux puts argc/argv on the stack instead, read with pop
;
_start:
		cmp edi, 3		; DIFF 6: argc in edi, was "pop eax"
		jne wrong_args
		mov rax, [rsi+8]	; argv[1]   DIFF 6: was "pop esi" x2
		mov rdx, [rsi+16]	; argv[2]   DIFF 6: was "pop edi"
		mov [string], rax	; DIFF 1: RIP-relative store
		mov [pattern], rdx

		push rdx
		push rax
		call match
		add rsp, 16		; DIFF 3: was "add esp, 8"
		test eax, eax
		jz print_no

		lea rsi, [m_yes]	; print yes
					; DIFF 8: lea, was "mov ecx, m_yes"
					; DIFF 7: buffer in rsi, was ecx
		mov edx, 4		; length in rdx (same reg as Linux)
		jmp print		; DIFF 9: shared print code
print_no:			; print no
		lea rsi, [m_no]
		mov edx, 4
		jmp print
wrong_args:			; say wrong args
		lea rsi, [m_wrong]
		mov edx, m_wrong_len	; a constant (equ), not an address -
					; so plain mov is fine here
print:
		mov edi, 1		; stdout   DIFF 7: fd in rdi, was ebx
		mov eax, 0x2000004	; write    DIFF 7: was 4
		syscall			; DIFF 7: was "int 80h"
					; DIFF 9: falls through, no "jmp quit"
quit:
		xor edi, edi		; exit code 0   DIFF 7: rdi, was ebx
		mov eax, 0x2000001	; exit          DIFF 7: was 1
		syscall

section .bss

string		resq	1	; DIFF 4: 8-byte pointer, was resd
pattern		resq	1

section .data			; unchanged

m_yes		db	"YES", 10
m_no		db	"NO ", 10
m_wrong		db	"wrong arguments count, must be 2", 10
m_wrong_len	equ	$-m_wrong
