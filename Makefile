# SPDX-License-Identifier: GPL-3.0-only
# PETSCII Robots - BBC Master port.   make help
-include tools.cfg
tilde = $(patsubst ~%,$(HOME)%,$(1))
RAD_TOOLS ?= $(firstword $(wildcard ../tools/rad-tools ../../tools/rad-tools ../../../tools/rad-tools ../rad-tools))
override RAD_TOOLS := $(call tilde,$(RAD_TOOLS))
ifneq ($(strip $(CC65_HOME)),)
export CC65_HOME
CA65 ?= $(CC65_HOME)/bin/ca65
LD65 ?= $(CC65_HOME)/bin/ld65
endif
CA65 ?= ca65
LD65 ?= ld65
override CA65 := $(call tilde,$(CA65))
override LD65 := $(call tilde,$(LD65))
export CA65 LD65                # the music tests assemble with these too
# the SID -> SN converter the music uses (sidsn.s) is in rad-tools
RAD_HAL = $(if $(RAD_TOOLS),$(RAD_TOOLS)/c64-on-bbc/hal,$(error needs rad-tools (RAD_TOOLS=/path/to/rad-tools in tools.cfg, or a tools/rad-tools folder beside the ports)))
PYTHON ?= python3 -I
ZIPTOOL ?= zip

SRC = source/robots.s source/background_tasks.s $(wildcard source/platform/bbc/*.s)

.PHONY: help upstream data all test clean ssd zip release publish check-release
help:
	@echo "make upstream fetch the C64/PET/VIC-20 sources and assets the build reads (tools/fetch_upstream.sh)"
	@echo "make data    convert the C64 assets (build/data)"
	@echo "make all     assemble + link the BBC images (build/robots-{low,mid,gfx}.bin)"
	@echo "make ssd     build/robots.ssd (boots on a Master: shift-break)"
	@echo "make zip      build/petscii-robots-bbc.zip: the disc, run.sh, README, LICENSE (for a release)"
	@echo "make release build/release/: the zip named with the version, VERSION.txt inside it, SHA256SUMS (committed tree only)"
	@echo "make publish TAG=v0.1.0   tag it, push the tag and make a GitHub release with those files (gh; DRY=1 shows what it would do)"
	@echo "make check-release  the mechanical part of the release checklist (rad-tools docs/RELEASE-CHECKLIST.md)"
	@echo "make test   renderer, sprite, whole-screen, loader, overview-map and sound and music tests in the headless 6502 simulator (~8 min)"
	@echo "make clean"

upstream/c64/tileset.gfx upstream/Plus4/SOUND.ASM:
	tools/fetch_upstream.sh
upstream: upstream/c64/tileset.gfx

data: build/data/palette.inc
build/data/palette.inc build/data/scr_text.inc build/data/scr_color.inc build/data/tile_meta.inc build/data/tile_kind.inc: tools/make_data.py tools/c64data.py upstream/c64/tileset.gfx
	$(PYTHON) tools/make_data.py
build/data/music_core.inc build/data/music_tab.inc build/data/music_meta.inc: tools/music_port.py tools/sim6502.py upstream/c64/music.c64
	@mkdir -p build/data
	$(PYTHON) tools/music_port.py
build/data/sidsn.inc: tools/music_conv.py
	@mkdir -p build/data
	$(PYTHON) tools/music_conv.py
build/data/sound.inc: tools/make_sound.py upstream/Plus4/SOUND.ASM
	@mkdir -p build/data
	$(PYTHON) tools/make_sound.py

all: build/robots-mid.bin
build/robots-mid.bin: $(SRC) source/bbc.cfg build/data/palette.inc build/data/scr_text.inc build/data/scr_color.inc build/data/sound.inc build/data/tile_meta.inc build/data/tile_kind.inc build/data/music_core.inc build/data/music_tab.inc build/data/music_meta.inc build/data/sidsn.inc
	@mkdir -p build
	$(CA65) -g -t none -I build/data -I source -I $(RAD_HAL) --bin-include-dir build/data -o build/robots.o source/robots.s
	$(LD65) -C source/bbc.cfg -o build/robots build/robots.o -m build/robots.map --dbgfile build/robots.dbg
	@ls -l build/robots-*.bin

build/loader.bin: source/platform/bbc/loader.s source/loader.cfg
	@mkdir -p build
	$(CA65) -t none -o build/loader.o source/platform/bbc/loader.s
	$(LD65) -C source/loader.cfg -o $@ build/loader.o

build/MUS0: build/robots-mid.bin tools/music_port.py
	$(PYTHON) tools/music_port.py songs build/robots.dbg build

ssd: all build/loader.bin build/MUS0
	@grep -q 'name="START",.*val=0x3000' build/robots.dbg || (echo "START moved: update the loader"; false)
	$(PYTHON) tools/make_disc.py build/robots.ssd

ZIP = build/petscii-robots-bbc.zip

zip: ssd tools/make_zip.py tools/dist_run.sh README.md LICENSE
	$(PYTHON) tools/make_zip.py $(ZIP)

# --- Releases: the shared rules in rad-tools (mk/port.mk: make release, make publish TAG=vX.Y.Z, make check-release; see release.mk's header) ---
RELEASE_NAME    := petscii-robots-bbc
RELEASE_ZIPS    := $(ZIP)
RELEASE_ZIPCMD  := $(ZIPTOOL)
-include $(RAD_TOOLS)/mk/port.mk
ifndef RAD_PORT_MK
release publish check-release:
	@echo "$@: needs rad-tools (RAD_TOOLS=/path/to/rad-tools in tools.cfg, or a tools/rad-tools folder beside the ports)" >&2; exit 1
endif

test: all build/loader.bin
	$(PYTHON) tools/render_test.py
	$(PYTHON) tools/verify_test.py
	$(PYTHON) tools/anim_test.py
	$(PYTHON) tools/loader_test.py
	$(PYTHON) tools/map_test.py
	$(PYTHON) tools/window_test.py
	$(PYTHON) tools/arrow_test.py
	$(PYTHON) tools/sound_test.py
	$(PYTHON) tools/music_conv_test.py 1500
	$(PYTHON) tools/music_test.py 1500

clean:
	rm -f build/robots* build/*.o build/loader.*
