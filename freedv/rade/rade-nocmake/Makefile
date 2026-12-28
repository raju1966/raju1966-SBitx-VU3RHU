# =====================================================================
#  RADE (V1 and V2) for the sBitx WITHOUT cmake and WITHOUT a download.
#
#  RADE's own build needs cmake 3.16 or newer (Buster has 3.13) and
#  downloads Opus while it configures. This builds the same thing from
#  the sources bundled beside it, with nothing but gcc and make:
#
#    1. Opus 1.6.1 from opus-1.6.1.tar.gz (its release tarball already
#       carries configure and the neural-network model data), patched as
#       RADE's cmake patches it, and configured as RADE configures it.
#    2. The RADE library objects, compiled with RADE's own flags.
#    3. libradex.so -- the radio's wrapper (../radex.c), RADE and Opus in
#       one file, so it has no other library to find at run time.
#    4. rade_loopback, which runs speech through libradex.so and back, V1
#       and V2, and times it on this Pi.
#
#      make RADE_SRC=<rade_c dir> OPUS_TGZ=<opus-1.6.1.tar.gz>
# =====================================================================

RADE_SRC ?= $(HOME)/rade_c
OPUS_TGZ ?= ../opus-1.6.1.tar.gz
B        ?= build
CC       ?= gcc
OPT      ?= -O3 -DNDEBUG
OPUS_HOST ?=

OPUS     = $(B)/opus-1.6.1
OPUSLIB  = $(OPUS)/.libs/libopus.a
S        = $(RADE_SRC)/src

RADE_SRCS = rade_api.c rade_speech.c rade_enc.c rade_dec.c rade_enc_data.c rade_dec_data.c \
            rade_dsp.c rade_ofdm.c rade_bpf.c rade_acq.c rade_tx.c rade_rx.c \
            rade_enc_v2.c rade_dec_v2.c rade_sync.c rade_enc_v2_data.c rade_dec_v2_data.c rade_sync_data.c \
            rade_v2_ofdm.c rade_tx_v2.c rade_rx_v2.c
RADE_OBJS = $(addprefix $(B)/rade/,$(RADE_SRCS:.c=.o))

# the include order RADE's cmake gives: Opus first, then RADE's own src
INC = -I$(OPUS)/dnn -I$(OPUS)/celt -I$(OPUS)/include -I$(OPUS) -I$(S)
CF  = -std=gnu11 $(OPT) -fPIC -DHAVE_CONFIG_H $(INC)

.PHONY: all clean
all: $(B)/libradex.so $(B)/rade_loopback
	@echo "  built $(B)/libradex.so"

$(OPUS)/configure: $(OPUS_TGZ)
	mkdir -p $(B)
	tar xzf $(OPUS_TGZ) -C $(B)
	# RADE V2's decoder needs a bigger conv scratch buffer than Opus's own models
	sed -i 's|^#define MAX_CONV_INPUTS_ALL .*|#define MAX_CONV_INPUTS_ALL 2048|' $(OPUS)/dnn/nnet.c
	grep -q '^#define MAX_CONV_INPUTS_ALL 2048' $(OPUS)/dnn/nnet.c
	touch $@

$(OPUSLIB): $(OPUS)/configure
	cd $(OPUS) && ./configure --disable-maintainer-mode --with-pic --enable-osce --enable-dred \
	    --disable-shared --disable-doc --disable-extra-programs $(OPUS_HOST) CC="$(CC)" CFLAGS="$(OPT)" >configure.out
	$(MAKE) -C $(OPUS)

# rade_speech.c needs Opus's SILK headers too (for OSCE), as in RADE's cmake
$(B)/rade/rade_speech.o: CF += -I$(OPUS)/silk

$(B)/rade/%.o: $(S)/%.c $(OPUSLIB)
	@mkdir -p $(B)/rade
	@echo "  CC  $<"
	@$(CC) $(CF) -DIS_BUILDING_RADE_API=1 -c $< -o $@

$(B)/libradex.so: ../radex.c $(RADE_OBJS) $(OPUSLIB)
	$(CC) $(CF) -shared -Wl,-Bsymbolic -DHAVE_RADEX ../radex.c $(RADE_OBJS) $(OPUSLIB) -lm -o $@

$(B)/rade_loopback: rade_loopback.c
	$(CC) -O2 $< -ldl -lm -o $@

clean:
	rm -rf $(B)
