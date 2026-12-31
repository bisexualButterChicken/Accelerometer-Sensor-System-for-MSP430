;-------------------------------------------------------------------------------
; MSP430 Assembler Code Template for use with TI Code Composer Studio
;
; goal: configure rgb light to change colors depending on direction of accel. also dim according to distance
; red = x, green = y, blue = z
; for blue, flip the board upside down
; DONT CHANGE ANYTHING!!!!!!! IT WORKS
;-------------------------------------------------------------------------------
            .cdecls C,LIST,"msp430.h"       ; Include device header file
            
;-------------------------------------------------------------------------------
            .def    RESET                   ; Export program entry-point to
                                            ; make it known to linker.
;-------------------------------------------------------------------------------
            .text                           ; Assemble into program memory.
            .retain                         ; Override ELF conditional linking
                                            ; and retain current section.
            .retainrefs                     ; And retain any sections that have
                                            ; references to current section.

;-------------------------------------------------------------------------------
RESET:
			mov.w   #__STACK_END,SP         ; Initialize stackpointer
			mov.w   #WDTPW|WDTHOLD,&WDTCTL  ; Stop watchdog timer

			call	#SetIOPorts
			call	#InitializeTimers

            call 	#InitializeDisplaySPI
            call 	#InitializeDisplay
            call	#InitializeADC

            call 	#InitializeRGB


;-------------------------------------------------------------------------------
; Some bullshit
;-------------------------------------------------------------------------------

            .global FrontDistance

			.bss FrontStart, 2, 2
			.bss FrontDistance, 2, 2
			.bss FrontTenths, 2, 2

;-------------------------------------------------------------------------------
; Calibration (mandatory)
;-------------------------------------------------------------------------------

; Z_ZERO = ADC count at 0 g; ZcountsG = counts per 1g i think
X_ZERO      .equ 2048
Y_ZERO      .equ 2048
Z_ZERO      .equ 2048
ZcountsG    .equ 410

            .bss AccX, 2, 2
            .bss AccY, 2, 2
            .bss AccZ, 2, 2
            .bss Temperature, 2, 2
            .bss RawString, 5             ; four digits after decimal + FF
            .bss GString, 7               ; +0.0 g

;-------------------------------------------------------------------------------
; Main loop here
;-------------------------------------------------------------------------------

Mainloop:
			; the distance and accelerometer stuff are already built into UpdateRGB
            call	#UpdateRGB

            ; update front distance every now and then
            call    #ConvertFrontDistance
            call    #DisplayFrontDistance

            jmp     Mainloop

;-------------------------------------------------------------------------------
; Distance sensors and SPI (for the distance and dimming the lights)
;-------------------------------------------------------------------------------

; i deleted the left/right sensor code btw
SetIOPorts:
            ; P2.5 front trigger
            bis.b   #00100000b, &P2DIR
            bic.b   #00100000b, &P2SEL
            bic.b   #00100000b, &P2OUT ; all triggers low

            ; P2.4 front distance
            bic.b   #00010000b, &P2DIR
            bis.b   #00010000b, &P2SEL
            bic.b   #00010000b, &P2REN

            ; display reset
            bis.b   #01000000b, &P1DIR
            bic.b   #01000000b, &P1OUT

            ; display chip select
            bis.b   #00001000b, &P2DIR
            bis.b   #00001000b, &P2OUT

            ; SPI pins
            bis.b   #00000111b, &P3SEL
            bis.b   #00000101b, &P3DIR
            bic.b   #00000010b, &P3DIR

            ret

InitializeTimers: ; the code here looks funny bc i deleted the timers for the left/right sensors and i don't feel like reformatting everything
; original code had R12, but i changed it bc the LEDS need R12
            mov.w   #TASSEL_2|MC_2|TACLR, R9 ; load values to copy and paste into the control registers
            mov.w   R9, &TA0CTL
            mov.w   R9, &TA2CTL

            mov.w   #CM_3|CCIS_0|SCS|CAP, R9 ; load values to copy and paste into the control registers
            mov.w   R9, &TA2CCTL1

            ret

; microseconds stored in R9
MeasureFront:

            bic.w   #CCIFG, &TA2CCTL1
            bis.b   #00100000b, &P2OUT ; send P2.5 trigger pulse
            call    #TriggerDelay
            bic.b   #00100000b, &P2OUT

WaitFrontRise:

            bit.w   #CCIFG, &TA2CCTL1 ; checks if capture flag is on
            jz      WaitFrontRise

            mov.w   &TA2CCR1, &FrontStart
            bic.w   #CCIFG, &TA2CCTL1

WaitFrontFall:

            bit.w   #CCIFG, &TA2CCTL1
            jz      WaitFrontFall

            mov.w   &TA2CCR1, R9
            sub.w   &FrontStart, R9
            mov.w   R9, &FrontDistance

            bic.w   #CCIFG, &TA2CCTL1

            ret


TriggerDelay:

            mov.w   #8, R15 ; start delay

TriggerDelayLoop:

            dec.w   R15 ; this is literally just a tiny delay w/o NOPs
            jnz     TriggerDelayLoop

            ret


MeasurementDelay:

            mov.w   #10000, R15

MeasurementDelayLoop:

            nop
            dec.w   R15
            jnz     MeasurementDelayLoop

            ret


; converts timer ticks to tenths of a meter
ConvertFrontDistance:

            mov.w   &FrontDistance, R9
            clr.w   R13

ConvertFrontLoop:

            cmp.w   #608, R9
            jlo     ConvertFrontDone

            sub.w   #608, R9
            inc.w   R13

            jmp     ConvertFrontLoop

ConvertFrontDone:

            mov.w   R13,&FrontTenths

            ret


; SPI setup
InitializeDisplaySPI:

            bis.b   #00000001b, &UCB0CTL1

            mov.b   #01001001b, &UCB0CTL0
            mov.b   #10000001b, &UCB0CTL1

            mov.b   #00001010b, &UCB0BR0
            mov.b   #00000000b, &UCB0BR1

            bic.b   #00000001b, &UCB0CTL1

            ret

InitializeDisplay:

            bic.b   #01000000b, &P1OUT
            call    #HalfSecondDelay

            bis.b   #01000000b, &P1OUT
            call    #HalfSecondDelay

            mov.a   #DisplayInitializationData, R4

InitDisplayMore:

            mov.b   @R4+, R5

            cmp.b   #11111111b, R5
            jz      InitDisplayDone

            bic.b   #00001000b, &P2OUT

            mov.b   #00011111b, R10
            call    #SendSPI

            mov.b   R5, R10
            call    #SendLCDByte

            bis.b   #00001000b, &P2OUT

            call    #SmallDelay

            jmp     InitDisplayMore

InitDisplayDone:

            bis.b   #00001000b, &P2OUT
            call    #HalfSecondDelay

            ret


SendLCDByte:

            mov.b   R10, R5

            and.b   #00001111b, R10
            call    #SendSPI

            mov.b   R5, R10

            rra.b   R10
            rra.b   R10
            rra.b   R10
            rra.b   R10

            and.b   #00001111b, R10
            call    #SendSPI

            ret


DisplayInitializationData: ; massive lookup table

            .byte   00111010b
            .byte   00011111b
            .byte   00001001b
            .byte   00000110b
            .byte   00011110b
            .byte   00111001b
            .byte   00011011b
            .byte   01101110b
            .byte   01010110b
            .byte   01111010b
            .byte   00111000b
            .byte   00000001b
            .byte   00001111b
            .byte   00111001b
            .byte   01010110b
            .byte   01110000b
            .byte   00111000b
            .byte   11111111b


DisplayFrontDistance: ; displays front distance as meters

            ; move cursor to line one
            mov.b   #10000000b, R5
            call    #SendLCDCommand

            mov.w   &FrontTenths, R11
            clr.w   R9

DisplayMeterLoop:

            cmp.w   #10, R11
            jlo     DisplayMeterDone

            sub.w   #10, R11
            inc.w   R9

            jmp     DisplayMeterLoop

DisplayMeterDone:

            ; send data start byte
            bic.b   #00001000b, &P2OUT

            mov.b   #01011111b, R10
            call    #SendSPI

            ; meter digit
            mov.b   R9, R10
            add.b   #00110000b, R10
            call    #SendLCDData

            ; decimal point
            mov.b   #00101110b,R10
            call    #SendLCDData

            ; tenths digit
            mov.b   R11,R10
            add.b   #00110000b, R10
            call    #SendLCDData

            ; m
            mov.b   #01101101b, R10
            call    #SendLCDData

            ; blank
            mov.b   #00100000b, R10
            call    #SendLCDData

            bis.b   #00001000b, &P2OUT

            ret


; sends one character
SendLCDData:

            mov.b   R10, R5

            and.b   #00001111b, R10
            call    #SendSPI

            mov.b   R5, R10

            rra.b   R10
            rra.b   R10
            rra.b   R10
            rra.b   R10

            and.b   #00001111b, R10
            call    #SendSPI

            ret


; sends one lcd command
SendLCDCommand:

            bic.b   #00001000b, &P2OUT

            mov.b   R5, R6

            mov.b   #00011111b, R10
            call    #SendSPI

            mov.b   R6, R10
            and.b   #00001111b, R10
            call    #SendSPI

            mov.b   R6,R10

            rra.b   R10
            rra.b   R10
            rra.b   R10
            rra.b   R10

            and.b   #00001111b, R10
            call    #SendSPI

            bis.b   #00001000b, &P2OUT

            call    #SmallDelay

            ret


; SPI transmit
SendSPI:

WaitBeforeSend:

            bit.b   #00000010b, &UCB0IFG
            jz      WaitBeforeSend

            mov.b   R10, &UCB0TXBUF

WaitAfterSend:

            bit.b   #00000001b, &UCB0STAT
            jnz     WaitAfterSend

            ret


; really small delay
SmallDelay:
            mov.w   #500, R15

SmallDelayLoop:

            nop
            nop

            dec.w   R15
            jnz     SmallDelayLoop

            ret


; half sec delay
HalfSecondDelay:

            mov.w   #65535, R15

HalfSecondDelayLoop:

            nop
            nop
            nop
            nop
            nop
            nop

            dec.w   R15
            jnz     HalfSecondDelayLoop

            ret


;-------------------------------------------------------------------------------
; Accel setup
;-------------------------------------------------------------------------------

SetAccelIOPorts:

            mov.b   #00000011b,&P1OUT
            mov.b   #00000010b,&P1REN
            mov.b   #01110001b,&P1DIR

            mov.b   #00001010b,&P2OUT
            mov.b   #00000010b,&P2REN
            mov.b   #11101101b,&P2DIR

            mov.b   #00000110b,&P3OUT
            mov.b   #00000000b,&P3REN
            mov.b   #11101101b,&P3DIR
            mov.b   #00000111b,&P3SEL
            ret

InitializeADC:

            bis.b   #00000111b, &P6SEL
            bic.b   #00000111b, &P6DIR

            bic.w   #ADC12ENC, &ADC12CTL0

            mov.w   #ADC12SHT0_8|ADC12MSC|ADC12ON, &ADC12CTL0
            mov.w   #ADC12SHP|ADC12CONSEQ_1, &ADC12CTL1
            mov.w   #ADC12RES_2, &ADC12CTL2

            mov.b   #ADC12INCH_0, &ADC12MCTL0
            mov.b   #ADC12INCH_1, &ADC12MCTL1
            mov.b   #ADC12INCH_2|ADC12EOS, &ADC12MCTL2

            ret

ReadADC:

            bic.w   #ADC12ENC, &ADC12CTL0
            bic.w   #0007h, &ADC12IFG

            bis.w   #ADC12ENC, &ADC12CTL0
            bis.w   #ADC12SC, &ADC12CTL0

ADCWait:

            bit.w   #BIT2, &ADC12IFG
            jz      ADCWait

            bic.w   #ADC12ENC, &ADC12CTL0

            ret

Delay50ms:

            mov.w   #13000, R15

D50Loop:

			nop
            sub.w   #1, R15
            jnz     D50Loop
            ret


;-------------------------------------------------------------------------------
; RGB light
;-------------------------------------------------------------------------------
; P1.2, P1.4, P1.3 = R B G
; P1.5 intensity (use for distance)

InitializeRGB:

            ; configure RGB color pins
            bic.b   #00011100b, &P1SEL
            bis.b   #00011100b, &P1DIR
            bic.b   #00011100b, &P1OUT

            ; configure intensity pin
            bis.b   #00100000b, &P1DIR
            bis.b   #00100000b, &P1SEL

            ; configure PWM
            mov.w   #MC_0, &TA0CTL
            mov.w   #63, &TA0CCR0
            mov.w   #58, &TA0CCR4
            mov.w   #OUTMOD_7, &TA0CCTL4
            mov.w   #TASSEL_2|MC_1|TACLR, &TA0CTL

            ; save initial acceleration values
            call    #ReadADC

            mov.w   &ADC12MEM2, &AccX
            mov.w   &ADC12MEM1, &AccY
            mov.w   &ADC12MEM0, &AccZ

            ; start with red
            bic.b   #00011100b, &P1SEL
			bis.b   #00011100b, &P1DIR
			bic.b   #00011100b, &P1OUT
			bis.b   #00000100b, &P1OUT

            ret

UpdateRGB:

            call    #ReadADC

            ; calculate change in x
            mov.w   &ADC12MEM2, R10
            sub.w   &AccX, R10
            jge     RGBXPositive
            inv.w   R10
            inc.w   R10

RGBXPositive:

            ; calculate change in y
            mov.w   &ADC12MEM1, R11
            sub.w   &AccY, R11
            jge     RGBYPositive
            inv.w   R11
            inc.w   R11

RGBYPositive:

            ; calculate change in z
            mov.w   &ADC12MEM0, R12
            sub.w   &AccZ, R12
            jge     RGBZPositive
            inv.w   R12
            inc.w   R12

RGBZPositive:

            rla.w   R12
            rla.w   R12
            rla.w	R12

            ; assume x has greatest change
            mov.w   R10, R13
            mov.b   #00000100b, R14

            ; compare x and y
            cmp.w   R13, R11
            jlo     RGBCompareZ
            mov.w   R11, R13
            mov.b   #00001000b, R14

RGBCompareZ:

            ; compare greatest change with z
            cmp.w   R13, R12
            jlo     RGBSelectColor
            mov.w   R12, R13
            mov.b   #00010000b, R14

RGBSelectColor:

            ; ignore small acceleration changes
            cmp.w   #10, R13 ; sets threshold for color change
            jlo     RGBDistance
            bic.b   #00011100b, &P1OUT
            bis.b   R14, &P1OUT

RGBDistance:

            ; reuse existing front distance subroutine
            call    #MeasureFront

            mov.w   &FrontDistance, R12
            mov.w   #RGBDutyTable, R4
            mov.w   #8, R15

RGBDutyLoop:

            cmp.w   #3040, R12
            jlo     RGBDutyDone

            sub.w   #3040, R12
            add.w   #2, R4

            dec.w   R15
            jnz     RGBDutyLoop

RGBDutyDone:

            mov.w   @R4, &TA0CCR4

            call    #MeasurementDelay

            ret

RGBDutyTable:

            .word   51 ; brightest
            .word   45
            .word   39
            .word   33
            .word   27
            .word   21
            .word   15
            .word   9
            .word   3 ; dimmest

;-------------------------------------------------------------------------------
; Stack Pointer definition
;-------------------------------------------------------------------------------
            .global __STACK_END
            .sect   .stack
            
;-------------------------------------------------------------------------------
; Interrupt Vectors
;-------------------------------------------------------------------------------
            .sect   ".reset"                ; MSP430 RESET Vector
            .short  RESET
            
