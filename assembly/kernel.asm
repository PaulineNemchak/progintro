%macro kernel 1-*

%if %0 > 7
%error "Can't do macOS syscall with 7+ params"
%endif
	push rdi		; save every register the macro changes
	push rsi		; (except rax and rcx: they hold the result)
	push rdx
	push r10
	push r8
	push r9
	push r11
%rep %0				; push all macro params, last one first,
%rotate -1			; so the syscall number ends up on top
	push qword %1
%endrep
	pop rax			; syscall number
	add rax, 0x2000000	; macOS "Unix/BSD" syscall class
%if %0 > 1
	pop rdi			; 1st argument
%endif
%if %0 > 2
	pop rsi			; 2nd
%endif
%if %0 > 3
	pop rdx			; 3rd
%endif
%if %0 > 4
	pop r10			; 4th (r10, not rcx: syscall destroys rcx)
%endif
%if %0 > 5
	pop r8			; 5th
%endif
%if %0 > 6
	pop r9			; 6th
%endif
	syscall
	jnc %%ok		; CF = 0 -> success
	mov rcx, rax		; error: rcx = error code
	mov rax, -1		;        rax = -1
	jmp short %%q
%%ok:	xor ecx, ecx		; success: rcx = 0
%%q:	pop r11			; restore in reverse order
	pop r9
	pop r8
	pop r10
	pop rdx
	pop rsi
	pop rdi
%endmacro