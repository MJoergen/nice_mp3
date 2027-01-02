# nice_mp3: an MP3 player for the NICE platform.
#
# The NICE toolchain comes from nice_cpu at a pinned release tag, the
# monitor's ROM and its header from NiceMonMEGA65 at a release that pins
# that tag, and
# the reference decoder and the conformance streams from minimp3 at a
# pinned commit. make deps fetches them into deps/. NICE_CPU=DIR,
# NICEMON=DIR, and NICEEMU=PATH use local copies instead.
# make help lists the targets.

NICE_CPU_TAG    := V4.0
NICEMON_TAG     := V4.0.1
NICEEMU_SHA256  := 44fdff55bc9659cf3cfb52a969c745aa031064c4977ce97c6ee658f89df49bdd
MINIMP3_COMMIT  := 48e3a085f0e1a99446b34614e1e7f17f09dc2e82
MINIMP3_SHA256  := eb4b44812cfe77a358aa1820462cc877473a8d97206009ebecd18b60a123875a

NICE_CPU ?= deps/nice_cpu-$(NICE_CPU_TAG)
NICEMON  ?= deps/NiceMonMEGA65-$(NICEMON_TAG)
NICEEMU  ?= deps/niceemu-$(NICE_CPU_TAG)-x86_64-linux/niceemu
PYTHON   ?= python3
CC       ?= cc

NICEBUILD   = $(PYTHON) $(NICE_CPU)/translator/nicebuild.py
NICEMON_PY  = $(PYTHON) $(NICEMON)/tools/nicemon.py

# The release: VERSION must be MP3.BAS's VN$.
VERSION = V2.0
DIST    = build/dist

# How to reach the board: ETH=IP or PORT=DEVICE, as NiceMonMEGA65's tools
# take them, or TCP=PORT for niceemu --link PORT --sd0 IMG, which runs
# the board's targets without a board, with the ROM loaded by the tool.
# Only the board's targets need one.
BOARDLINK = $(if $(ETH),--eth $(ETH),$(if $(PORT),--port $(PORT),$(if $(TCP),--tcp $(TCP),\
            $(error ETH=IP, PORT=DEVICE, or TCP=PORT names the board))))
BOARDROM  = $(if $(TCP),--rom $(ROM))
RELEASE_URL = https://github.com/MJoergen/nice_cpu/releases/download/$(NICE_CPU_TAG)
NICEEMU_TGZ = niceemu-$(NICE_CPU_TAG)-x86_64-linux.tar.gz
MINIMP3_RAW = https://raw.githubusercontent.com/lieff/minimp3/$(MINIMP3_COMMIT)

# The conformance streams of ISO 11172-4 for Layer III, and of MPEG-2,
# with their reference output, as minimp3 keeps them in vectors/.
VECTORS = l3-compl l3-he_32khz l3-he_44khz l3-he_48khz l3-he_free l3-he_mode \
          l3-hecommon l3-si l3-si_block l3-si_huff l3-sin1k0db l3-test45 l3-test46 \
          M2L3_compl24 M2L3_noise
VECTOR_FILES = $(foreach v,$(VECTORS),deps/vectors/$(v).bit deps/vectors/$(v).pcm)
# The streams that the NICE build decodes in make test, a few seconds
# each in niceemu: both rates of MPEG-2, stereo, intensity stereo, free
# format, short blocks, and the overdriven l3-si_huff.
NICE_VECTORS = l3-hecommon l3-he_mode l3-he_free l3-si_block l3-si_huff M2L3_compl24

# The limits of ISO 11172-4's full accuracy, in steps of the 16-bit
# output: an RMS error below 2^-15/sqrt(12) of full scale, and no
# difference above 2^-14. The reference output lacks the last frame of
# some streams, 2304 samples at most.
MAX_RMS   = 0.289
MAX_DIFF  = 2
MAX_EXTRA = 2304

DEC     = src/decoder/mp3dec.c
DECH    = src/decoder/mp3dec.h src/decoder/mp3tab.h src/decoder/huffman.h
HOSTFLAGS = -O2 -W -Wall -Wextra -Werror -Isrc/decoder
# The host build again, with the overflow checks of UBSan: an overflow
# anywhere in the decoder stops it.
UBFLAGS = -O1 -g -W -Wall -Wextra -Isrc/decoder -fsanitize=signed-integer-overflow,shift \
          -fno-sanitize-recover=all
# NICE: as nice_chess, optimized for speed, without asserts and the
# bounds checks of wasm, and through the byte windows. The memory is
# sized to the static data (--memory-bytes auto).
NICEFLAGS = -O 2 -D NDEBUG --no-bounds-checks --trust-alignment --byte-windows \
            --stack 8192 --memory 131072 --memory-bytes auto --symbols --keep -I src/decoder

# The core, MP3CORE.BIN: core.c as nicewasm's library module "core",
# after the jump table of core.nasm, with the monitor's stubs and the
# runtime library. Its memory is reserved up to __heap_base, which
# holds the static data that starts as 0 (tools/heap_base.py).
CORE_SRC   = src/core/core.c $(DEC)
CORE_H     = src/core/core.h $(DECH)
LIBC       = $(NICE_CPU)/runtime/libc
CORE_CLANG = $${CLANG:-clang} --target=wasm32 -mbulk-memory -mtail-call -O2 -W -Wall -Wextra -Werror \
             -ffreestanding -nostdlibinc -isystem $(LIBC)/include -I$(NICEMON)/monitor -Isrc/core -Isrc/decoder -DNDEBUG \
             -nostdlib -Wl,--no-entry -Wl,--allow-undefined -Wl,--stack-first \
             -Wl,-z,stack-size=8192 -Wl,--initial-memory=65536 -Wl,--export=__heap_base
CORE_WASM  = --library core --no-bounds-checks --trust-alignment --byte-windows
# The core must end below BASIC's default HIMEM on the MEGA65's 128K
# words, the top of the room that a program's HIMEM may give it.
CORE_TOP   = 0x5C800
# The ROM of the monitor and BASIC, as NiceMonMEGA65's own tests run it.
ROM        = $(NICEMON)/build/rom_test.bin

.PHONY: board-test board-install dist
.PHONY: help all deps core test unit-test host-test ub-test nice-test core-test bas-test bench tables pure pure-test proto-test proto-bench clean distclean

help:
	@echo "nice_mp3: an MP3 player for the NICE platform"
	@echo ""
	@echo "  make help        show this text (the default)"
	@echo "  make deps        fetch nice_cpu and niceemu $(NICE_CPU_TAG), NiceMonMEGA65 $(NICEMON_TAG),"
	@echo "                   minimp3, and its conformance streams into deps/"
	@echo "  make all         build the decoder's tools for the host, the bench for NICE,"
	@echo "                   and the core"
	@echo "  make core        build the core, build/MP3CORE.BIN"
	@echo "  make test        the dequantizer against exact arithmetic, the host decoder"
	@echo "                   against the ISO references, the same with UBSan's overflow"
	@echo "                   checks, the NICE build against the host's, the core under"
	@echo "                   the monitor's ROM in niceemu, and MP3.BAS there, by its keys"
	@echo "                   (make -j runs the tests side by side)"
	@echo "  make bench FILE=x.mp3   decode a file on niceemu and count the instructions"
	@echo "  make pure        build/MP3PURE.BAS, the player in BASIC alone, for NiceMonMEGA65 $(PURE_TAG)"
	@echo "  make pure-test   its samples against the C decoder's, its seeks, and its keys"
	@echo "  make proto-test  its decoder under the prototype of COMPILE (proto/README.md)"
	@echo "  make proto-bench PROTO_FILE=x.mp3   its cycles, by procedure (a file of 44.1 kHz)"
	@echo "  make tables      write src/decoder/mp3tab.h again (tools/mktables.py)"
	@echo "  make dist        build/dist/nice_mp3-$(VERSION).tar.gz: MP3.BAS, MP3CORE.BIN, and the docs"
	@echo "  make clean       remove build/"
	@echo "  make distclean   remove build/ and deps/"
	@echo ""
	@echo "On the MEGA65 with NiceMonMEGA65 $(NICEMON_TAG), with ETH=IP (its Ethernet port) or"
	@echo "PORT=/dev/ttyUSBn (its debug UART); TCP=PORT drives niceemu --link PORT instead:"
	@echo "  make board-test     copy the core and test files to NICE/MP3TEST of its card, and"
	@echo "                      play each in real time: no underrun, and the share of Play"
	@echo "  make board-install  copy MP3.BAS and MP3CORE.BIN into NICE of its card"

all: build/decode build/refdecode build/decbench build/decbench.bin build/MP3CORE.BIN

# ---- The dependencies ----

deps: $(NICE_CPU) $(NICEEMU) $(ROM) deps/minimp3/minimp3.h $(VECTOR_FILES)

deps/nice_cpu-$(NICE_CPU_TAG):
	git clone --quiet --depth 1 --branch $(NICE_CPU_TAG) -c advice.detachedHead=false \
	  https://github.com/MJoergen/nice_cpu $@

deps/NiceMonMEGA65-$(NICEMON_TAG):
	git clone --quiet --depth 1 --branch $(NICEMON_TAG) --recurse-submodules --shallow-submodules \
	  -c advice.detachedHead=false https://github.com/MJoergen/NiceMonMEGA65 $@

$(NICEMON)/build/rom_test.bin: | $(NICEMON)
	$(MAKE) -s -C $(NICEMON) build/rom_test.bin

deps/niceemu-$(NICE_CPU_TAG)-x86_64-linux/niceemu:
	@mkdir -p deps
	curl -sSfL -o deps/$(NICEEMU_TGZ) $(RELEASE_URL)/$(NICEEMU_TGZ)
	echo "$(NICEEMU_SHA256)  deps/$(NICEEMU_TGZ)" | sha256sum -c --quiet
	tar xzf deps/$(NICEEMU_TGZ) -C deps
	rm deps/$(NICEEMU_TGZ)
	@touch $@

deps/minimp3/minimp3.h:
	@mkdir -p $(@D)
	curl -sSfL -o $@.tmp $(MINIMP3_RAW)/minimp3.h
	echo "$(MINIMP3_SHA256)  $@.tmp" | sha256sum -c --quiet
	mv $@.tmp $@
	curl -sSfL -o $(@D)/LICENSE $(MINIMP3_RAW)/LICENSE

deps/vectors/%:
	@mkdir -p $(@D)
	curl -sSfL -o $@.tmp $(MINIMP3_RAW)/vectors/$*
	grep " $*$$" tests/vectors.sha256 | sed 's/ \(.*\)$$/ $(subst /,\/,$@).tmp/' | sha256sum -c --quiet
	mv $@.tmp $@

# ---- The builds ----

build/decode: tools/decode.c $(DEC) $(DECH) Makefile
	@mkdir -p $(@D)
	$(CC) $(HOSTFLAGS) -o $@ tools/decode.c $(DEC)

build/decode-ub: tools/decode.c $(DEC) $(DECH) Makefile
	@mkdir -p $(@D)
	$(CC) $(UBFLAGS) -o $@ tools/decode.c $(DEC)

build/refdecode: tools/decode.c deps/minimp3/minimp3.h Makefile
	@mkdir -p $(@D)
	$(CC) -O2 -DREF -Ideps/minimp3 -o $@ tools/decode.c

build/decbench: src/bench/decbench.c $(DEC) $(DECH) Makefile
	@mkdir -p $(@D)
	$(CC) $(HOSTFLAGS) -o $@ src/bench/decbench.c $(DEC)

build/decbench.bin: src/bench/decbench.c $(DEC) $(DECH) Makefile | $(NICE_CPU)
	@mkdir -p $(@D)
	$(NICEBUILD) $(NICEFLAGS) -o $@ src/bench/decbench.c $(DEC)

core: build/MP3CORE.BIN

build/MP3CORE.BIN: $(CORE_SRC) $(CORE_H) src/core/core.nasm tools/heap_base.py Makefile | $(NICE_CPU) $(NICEMON)
	@mkdir -p build/core
	@$(MAKE) -s -C $(LIBC) libc.a
	$(CORE_CLANG) -o build/core/core.wasm $(CORE_SRC) $(LIBC)/libc.a
	$(PYTHON) $(NICE_CPU)/translator/nicewasm.py $(CORE_WASM) \
	  --memory-bytes $$($(PYTHON) tools/heap_base.py build/core/core.wasm) \
	  -o build/core/core_wasm.nasm build/core/core.wasm
	cat src/core/core.nasm build/core/core_wasm.nasm $(NICEMON)/monitor/mon.nasm \
	  $(NICEMON)/monitor/mon_c.nasm $(NICE_CPU)/runtime/lib.nasm $(NICE_CPU)/runtime/muldiv_mpu.nasm \
	  > build/core/full.nasm
	$(PYTHON) $(NICE_CPU)/assembler/niceasm.py --symbols build/core/MP3CORE.sym -o $@ build/core/full.nasm
	@! grep -qiE "\b(f32|f64)\." build/core/core_wasm.nasm || { echo "FAIL core: floating point"; rm $@; exit 1; }
	@end=$$(tail -1 $@ | cut -d' ' -f1); \
	  if [ $$((0x$$end)) -ge $$(($(CORE_TOP))) ]; then \
	    echo "FAIL core: it ends at $$end, past BASIC's default HIMEM, $(CORE_TOP)"; rm $@; exit 1; fi; \
	  echo "MP3CORE.BIN: $$((0x$$end + 1 - 0x4E000)) words, $$(($(CORE_TOP) - 0x$$end - 1)) left below $(CORE_TOP)"

tables:
	$(PYTHON) tools/mktables.py > src/decoder/mp3tab.h

# ---- The tests ----

test: unit-test host-test ub-test nice-test core-test bas-test

# The dequantizer against exact arithmetic, with the overflow checks.
unit-test: build/dequant
	@build/dequant

build/dequant: tests/dequant.c $(DEC) $(DECH) Makefile
	@mkdir -p $(@D)
	$(CC) $(UBFLAGS) -O2 -Wno-unused-function -o $@ tests/dequant.c -lm

# The host build against the reference output of each stream.
host-test: $(foreach v,$(VECTORS),build/test/$(v).host)

build/test/%.host: deps/vectors/%.bit deps/vectors/%.pcm build/decode tools/pcmcmp.py
	@mkdir -p $(@D)
	@build/decode $< build/test/$*.pcm
	@$(PYTHON) tools/pcmcmp.py --name "host $*" --max-rms $(MAX_RMS) --max-diff $(MAX_DIFF) \
	  --max-extra $(MAX_EXTRA) build/test/$*.pcm deps/vectors/$*.pcm
	@rm build/test/$*.pcm
	@touch $@

# The host build with the overflow checks, on every stream.
ub-test: build/decode-ub $(VECTOR_FILES)
	@for v in $(VECTORS); do \
	  build/decode-ub deps/vectors/$$v.bit /dev/null || { echo "FAIL ub $$v"; exit 1; }; \
	done; echo "PASS ub: $(words $(VECTORS)) streams without an overflow"

# The NICE build on niceemu against the host build: the same samples, to
# the bit, by their hash.
nice-test: $(foreach v,$(NICE_VECTORS),build/test/$(v).nice)

build/test/%.nice: deps/vectors/%.bit build/decbench build/decbench.bin $(NICEEMU)
	@mkdir -p $(@D)
	@build/decbench < $< | head -2 > build/test/$*.hostout
	@$(NICEEMU) --input $< build/decbench.bin | head -2 > build/test/$*.niceout
	@if cmp -s build/test/$*.hostout build/test/$*.niceout; then \
	  echo "PASS nice $*: $$(sed -n 2p build/test/$*.niceout)"; touch $@; \
	else echo "FAIL nice $*"; diff build/test/$*.hostout build/test/$*.niceout; exit 1; fi

# The core under the monitor's ROM in niceemu, on a card that
# tests/core/card.py makes: tests/core/play.bas typed and run, its
# screen against play.expected, and the samples of the player against
# the files' (tests/core/check.py); then none.bas without the sound.
# --step-time counts a step as a microsecond, so the sample player
# takes the samples at their rate.
CORE_STEPS = 60000000
# The instructions a second of the board in Play: 100 MHz at a CPI of 2,
# a little above those that make board-test measured for the MP3 files,
# 1.57 to 1.89 (LOG.md, 2026-12-02).
BOARD_RATE = 50000000
CORE_RUN   = $(NICEEMU) -s -n $(CORE_STEPS) --step-time
# The screen as the program printed it, from RUN to READY, without the
# size of the core, which LOAD prints.
CORE_SCREEN = sed -n -e 's/^|\(Words loaded:\) [0-9]*, \([0-9A-F]*\) to .*/\1 \2/p' \
              -e '/^|RUN$$/,/^|READY\.$$/s/^|//p'
# mp3.bas: the MP3 files of the card, at the speed of the board
# (--step-rate), where the decoder keeps up, so that an underrun fails
# the test. Its output is longer than the screen, so it is taken from the
# console, from RUN to READY.
# The rate of --pcm-wav is the first track's, and niceemu says so when
# the next track has another; check.py reads the samples alone.
MP3_STEPS  = 4000000000
MP3_SCREEN = tr -d '\r' | sed -n '/^RUN$$/,/^READY\.$$/{s/^\(Words loaded:\) [0-9]*, \([0-9A-F]*\) to .*/\1 \2/;p}'

core-test: build/test/core-play.ok build/test/core-mp3.ok

build/test/core.img: build/MP3CORE.BIN tests/core/card.py $(foreach v,l3-hecommon M2L3_compl24 \
                     l3-he_free l3-compl l3-test46 l3-test45,deps/vectors/$(v).bit)
	@mkdir -p $(@D)
	@$(PYTHON) tests/core/card.py $@ build/MP3CORE.BIN deps/vectors

build/test/core-play.ok: build/test/core.img $(ROM) $(NICEEMU) tests/core/check.py \
           tests/core/play.bas tests/core/play.expected tests/core/none.bas tests/core/none.expected
	@cp --sparse=always build/test/core.img build/test/play.img
	@{ tr '\n' '\r' < tests/core/play.bas; printf 'HALT\r'; } > build/test/play.txt
	@$(CORE_RUN) -i build/test/play.txt --sd0 build/test/play.img --pcm-wav build/test/play.wav \
	  $(ROM) | $(CORE_SCREEN) > build/test/play.out
	@diff -u tests/core/play.expected build/test/play.out || { echo "FAIL core: play"; exit 1; }
	@$(PYTHON) tests/core/check.py build/test/play.wav
	@{ tr '\n' '\r' < tests/core/none.bas; printf 'HALT\r'; } > build/test/none.txt
	@$(CORE_RUN) -i build/test/none.txt --sd0 build/test/play.img --no-sound \
	  $(ROM) | $(CORE_SCREEN) > build/test/none.out
	@diff -u tests/core/none.expected build/test/none.out || { echo "FAIL core: none"; exit 1; }
	@rm -f build/test/play.img build/test/play.wav
	@echo "PASS core: play and none"
	@touch $@

build/test/core-mp3.ok: build/test/core.img build/decode $(ROM) $(NICEEMU) tests/core/check.py \
           tests/core/mp3.bas tests/core/mp3.expected
	@cp --sparse=always build/test/core.img build/test/mp3.img
	@{ tr '\n' '\r' < tests/core/mp3.bas; printf 'RUN\rHALT\r'; } > build/test/mp3.txt
	@$(NICEEMU) -n $(MP3_STEPS) --step-rate $(BOARD_RATE) -i build/test/mp3.txt --sd0 build/test/mp3.img \
	  --pcm-wav build/test/mp3.wav $(ROM) 2> build/test/mp3.err | $(MP3_SCREEN) > build/test/mp3.out
	@! grep -v "the rate changed after the first sample" build/test/mp3.err >&2
	@diff -u tests/core/mp3.expected build/test/mp3.out || { echo "FAIL core: mp3"; exit 1; }
	@$(PYTHON) tests/core/check.py build/test/mp3.wav build/decode deps/vectors
	@rm -f build/test/mp3.img build/test/mp3.wav
	@echo "PASS core: mp3"
	@touch $@

# MP3.BAS under the ROM in niceemu, on a card that tests/bas/card.py
# makes: for each test, the keys of tests/bas/NAME.keys typed
# (tests/bas/keys.py), and the screen at the halt against NAME.expected.
# play checks the samples played too (tests/bas/check.py), and quit the
# MP3.CFG it wrote.
# real and BAS_RATE_real: at the speed of the board, where MP3 files play
# with no underrun.
BAS_TESTS = jazz blue allblues long back bonus scroll mp3 real play next away keys help quit
BAS_STEPS = 2000000000
BAS_RATE_real = $(BOARD_RATE)

bas-test: $(foreach t,$(BAS_TESTS),build/test/bas-$(t).ok)

build/test/bas-card.img: tests/bas/card.py build/MP3CORE.BIN src/MP3.BAS
	@mkdir -p $(@D)
	@$(PYTHON) tests/bas/card.py $@ build/MP3CORE.BIN src/MP3.BAS

build/test/bas-%.ok: tests/bas/%.keys tests/bas/%.expected tests/bas/keys.py tests/bas/check.py \
                     tests/bas/quit.cfg build/test/bas-card.img $(ROM) $(NICEEMU)
	@$(PYTHON) tests/bas/keys.py $< build/test/bas-$*.in
	@cp --sparse=always build/test/bas-card.img build/test/bas-$*.img
	@$(NICEEMU) -s -n $(BAS_STEPS) --step-rate $(or $(BAS_RATE_$*),1000000) -i build/test/bas-$*.in --sd0 build/test/bas-$*.img \
	  --pcm-wav build/test/bas-$*.wav $(ROM) | sed -n '/^Screen:$$/,$$s/^|//p' > build/test/bas-$*.out
	@diff -u tests/bas/$*.expected build/test/bas-$*.out || { echo "FAIL bas $*"; exit 1; }
	@if [ $* = play ]; then $(PYTHON) tests/bas/check.py build/test/bas-play.wav || exit 1; fi
	@if [ $* = quit ]; then mtype -i build/test/bas-quit.img ::NICE/MP3.CFG | tr -d '\r' | \
	  diff -u tests/bas/quit.cfg - || { echo "FAIL bas quit: MP3.CFG"; exit 1; }; fi
	@rm -f build/test/bas-$*.img build/test/bas-$*.wav
	@echo "PASS bas $*"
	@touch $@

# ---- The player in BASIC alone ----

# MP3PURE.BAS, one program with the browser, the player, and the decoder
# (tools/mkbasic.py), and the programs of its tests, tests/pure/*.bas. It
# needs NiceMonMEGA65 V4.2 and its nice_cpu, which are not the pins above,
# so make test leaves pure-test out. PURE_NICEMON is a checkout of it.
PURE_TAG     = V4.2
PURE_NICEMON ?= deps/NiceMonMEGA65-$(PURE_TAG)
PURE_ROM     = $(PURE_NICEMON)/build/rom_test.bin
PURE_EMU     = deps/niceemu-$(PURE_TAG)-x86_64-linux/niceemu
PURE_TGZ     = niceemu-$(PURE_TAG)-x86_64-linux.tar.gz
PURE_SHA256  = 2da930aa98b59f9a2953547beb886dc35d0f198a515feec84502bf32ea60fd46
PURE_SRC     = tools/mkbasic.py src/MP3.BAS $(wildcard src/basic/*.bas)
# The browser's tests, but for mp3, whose underruns are the core's at 1 MIPS.
PURE_TESTS   = jazz blue allblues long back bonus scroll play next away keys help quit real

pure: build/MP3PURE.BAS

src/basic/mp3tab.bas: tools/mkbastab.py $(DEC) $(DECH)
	$(PYTHON) tools/mkbastab.py > $@.tmp && mv $@.tmp $@

build/MP3PURE.BAS: $(PURE_SRC)
	@mkdir -p $(@D)
	$(PYTHON) tools/mkbasic.py $@

build/pure-%.bas: tests/pure/%.bas $(PURE_SRC)
	@mkdir -p $(@D)
	@$(PYTHON) tools/mkbasic.py $@ $<

deps/NiceMonMEGA65-$(PURE_TAG):
	git clone --quiet --depth 1 --branch $(PURE_TAG) --recurse-submodules --shallow-submodules \
	  -c advice.detachedHead=false https://github.com/MJoergen/NiceMonMEGA65 $@

$(PURE_ROM): | $(PURE_NICEMON)
	$(MAKE) -s -C $(PURE_NICEMON) build/rom_test.bin

$(PURE_EMU):
	@mkdir -p deps
	curl -sSfL -o deps/$(PURE_TGZ) https://github.com/MJoergen/nice_cpu/releases/download/$(PURE_TAG)/$(PURE_TGZ)
	echo "$(PURE_SHA256)  deps/$(PURE_TGZ)" | sha256sum -c --quiet
	tar xzf deps/$(PURE_TGZ) -C deps
	rm deps/$(PURE_TGZ)
	@touch $@

pure-test: $(foreach v,$(VECTORS),build/test/pure-$(v).ok) \
           $(foreach t,$(PURE_TESTS),build/test/purebas-$(t).ok) build/test/pure-seek.ok \
           build/test/pure-list.ok

build/test/pure-%.ok: deps/vectors/%.bit build/pure-stream.bas build/frames tests/pure/stream.py $(PURE_ROM) $(PURE_EMU)
	@mkdir -p $(@D)
	@$(PYTHON) tests/pure/stream.py $(PURE_EMU) $(PURE_ROM) build/frames build/pure-stream.bas $<
	@touch $@

# The core's test of MP3 files, mp3.bas, with the calls of player.bas: the
# seeks, a volume, and the errors, with the same screen and samples.
build/test/pure-seek.ok: build/test/core.img build/decode build/pure-mp3.bas tests/core/mp3.expected $(PURE_ROM) $(PURE_EMU)
	@cp --sparse=always build/test/core.img build/test/pure-seek.img
	@mcopy -o -i build/test/pure-seek.img build/pure-mp3.bas ::NICE/T.BAS
	@printf 'RUN "T"\rHALT\r' > build/test/pure-seek.in
	@$(PURE_EMU) -n $(MP3_STEPS) --step-rate $(BOARD_RATE) -i build/test/pure-seek.in --sd0 build/test/pure-seek.img \
	  --pcm-wav build/test/pure-seek.wav $(PURE_ROM) 2> build/test/pure-seek.err | tr -d '\r' | \
	  sed -n '/^HE.MP3/,/^READY/p' > build/test/pure-seek.out
	@sed -n '/^HE.MP3/,$$p' tests/core/mp3.expected | diff -u - build/test/pure-seek.out || { echo "FAIL pure: seek"; exit 1; }
	@$(PYTHON) tests/core/check.py build/test/pure-seek.wav build/decode deps/vectors
	@rm -f build/test/pure-seek.img build/test/pure-seek.wav
	@echo "PASS pure: seek"
	@touch $@

# The text of MP3PURE.BAS is that of BASIC's LIST: loaded, renumbered, and
# saved by BASIC, it is the same file.
build/test/pure-list.ok: build/test/pure-card.img build/MP3PURE.BAS $(PURE_ROM) $(PURE_EMU)
	@cp --sparse=always build/test/pure-card.img build/test/pure-list.img
	@printf 'LOAD "MP3"\rRENUMBER\rSAVE "LIST"\rHALT\r' > build/test/pure-list.in
	@$(PURE_EMU) -n 1500000000 --step-rate $(BOARD_RATE) -i build/test/pure-list.in --sd0 build/test/pure-list.img \
	  $(PURE_ROM) > build/test/pure-list.out
	@mtype -i build/test/pure-list.img ::NICE/LIST.BAS | diff -u build/MP3PURE.BAS - || { echo "FAIL pure: list"; exit 1; }
	@rm -f build/test/pure-list.img
	@echo "PASS pure: list"
	@touch $@

# The browser's tests, with the version of the title changed. The program
# takes some 200 million instructions to load and compile, so the keys come
# later, and the halts at the end of the input are for a halt key that
# BASIC dropped. tests/pure/NAME.expected is there where the screen differs.
build/test/pure-card.img: tests/bas/card.py build/MP3CORE.BIN build/MP3PURE.BAS
	@mkdir -p $(@D)
	@$(PYTHON) tests/bas/card.py $@ build/MP3CORE.BIN build/MP3PURE.BAS

build/test/purebas-%.ok: tests/bas/%.keys tests/bas/%.expected $(wildcard tests/pure/*.expected) tests/bas/keys.py \
                         tests/bas/check.py tests/bas/quit.cfg build/test/pure-card.img $(PURE_ROM) $(PURE_EMU)
	@$(PYTHON) tests/bas/keys.py $< build/test/purebas-$*.in $(if $(BAS_RATE_$*),600,25000)
	@head -c 400 /dev/zero | tr '\0' '\030' >> build/test/purebas-$*.in
	@cp --sparse=always build/test/pure-card.img build/test/purebas-$*.img
	@$(PURE_EMU) -s -n $(if $(BAS_RATE_$*),2500000000,600000000) --step-rate $(or $(BAS_RATE_$*),1000000) -i build/test/purebas-$*.in --sd0 build/test/purebas-$*.img \
	  --pcm-wav build/test/purebas-$*.wav $(PURE_ROM) 2> build/test/purebas-$*.err | sed -n '/^Screen:$$/,$$s/^|//p' > build/test/purebas-$*.out
	@if [ -f tests/pure/$*.expected ]; then cat tests/pure/$*.expected; else \
	  sed 's/^\( nice_mp3 V[0-9.]*\)         /\1 in BASIC/' tests/bas/$*.expected; fi | \
	  diff -u - build/test/purebas-$*.out || { echo "FAIL pure: $*"; exit 1; }
	@if [ $* = play ]; then $(PYTHON) tests/bas/check.py build/test/purebas-play.wav || exit 1; fi
	@if [ $* = quit ]; then mtype -i build/test/purebas-quit.img ::NICE/MP3.CFG | tr -d '\r' | \
	  diff -u tests/bas/quit.cfg - || { echo "FAIL pure quit: MP3.CFG"; exit 1; }; fi
	@rm -f build/test/purebas-$*.img build/test/purebas-$*.wav
	@echo "PASS pure: $*"
	@touch $@

# ---- The measurements ----

# The decoder in BASIC under the prototype of COMPILE, proto/README.md: the
# prototype of that compiler makes a program of it, which plays each
# stream at the board's rate, and must play the C decoder's samples.
PROTO_BAS  = src/basic/mp3tab.bas proto/main.bas src/basic/mp3dec.bas
PROTO_FILE ?= deps/vectors/l3-sin1k0db.bit

proto-test: $(foreach v,$(VECTORS),build/test/proto-$(v).ok)

build/proto.bin: proto/bascomp.py $(PROTO_BAS) Makefile | $(NICE_CPU)
	@mkdir -p $(@D)
	$(PYTHON) proto/bascomp.py $(PROTO_FLAGS) $(PROTO_BAS) --map build/proto.map -o build/proto.nasm
	$(PYTHON) $(NICE_CPU)/assembler/niceasm.py --symbols build/proto.sym -o $@ build/proto.nasm

build/frames: proto/frames.c $(DEC) $(DECH) Makefile
	@mkdir -p $(@D)
	$(CC) $(HOSTFLAGS) -o $@ proto/frames.c $(DEC)

build/test/proto-%.ok: deps/vectors/%.bit build/proto.bin build/frames proto/check.py $(NICEEMU)
	@mkdir -p $(@D)
	@$(PYTHON) proto/check.py --emu $(NICEEMU) --map build/proto.map --frames build/frames build/proto.bin $<
	@touch $@

# The cycles of a second of PROTO_FILE, by procedure. PROTO_FLAGS turns
# a part of the compiler off: remove build/proto.bin first.
proto-bench: build/proto.bin $(NICEEMU)
	@$(PYTHON) proto/profile.py --emu $(NICEEMU) --cycles $(NICE_CPU)/bench/pipecycles.py \
	  --sym build/proto.sym build/proto.bin $(PROTO_FILE)

# The instructions of decoding FILE on niceemu. The board runs the
# pipelined core at 100 MHz, at about 1.96 cycles an instruction on
# this code (LOG.md, 2026-12-02).
bench: build/decbench.bin $(NICEEMU)
	@test -n "$(FILE)" || { echo "make bench FILE=x.mp3"; exit 2; }
	@$(NICEEMU) --input "$(FILE)" build/decbench.bin | head -4

# ---- The board and the release ----

# The files of the board's test (tests/board/files.py); the noise needs
# ffmpeg with libmp3lame.
BOARD_FILES = SIN.MP3 HE44.MP3 M2.MP3 N320.MP3 N128.MP3 S16.WAV

build/board/files.ok: tests/board/files.py $(foreach v,l3-sin1k0db l3-he_44khz M2L3_noise,deps/vectors/$(v).bit)
	@$(PYTHON) tests/board/files.py build/board deps/vectors
	@touch $@

# The core and the files into NICE/MP3TEST, then board.bas typed into
# BASIC, which plays each file, and check.py on what it prints.
board-test: build/MP3CORE.BIN build/board/files.ok
	$(NICEMON_PY) sd $(BOARDLINK) mkdir MP3TEST
	@for f in build/MP3CORE.BIN $(addprefix build/board/,$(BOARD_FILES)); do \
	  $(NICEMON_PY) sd $(BOARDLINK) put $$f MP3TEST/ || exit 1; done
	$(NICEMON_PY) run $(BOARDLINK) $(BOARDROM) --bas --timeout 300 tests/board/board.bas < /dev/null \
	  | $(PYTHON) tests/board/check.py

board-install: build/MP3CORE.BIN
	$(NICEMON_PY) sd $(BOARDLINK) put src/MP3.BAS MP3.BAS
	$(NICEMON_PY) sd $(BOARDLINK) put build/MP3CORE.BIN MP3CORE.BIN

dist: build/MP3CORE.BIN src/MP3.BAS README.md RELEASE_NOTES.md LICENSE
	@grep -q 'VN\$$ = "$(VERSION)"' src/MP3.BAS || \
	  { echo "FAIL dist: VN\$$ of MP3.BAS is not $(VERSION)"; exit 1; }
	@grep -q '^## $(VERSION)' RELEASE_NOTES.md || \
	  { echo "FAIL dist: RELEASE_NOTES.md has no section $(VERSION)"; exit 1; }
	rm -rf $(DIST)
	mkdir -p $(DIST)/nice_mp3-$(VERSION)
	cp src/MP3.BAS build/MP3CORE.BIN README.md RELEASE_NOTES.md LICENSE $(DIST)/nice_mp3-$(VERSION)/
	tar czf $(DIST)/nice_mp3-$(VERSION).tar.gz -C $(DIST) --owner=0 --group=0 nice_mp3-$(VERSION)
	cd $(DIST) && sha256sum nice_mp3-$(VERSION).tar.gz > SHA256SUMS
	@echo "$(DIST)/nice_mp3-$(VERSION).tar.gz"

clean:
	rm -rf build

distclean: clean
	rm -rf deps
