; core.nasm: the front of MP3CORE.BIN, at CORE, above BASIC's HIMEM.
;
; The jump table, one word an entry, so that BASIC calls entry n with
; USR(CORE + n); the buffer of a path for Open; and the vectors of the
; runtime library (nice_cpu's runtime/ABI.md). The C of core.c follows,
; translated as the library module "core", then the monitor's stubs and
; the runtime (Makefile, build/MP3CORE.BIN).

CORE            .EQU    0x16000

                .ORG    CORE
                JMP     _core_init      ; CORE + 0: Init
                JMP     _core_open      ; CORE + 1: Open, R1 = the path
                JMP     _core_play      ; CORE + 2: Play
                JMP     _core_pause     ; CORE + 3: Pause, R1 = 1 or 0
                JMP     _core_seek      ; CORE + 4: Seek, R1 = second, R2 = frames
                JMP     _core_volume    ; CORE + 5: Volume, R1 = 0 to 15
                JMP     _core_stop      ; CORE + 6: Stop
                JMP     _core_underruns ; CORE + 7: Underruns
                .BLK    8               ; CORE + 8 to 15: kept for more

; CORE + 16: 256 words for the path of Open, one character a word up to
; a 0 word, which BASIC writes with POKE.
core_path       .BLK    256

; The vectors that lib.nasm jumps through, as nice_cpu's start-up files
; have them: a wasm trap halts the core, as the default handler does.
___wasm_trap_vector
                .DAT    ___wasm_trap
___putc_vector
                .DAT    ___console_putc

; mon_c.nasm's stubs add the start of the wasm memory to a C pointer.
___wasm_memory  .EQU    WL.core.memory
