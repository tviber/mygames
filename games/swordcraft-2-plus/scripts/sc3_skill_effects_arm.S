/* ARMv4T SC3 effects adapted to the original SC2 actor ABI.
 * This file is an executable transplant candidate, NOT an installed hook.
 * Call only from a verified, idle player-battle command queue.
 * r0 = SC2 actor*, r1 = source SC3 art ID (42 or 43).
 * Return r0: 1 applied, 0 unsupported/precondition false.
 * Callee saves r4-r11 and returns through BX-compatible LDM/BX.
 * Costs: caller deducts the source table cost for ID43 after successful launch.
 * ID42 consumes the selected weapon through SC2's real DUR setter itself.
 */
.syntax unified
.cpu arm7tdmi
.arm
.text
.global sc3_resource_skill
.type sc3_resource_skill,%function
sc3_resource_skill:
    stmdb sp!, {r4-r9,lr}
    mov r4, r0
    cmp r1, #42
    beq .Ldur
    cmp r1, #43
    beq .Lhp
.Lreject:
    mov r0, #0
    b .Lreturn
.Lhp:
    ldr r5, [r4, #0xa0]
    ldr r0, [r4, #0xa4]
    cmp r5, r0
    bge .Lreject
    add r0, r0, r0, lsl #2
    mov r0, r0, lsl #3
    bl .Ldivide100 /* Original division returns MOVpc,lr (Thumb only). */
    rsb r1, r0, #0
    mov r0, r4
    ldr r3, =0x0803609d /* SC2 original HP adjustment, incl max clamp. */
    mov lr, pc
    bx r3
    b .Lsuccess
.Ldur:
    ldrb r5, [r4, #0x117]
    cmp r5, #2
    bhi .Lreject
    add r6, r5, r5, lsl #1
    add r6, r4, r6, lsl #3
    ldrh r0, [r6, #0xb4]
    cmp r0, #200
    bhs .Lreject /* SC2 regular weapons only; excludes empty/transformed molds. */
    ldr r9, [r6, #0xb8]
    cmp r9, #0
    ble .Lreject
    mov r7, #0
    mov r8, #0
.Lcount:
    add r0, r8, r8, lsl #1
    add r0, r4, r0, lsl #3
    ldrh r0, [r0, #0xb4]
    cmp r0, #200
    addlo r7, r7, #1
    add r8, r8, #1
    cmp r8, #3
    blo .Lcount
    cmp r7, #2
    blo .Lreject
    add r0, r9, #99
    bl .Ldivide100
    cmp r7, #3
    moveq r0, r0, lsr #1
    mov r1, #100
    mul r7, r0, r1
    mov r8, #0
.Ltransfer:
    cmp r8, r5
    beq .Lnext
    add r0, r8, r8, lsl #1
    add r0, r4, r0, lsl #3
    ldrh r1, [r0, #0xb4]
    cmp r1, #200
    bhs .Lnext
    ldr r1, [r0, #0xb8]
    add r1, r1, r7
    ldr r2, [r0, #0xbc]
    cmp r1, r2
    movgt r1, r2
    str r1, [r0, #0xb8]
.Lnext:
    add r8, r8, #1
    cmp r8, #3
    blo .Ltransfer
    mov r0, r4
    mov r1, r9
    ldr r3, =0x0803623d /* Real SC2 DUR setter triggers original break handling. */
    mov lr, pc
    bx r3
.Lsuccess:
    mov r0, #1
.Lreturn:
    ldmia sp!, {r4-r9,lr}
    bx lr
.Ldivide100:
    /* Unsigned exact /100 for nonnegative HP/DUR; preserves callee saves. */
    mov r1, #0
    mov r2, #0
    mov r3, #32
.Ldividebit:
    movs r0, r0, lsl #1
    adc r1, r1, r1
    cmp r1, #100
    subhs r1, r1, #100
    adc r2, r2, r2
    subs r3, r3, #1
    bne .Ldividebit
    mov r0, r2
    bx lr
.size sc3_resource_skill, .-sc3_resource_skill
.ltorg
