; SPDX-License-Identifier: GPL-3.0-only
; BBC Master port - music.  The C64 version's player (a stripped GoatTracker 2 play routine, SID) is translated mechanically by
; tools/music_port.py (build/data/music_core.inc), so the real song data and the real player logic run; its SID register writes
; land in SIDSH, and MUS_CONVERT turns the 25 shadow registers into SN76489 writes every 50 Hz frame (model: tools/music_conv.py).
; Everything lives in sideways bank GFXBANK (bank 5, free space after the renderer and font) except the two entry points at the end
; of this file, which page the bank in.  One song is resident at a time: HAL_MUSIC_START loads its image (MUSn, built by
; tools/music_port.py songs) to MUS_R2 with *SRLOAD when the song changes.
;
; SN76489 channels: tone 0-2 = SID voices 0-2; a voice with the noise waveform drives the noise channel instead.  While a sound
; effect plays it owns channel 0 (tone effect) or channel 2 and the noise channel (noise effect): the music leaves them alone and
; rewrites them when the effect is over.

.segment "GFX"

.include "music_meta.inc"       ; MUS_NP

; the song image (pointer tables, order lists, patterns) is loaded at MUS_R2, the free space above the tile cache; its pointer tables come first
MORDLO = MUS_R2                 ; order list pointers (3 channels)
MORDHI = MUS_R2 + 3
MPATLO = MUS_R2 + 6             ; pattern pointers, renumbered per song
MPATHI = MUS_R2 + 6 + MUS_NP
MZP    = $3E                    ; the player's scratch pointer; the game's own use of $3E/$3F is saved around each call

; ---- the translated player and its tables ---------------------------------------------------------
        .include "music_core.inc"                 ; MUSIC_CORE: (+0 init, A = song 0; +3 play one frame)
        .include "music_tab.inc"                  ; TB1, TB2

; ---- the SID -> SN76489 converter: rad-tools c64-on-bbc/hal/sidsn.s (model: tools/music_conv.py, a stand-in for the shared one) ----
; The shadow registers and the converter's state are in main RAM (bank 5 has no room to spare); HALVARS is full, so the converter's
; temporaries take 22 bytes of the main code's spare room.  Level songs play MUS_GAIN steps louder (set by HAL_MUSIC_START), and
; while a sound effect plays the converter leaves its channels alone (MT_OWN).  Its tables (sidsn.inc) are made by tools/music_conv.py.
.segment "HALVARS"
SIDSH:  .res 25
.segment "GFX"
SIDSN_GAIN = 1
SIDSN_OWN = 1
SIDSN_NO_GOFF = 1
.macro SIDSN_STATE_SEG
.segment "HALVARS"
.endmacro
.macro SIDSN_TEMP_SEG
.segment "CODE"
.endmacro
.macro SIDSN_FRAME_BEGIN
        jsr SN_BEGIN
        lda #0
        sta MT_OWN
        lda SND_ID              ; a sound effect owns channel 0, or channel 2 and the noise channel
        cmp #$FF
        beq @free
        lda SND_NOISE
        beq @own0
        lda #%1100
        bne @own
@own0:  lda #%0001
@own:   sta MT_OWN
@free:
.endmacro
.macro SIDSN_FRAME_END
        jmp SN_END
.endmacro
        .include "sidsn.s"                        ; MUS_RESET, MUS_CONVERT (and the tables, sidsn.inc)

MUSIC_END:
.assert MUSIC_END <= CACHEB5, error, "the music code runs into the tile cache"

; ---- main RAM: entry points ------------------------------------------------------------------------
.segment "CODE"

MUS_PLAY:       .byte 0         ; non-zero: a song is playing
MUS_LOADED:     .byte $FF       ; song whose image is in bank 5
MUS_SONG:       .byte 0
MUS_ERR:        .byte 0         ; non-zero: the last song image could not be loaded (the game prints a message; see MUS_CHECK_GET)
MUS_TRIES:      .byte 0

; The first order list of every song image starts right after the pointer tables, so MORDLO/MORDHI [0] are the same for all songs;
; a load that did not happen leaves the byte HAL_MUSIC_START cleared before it.
MUS_OL = MUS_R2 + 6 + 2 * MUS_NP

; page bank 5 and clear the high byte of the first order-list pointer (the check byte, MUS_CHECK_CLEAR), or read the pointer into X/A (MUS_CHECK_GET)
MUS_CHECK_CLEAR:
        php
        sei
        ldx #GFXBANK
        stx ROMSEL_SH
        stx ROMSEL
        lda #0
        sta MORDHI
        bpl MUS_CHECK_END
MUS_CHECK_GET:
        php
        sei
        ldx #GFXBANK
        stx ROMSEL_SH
        stx ROMSEL
        lda MORDHI
        ldx MORDLO
MUS_CHECK_END:
        pha
        lda #DATABANK
        sta ROMSEL_SH
        sta ROMSEL
        pla
        plp
        rts

; HAL_MUSIC_START: A = the C64 version's song number (0-7; 5 = silence).  Loads the song image if another one is resident.
; The image is checked after the load (the first order-list pointer is what the file says) and the load retried up to three times:
; MUS_ERR is set if it never arrives (MUS_CHECK_GET), and then no music is played.
HAL_MUSIC_START:
        sta MUS_SONG
        php
        sei
        lda #0
        sta MUS_PLAY            ; (the vsync handler must not run the player while the image is replaced)
        plp
        lda MUS_SONG
        cmp #5
        bne :+
        php                     ; the blank song: silence
        sei
        jsr SN_BEGIN
        jsr SN_SILENCE
        jsr SN_END
        plp
        rts
:       cmp MUS_LOADED
        beq @init
        sta MUS_LOADED
        php                     ; the disc read takes seconds and the player is stopped meanwhile: don't leave the old song's tones on
        sei
        jsr SN_BEGIN
        jsr SN_SILENCE
        jsr SN_END
        plp
        lda #3
        sta MUS_TRIES
@load:  jsr MUS_CHECK_CLEAR
        ldy MUS_SONG
        ldx MUS_CMDL,y
        lda MUS_CMDH,y
        tay
        jsr HAL_OSCLI
        jsr MUS_CHECK_GET
        cmp #>MUS_OL
        bne @bad
        cpx #<MUS_OL
        beq @ok
@bad:   dec MUS_TRIES
        bne @load
        lda #$FF                ; no image: nothing to play
        sta MUS_LOADED
        sta MUS_ERR
        rts
@ok:    lda #0
        sta MUS_ERR
@init:  php
        sei
        lda $3E
        pha
        lda $3F
        pha
        lda #GFXBANK
        sta ROMSEL_SH
        sta ROMSEL
        lda MUS_SONG            ; the level songs (0-3) are played louder
        cmp #4
        lda #MC_LEVEL_GAIN
        bcc :+
        lda #0
:       sta MUS_GAIN
        jsr MUS_RESET
        lda #0
        jsr MUSIC_CORE
        lda #DATABANK
        sta ROMSEL_SH
        sta ROMSEL
        pla
        sta $3F
        pla
        sta $3E
        lda #1
        sta MUS_PLAY
        plp
        rts

; HAL_MUSIC_TICK: one frame of the music; called from the vsync handler (interrupts off) while the game's MUSIC_STATE is on
HAL_MUSIC_TICK:
        lda MUS_PLAY
        beq @no
        lda $3E
        pha
        lda $3F
        pha
        lda #GFXBANK
        sta ROMSEL_SH
        sta ROMSEL
        jsr MUSIC_CORE+3
        jsr MUS_CONVERT
        lda #DATABANK
        sta ROMSEL_SH
        sta ROMSEL
        pla
        sta $3F
        pla
        sta $3E
@no:    rts

MUS_CMDS:                       ; *SRLOAD MUSn xxxx 5, 20 bytes each (the song images are built by tools/music_port.py songs)
.repeat 8, n
        .byte .sprintf("*SRLOAD MUS%d %04X 5", n, MUS_R2), 13
.endrepeat
MUS_CMDL:
.repeat 8, i
        .byte <(MUS_CMDS + i * 20)
.endrepeat
MUS_CMDH:
.repeat 8, i
        .byte >(MUS_CMDS + i * 20)
.endrepeat
