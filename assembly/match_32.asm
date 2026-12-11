;=============================================================================
;  match_32.asm -- wildcard matching: is argv[1] matched by pattern argv[2]?
;                  '?' = any one char, '*' = any sequence (even empty)
;  Platform: 32-bit Linux (i386), NASM syntax, raw syscalls via int 80h
;  Build:    nasm -f elf match_32.asm && ld -m elf_i386 match_32.o -o match_32
;  Run:      ./match_32 'abcde' 'a*d?'      -> YES
;=============================================================================
;
;  REGISTERS (all 32-bit; e = "extended")
;  ---------------------------------------------------------------------------
;  eax  accumulator. Here: return value of match (0/1), scratch for building
;       call arguments, syscall number before int 80h (1 = exit, 4 = write).
;       al = low 8 bits of eax, used to hold one pattern character.
;  ebx  1st syscall argument (fd = 1 for stdout in write, exit code in exit)
;  ecx  2nd syscall argument (address of the buffer for write)
;  edx  3rd syscall argument (byte count for write)
;  esi  "source index". Here: current position in the STRING
;  edi  "destination index". Here: current position in the PATTERN
;  ebp  "base pointer". Fixed reference point of the current stack frame
;       so parameters/locals have constant offsets: [ebp+8], [ebp-4] ...
;  esp  "stack pointer". Top of stack; changed by push/pop/call/ret/sub/add
;  eip  instruction pointer (implicit; changed by jmp/jcc/call/ret)
;
;  Callee-saved convention used in match: esi, edi, ebp are preserved
;  (pushed at entry, popped at exit); eax is the result so it is clobbered.
;
;  STACK FRAME OF match (stack grows down, toward lower addresses)
;  ---------------------------------------------------------------------------
;       [ebp+12]  pattern pointer   (2nd arg, pushed first by caller)
;       [ebp+8]   string pointer    (1st arg, pushed last by caller)
;       [ebp+4]   return address    (pushed by call)
;       [ebp]     caller's ebp      (pushed by "push ebp")
;       [ebp-4]   local I           (made by "sub esp, 4")
;       [ebp-8]   saved esi
;       [ebp-12]  saved edi         <- esp after prologue
;
;  Initial stack at _start (set up by Linux, not by a call):
;       [esp]     argc      [esp+4] argv[0]   [esp+8] argv[1]   [esp+12] argv[2]
;
;  FLAGS (in EFLAGS) that matter here
;  ---------------------------------------------------------------------------
;  ZF  zero flag   - set when result == 0 (for cmp: when operands are equal)
;  CF  carry flag  - unsigned overflow / borrow (cmp a,b: set if a < b unsigned)
;  SF  sign flag   - copy of the result's top bit (negative if signed)
;  OF  overflow    - signed overflow
;  Only ZF is actually tested in this program (je/jne/jz/jnz).
;
;  Who sets flags:
;    cmp a, b   computes a - b, discards result, sets ZF/CF/SF/OF/PF/AF
;    test a, b  computes a AND b, discards result, sets ZF/SF/PF, CF=OF=0
;               ("test eax, eax" is the idiom for "is eax zero?")
;    add, sub   set ZF/CF/SF/OF/PF/AF from the result
;    inc        like add 1, but does NOT change CF
;    xor        sets ZF/SF/PF, CF=OF=0 ("xor eax, eax" = fast eax := 0)
;  Do NOT change flags: mov, push, pop, jmp, call, ret
;
;  INSTRUCTIONS USED
;  ---------------------------------------------------------------------------
;  mov  dst, src   copy src into dst (no memory-to-memory)
;  push src        esp -= 4; [esp] := src
;  pop  dst        dst := [esp]; esp += 4
;  add  dst, src   dst := dst + src
;  sub  dst, src   dst := dst - src
;  inc  dst        dst := dst + 1
;  xor  dst, src   bitwise exclusive or
;  cmp  a, b       compare (a - b), only flags change
;  test a, b       bitwise AND, only flags change
;  jmp  label      unconditional jump
;  je / jz         jump if ZF=1 (equal / zero)       -- same opcode
;  jne / jnz       jump if ZF=0 (not equal / nonzero) -- same opcode
;  call label      push return address, jump to label
;  ret             pop return address into eip
;  int 80h         software interrupt -> Linux 32-bit system call
;
;  OPERAND SIZE / ADDRESSING
;  ---------------------------------------------------------------------------
;  [x]         memory at address x (brackets = dereference)
;  byte [x]    operate on 1 byte   (needed when no register implies the size)
;  dword [x]   operate on 4 bytes
;  [esi+eax]   address = esi + eax (base + index)
;  near        "jne near .false": force a 32-bit jump offset instead of an
;              8-bit (short) one, in case the target is more than 127 bytes away
;
;  NASM DIRECTIVES / PSEUDO-INSTRUCTIONS
;  ---------------------------------------------------------------------------
;  global _start  export the entry-point symbol for the linker
;  section .text  code;  .data  initialized data;  .bss  zero-filled data
;  .label         local label, belongs to the last non-dot label (match.again)
;  db             define bytes        ("YES", 10 -> 'Y','E','S',newline)
;  resd 1         reserve 1 dword (4 bytes) in .bss
;  equ            constant; $-m_wrong = current address minus start = length
;  10, 80h        decimal 10 (newline), hexadecimal 0x80
;
;  LINUX 32-BIT SYSCALLS (int 80h: eax = number, args in ebx, ecx, edx)
;  ---------------------------------------------------------------------------
;  eax=4  write(ebx=fd, ecx=buffer, edx=length)   fd 1 = stdout
;  eax=1  exit(ebx=status)                         0 = success
;=============================================================================

global _start

section .text

;
;  [ebp+8] is pointer to string
;  [ebp+12] is pointer to pattern
;  returns eax==0 for false, eax==1 for true
;
match:
		push ebp
		mov ebp, esp
		sub esp, 4		; local I (index) is [ebp-4]
		push esi		; we use esi, edi  and eax,
		push edi		; but eax is changed anyway
		mov esi, [ebp+8]	; esi always points to the string
		mov edi, [ebp+12]	; edi -------------------- pattern
.again:
		cmp byte [edi], 0	; pattern end?
		jne .not_end
		cmp byte [esi], 0	; string end?
		jne near .false		; out of range
		jmp .true
.not_end:
		cmp byte [edi], '*'
		jne .not_star
					; now the "star cycle" begins
		mov dword [ebp-4], 0	; I := 0
.star_loop:
					; prepare the recursive call
		mov eax, edi		; second arg of match is pattern+1
		inc eax
		push eax
		mov eax, esi		; first arg of match is string+I
		add eax, [ebp-4]	; prepare the recursive call
		push eax
		call match
		add esp, 8		; remove params from stack
		test eax, eax		; what is returned, true or false?
		jnz .true		; if 1, then match is found, return 1
		add eax, [ebp-4]
		cmp byte [esi+eax], 0	; may be string ended?
		je .false		; if so, no more possibilities to try
		inc dword [ebp-4]	; I := I + 1
		jmp .star_loop		; try the next possibility
.not_star:
		mov al, [edi]		; we already know pattern isn't ended
		cmp al, '?'
		je .quest
		cmp al, [esi]		; if the string's over, this cmp fails
		jne .false		; as well as if the chars differ
		jmp .go_on
.quest:
		cmp byte [esi], 0	; we only need to check for string end
		jz .false
.go_on:
		inc esi
		inc edi
		jmp .again
.true:
		mov eax, 1
		jmp .quit
.false:
		xor eax, eax
.quit:
		pop edi
		pop esi
		mov esp, ebp
		pop ebp
		ret



;
;  MAIN PROGRAM
;
_start:
		pop eax
		cmp eax, 3
		jne wrong_args
		pop esi  ; ignore argv[0]
		pop esi  ; get argv[1]
		pop edi  ; get argv[2]
		mov [string], esi
		mov [pattern], edi

		push edi
		push esi
		call match
		add esp, 8
		test eax, eax
		jz print_no

		mov edx, 4		; print yes
		mov ecx, m_yes
		mov ebx, 1
		mov eax, 4
		int 80h
		jmp quit
print_no:			; print no
		mov edx, 4
		mov ecx, m_no
		mov ebx, 1
		mov eax, 4
		int 80h
		jmp quit

wrong_args:			; say wrong args
		mov edx, m_wrong_len
		mov ecx, m_wrong
		mov ebx, 1
		mov eax, 4
		int 80h
		jmp quit


quit:
		mov ebx, 0
		mov eax, 1
		int 80h

section .bss

string		resd	1
pattern		resd	1

section .data

m_yes		db	"YES", 10
m_no		db	"NO ", 10
m_wrong		db	"wrong arguments count, must be 2", 10
m_wrong_len	equ	$-m_wrong
