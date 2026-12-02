# nice_mp3: an MP3 player for the NICE platform.
#
# The NICE toolchain comes from nice_cpu at a pinned release tag, and
# the reference decoder and the conformance streams from minimp3 at a
# pinned commit. make deps fetches them into deps/. NICE_CPU=DIR and
# NICEEMU=PATH use local copies of nice_cpu and niceemu instead.
# make help lists the targets.

NICE_CPU_TAG    := V3.1
NICEEMU_SHA256  := b93c49fb292cadefe750dae6cb7d06625fb869918f22cc5650c3f00f9da023eb
MINIMP3_COMMIT  := 48e3a085f0e1a99446b34614e1e7f17f09dc2e82
MINIMP3_SHA256  := eb4b44812cfe77a358aa1820462cc877473a8d97206009ebecd18b60a123875a

NICE_CPU ?= deps/nice_cpu-$(NICE_CPU_TAG)
NICEEMU  ?= deps/niceemu-$(NICE_CPU_TAG)-x86_64-linux/niceemu
PYTHON   ?= python3
CC       ?= cc

NICEBUILD   = $(PYTHON) $(NICE_CPU)/translator/nicebuild.py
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

.PHONY: help all deps test unit-test host-test ub-test nice-test bench tables clean distclean

help:
	@echo "nice_mp3: an MP3 player for the NICE platform"
	@echo ""
	@echo "  make help        show this text (the default)"
	@echo "  make deps        fetch nice_cpu $(NICE_CPU_TAG), niceemu $(NICE_CPU_TAG), minimp3, and its"
	@echo "                   conformance streams into deps/"
	@echo "  make all         build the decoder's tools for the host, and the bench for NICE"
	@echo "  make test        the dequantizer against exact arithmetic, the host decoder"
	@echo "                   against the ISO references, the same with UBSan's overflow"
	@echo "                   checks, and the NICE build against the host's"
	@echo "  make bench FILE=x.mp3   decode a file on niceemu and count the instructions"
	@echo "  make tables      write src/decoder/mp3tab.h again (tools/mktables.py)"
	@echo "  make clean       remove build/"
	@echo "  make distclean   remove build/ and deps/"

all: build/decode build/refdecode build/decbench build/decbench.bin

# ---- The dependencies ----

deps: $(NICE_CPU) $(NICEEMU) deps/minimp3/minimp3.h $(VECTOR_FILES)

deps/nice_cpu-$(NICE_CPU_TAG):
	git clone --quiet --depth 1 --branch $(NICE_CPU_TAG) -c advice.detachedHead=false \
	  https://github.com/MJoergen/nice_cpu $@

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

tables:
	$(PYTHON) tools/mktables.py > src/decoder/mp3tab.h

# ---- The tests ----

test: unit-test host-test ub-test nice-test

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

# ---- The measurements ----

# The instructions of decoding FILE on niceemu. The board runs the
# pipelined core at 100 MHz, at about 1.96 cycles an instruction on
# this code (LOG.md, 2026-12-02).
bench: build/decbench.bin $(NICEEMU)
	@test -n "$(FILE)" || { echo "make bench FILE=x.mp3"; exit 2; }
	@$(NICEEMU) --input "$(FILE)" build/decbench.bin | head -4

clean:
	rm -rf build

distclean: clean
	rm -rf deps
