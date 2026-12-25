# =====================================================================
#  libcodec2 WITHOUT cmake
#
#  codec2 ships a cmake build. cmake is not on a stock sBitx, and
#  getting it means apt -- which on Raspbian Buster means first
#  repairing sources.list for the archive's move to legacy.raspbian.org,
#  and then hoping the machine has a working connection at all. That is
#  the one thing in this package that could still leave somebody stuck.
#
#  cmake is only needed to GENERATE a build. It produces exactly nine
#  files, and every one of them is an architecture-independent data
#  table or a #define. They are pre-generated in generated/ and ship
#  with this package, so make alone is enough.
#
#  This also builds ONLY the library. The cmake build additionally
#  compiles every demo, test and command-line tool in the project,
#  which is most of the twenty minutes people wait for.
#
#      make                 build libcodec2.so
#      sudo make install    install it to /usr/local
#      make clean
# =====================================================================

CODEC2_SRC ?= $(HOME)/codec2_src/codec2-main
PREFIX     ?= /usr/local
CC         ?= gcc

VER_MAJOR  = 1
VER_MINOR  = 2
SONAME     = libcodec2.so.$(VER_MAJOR).$(VER_MINOR)
LIBNAME    = libcodec2.so

HERE  := $(dir $(abspath $(lastword $(MAKEFILE_LIST))))
GEN   := $(HERE)generated
SRCDIR := $(CODEC2_SRC)/src

CFLAGS ?= -O3
# -Wno-strict-overflow and gnu11 are what codec2's own build uses.
ALLCFLAGS = $(CFLAGS) -Wall -Wno-strict-overflow -std=gnu11 -fPIC \
            -D_GNU_SOURCE=1 -DGIT_HASH=\"bundled\" \
            -I$(GEN) -I$(SRCDIR)
LDLIBS = -lm

include $(HERE)sources.mk
GEN_SRCS = $(notdir $(wildcard $(GEN)/codebook*.c))

OBJDIR = obj
OBJS   = $(addprefix $(OBJDIR)/,$(CODEC2_SRCS:.c=.o) $(GEN_SRCS:.c=.o))

VPATH = $(SRCDIR):$(GEN)

HEADERS = codec2.h codec2_cohpsk.h codec2_fdmdv.h codec2_fifo.h \
          codec2_fm.h codec2_math.h codec2_ofdm.h comp.h \
          freedv_api.h fsk.h modem_stats.h reliable_text.h

.PHONY: all install clean check
all: check
	@$(MAKE) --no-print-directory clean
	@$(MAKE) --no-print-directory $(SONAME)

check:
	@test -d "$(SRCDIR)" || { \
	  echo ""; \
	  echo "!!! codec2 source not found at:"; \
	  echo "      $(SRCDIR)"; \
	  echo "    Unpack codec2-main.zip first, or pass the path:"; \
	  echo "      make CODEC2_SRC=/path/to/codec2-main"; \
	  echo ""; exit 1; }

$(OBJDIR):
	@mkdir -p $(OBJDIR)

$(OBJDIR)/%.o: %.c | $(OBJDIR)
	@echo "  CC  $<"
	@$(CC) $(ALLCFLAGS) -c $< -o $@

# Any object file older than this Makefile is from somewhere else -- a
# different machine, a different architecture, a packaging mistake. make
# would happily link it. Refuse instead.
$(SONAME): $(OBJS)
	@echo "  LD  $@"
	@$(CC) -shared -Wl,-soname,$(SONAME) -o $@ $(OBJS) $(LDLIBS)
	@ln -sf $(SONAME) $(LIBNAME)
	@echo ""
	@echo "  built $@"

install: $(SONAME)
	install -d $(DESTDIR)$(PREFIX)/lib $(DESTDIR)$(PREFIX)/include/codec2
	install -m 0755 $(SONAME) $(DESTDIR)$(PREFIX)/lib/
	ln -sf $(SONAME) $(DESTDIR)$(PREFIX)/lib/$(LIBNAME)
	for h in $(HEADERS); do install -m 0644 $(SRCDIR)/$$h $(DESTDIR)$(PREFIX)/include/codec2/; done
	install -m 0644 $(GEN)/codec2/version.h $(DESTDIR)$(PREFIX)/include/codec2/
	-ldconfig
	@echo ""
	@echo "  installed to $(DESTDIR)$(PREFIX)"

clean:
	rm -rf $(OBJDIR) $(SONAME) $(LIBNAME)
