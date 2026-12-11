@ The start of the DMI's trial program on QEMU's Cortex-M7 (the machine
@ mps2-an500; ports/dmi/run.sh), in place of a board's crt0, which the
@ light runtime light-cortex-m7df does not have: the vectors (every
@ fault ends the run with exit status 10 + its vector's number), the FPU
@ on, .data copied from its place in the flash to the RAM, .bss
@ cleared, the main stack filled with a pattern for its high-water
@ mark, then main. Also the semihosting call, the exit, the SysTick
@ counter and the calibration loop for Target_Host.

        .syntax unified
        .cpu    cortex-m7
        .thumb

        .equ    STACK_PATTERN, 0x5AA5C33C
        .equ    SYST_CSR, 0xE000E010
        .equ    SYST_RVR, 0xE000E014
        .equ    SYST_CVR, 0xE000E018
        .equ    CPACR, 0xE000ED88

        .section .vectors, "a"
        .global __vectors
__vectors:
        .word   __stack_top
        .word   reset
        .word   fault_2
        .word   fault_3
        .word   fault_4
        .word   fault_5
        .word   fault_6
        .word   fault_7
        .word   fault_7
        .word   fault_7
        .word   fault_7
        .word   fault_11
        .word   fault_12
        .word   fault_7
        .word   fault_14
        .word   systick

        .text

        .macro  fault n
        .thumb_func
fault_\n:
        movs    r0, #(10 + \n)
        b       dmi_exit
        .endm

        fault   2
        fault   3
        fault   4
        fault   5
        fault   6
        fault   7
        fault   11
        fault   12
        fault   14

        .global reset
        .thumb_func
reset:
        @ the FPU: CP10 and CP11 full access
        ldr     r0, =CPACR
        ldr     r1, [r0]
        orr     r1, r1, #(0xf << 20)
        str     r1, [r0]
        dsb
        isb

        @ .data from its load address in the flash
        ldr     r0, =__data_start
        ldr     r1, =__data_end
        ldr     r2, =__data_load
1:      cmp     r0, r1
        ittt    lo
        ldrlo   r3, [r2], #4
        strlo   r3, [r0], #4
        blo     1b

        @ .bss cleared
        ldr     r0, =__bss_start
        ldr     r1, =__bss_end
        movs    r2, #0
2:      cmp     r0, r1
        itt     lo
        strlo   r2, [r0], #4
        blo     2b

        @ the main stack filled with the pattern, below the start's frame
        ldr     r0, =__stack_bottom
        sub     r1, sp, #64
        ldr     r2, =STACK_PATTERN
3:      cmp     r0, r1
        itt     lo
        strlo   r2, [r0], #4
        blo     3b

        bl      main
        b       dmi_exit

@ dmi_exit (status): SYS_EXIT_EXTENDED, the emulator's exit status
        .global dmi_exit
        .thumb_func
dmi_exit:
        ldr     r2, =exit_block
        ldr     r3, =0x20026
        str     r3, [r2]
        str     r0, [r2, #4]
        mov     r1, r2
        movs    r0, #0x20
        bkpt    0xab
4:      b       4b

@ dmi_semihost (op, arg) return r0: one semihosting call
        .global dmi_semihost
        .thumb_func
dmi_semihost:
        bkpt    0xab
        bx      lr

@ dmi_counter_start: SysTick from the processor's clock, the whole 24
@ bits, its interrupt counting the wraps; the count of wraps is cleared
@ once the counter has taken its first reload (it starts at 0)
        .global dmi_counter_start
        .thumb_func
dmi_counter_start:
        ldr     r0, =SYST_RVR
        ldr     r1, =0x00FFFFFF
        str     r1, [r0]
        ldr     r2, =SYST_CVR
        movs    r1, #0
        str     r1, [r2]
        ldr     r0, =SYST_CSR
        movs    r1, #7
        str     r1, [r0]
9:      ldr     r1, [r2]
        cmp     r1, #0
        beq     9b
        ldr     r0, =wraps
        movs    r1, #0
        str     r1, [r0]
        bx      lr

@ dmi_counter return the ticks since dmi_counter_start (r0 low, r1 high)
        .global dmi_counter
        .thumb_func
dmi_counter:
        push    {r4, r5}
        ldr     r3, =wraps
        ldr     r2, =SYST_CVR
5:      ldr     r4, [r3]
        ldr     r0, [r2]
        ldr     r5, [r3]
        cmp     r4, r5
        bne     5b
        ldr     r2, =0x00FFFFFF
        subs    r0, r2, r0
        lsls    r2, r4, #24
        lsrs    r1, r4, #8
        adds    r0, r0, r2
        adc     r1, r1, #0
        pop     {r4, r5}
        bx      lr

        .thumb_func
systick:
        ldr     r0, =wraps
        ldr     r1, [r0]
        adds    r1, r1, #1
        str     r1, [r0]
        bx      lr

@ dmi_spin (count): 2 * count instructions
        .global dmi_spin
        .thumb_func
dmi_spin:
6:      subs    r0, r0, #1
        bne     6b
        bx      lr

@ dmi_stack_used return the bytes of the main stack ever written: from
@ its top down to the deepest word that no longer holds the pattern
        .global dmi_stack_used
        .thumb_func
dmi_stack_used:
        ldr     r0, =__stack_bottom
        ldr     r1, =__stack_top
        ldr     r2, =STACK_PATTERN
7:      cmp     r0, r1
        bhs     8f
        ldr     r3, [r0]
        cmp     r3, r2
        bne     8f
        adds    r0, r0, #4
        b       7b
8:      subs    r0, r1, r0
        bx      lr

        .ltorg

        .bss
        .align  2
exit_block:
        .space  8
wraps:
        .space  4
