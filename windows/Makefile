# Ubuntu bootstrap compiler builds ICK. All Windows C compile and link
# commands use that ICK frontend plus the distribution's MinGW runtime.
ROOT := $(CURDIR)
TARGET := x86_64-w64-mingw32
STAGE := $(ROOT)/_stage
OUT := $(ROOT)/_out
ICK := $(STAGE)/bin/$(TARGET)-gcc
RUNTIME := $(firstword $(wildcard /usr/lib/gcc/$(TARGET)/*-posix))
CCWIN = $(ICK) -B$(ROOT)/_crt/ -B/usr/$(TARGET)/lib/ -isystem /usr/$(TARGET)/include -L$(RUNTIME) -L/usr/$(TARGET)/lib -static -s
JOBS ?= 4
export LC_ALL := C.UTF-8

.PHONY: dependencies qualify mujs micropython
dependencies:
	$(MAKE) -f _aici/ick-host/Makefile dependencies ICK_BUILD=$(ROOT)/_build
	$(MAKE) -f _aici/ick-host/Makefile extra-packages ICK_BUILD=$(ROOT)/_build PACKAGES='gcc-mingw-w64-x86-64-posix binutils-mingw-w64-x86-64'

$(ICK):
	test "$$(git -C _ick rev-parse HEAD)" = 702ccba5bc45e20e48164c7423ef85e1b5457273
	test -e "$(RUNTIME)/libgcc.a"
	sh _ick/ick/materialize.sh _ick/gcc "$(ROOT)/_source" > _build/materialize.log
	mkdir -p _build/objects
	cd _build/objects && CFLAGS='-O1 -g0' CXXFLAGS='-O1 -g0' $(ROOT)/_source/configure --target=$(TARGET) --prefix=$(STAGE) --enable-languages=c --disable-bootstrap --disable-multilib --disable-nls --disable-shared --disable-libsanitizer --disable-libquadmath --disable-libgomp --without-isl --without-zstd --enable-threads=posix --with-as=/usr/bin/$(TARGET)-as --with-ld=/usr/bin/$(TARGET)-ld --with-sysroot=/usr/$(TARGET) --with-native-system-header-dir=/include
	$(MAKE) -C _build/objects -j$(JOBS) all-gcc > _build/compiler.log
	$(MAKE) -C _build/objects install-gcc >> _build/compiler.log

compiler: $(ICK)

qualify: $(ICK)
	mkdir -p _crt
	cp -L $(RUNTIME)/*.o _crt/
	test -e _crt/crtbegin.o
	test -e _crt/crtend.o
	case "$$($(CCWIN) -print-prog-name=cc1)" in "$(STAGE)"/*) : ;; *) exit 1 ;; esac
	$(CCWIN) --version
	test "$$($(ICK) -dumpmachine)" = $(TARGET)
	mkdir -p $(OUT)
	$(CCWIN) -std=c17 -O2 _aici/ick-host/assignment-arrow.c -o $(OUT)/ick-glyphs.exe
	$(TARGET)-objdump -f $(OUT)/ick-glyphs.exe | grep 'file format pei-x86-64'
	$(TARGET)-objdump -p $(OUT)/ick-glyphs.exe | grep 'DLL Name:'
	sha256sum $(ICK) "$$($(ICK) -print-prog-name=cc1)" > $(OUT)/compiler.sha256
	dpkg-query -W gcc-mingw-w64-x86-64-posix mingw-w64-x86-64-dev binutils-mingw-w64-x86-64 > $(OUT)/runtime.tsv
	printf '%s\n' '702ccba5bc45e20e48164c7423ef85e1b5457273' > $(OUT)/ick-revision.txt

mujs:
	$(MAKE) -C _mujs -o utfdata.h -o astnames.h -o opnames.h -o one.c CC="$(CCWIN)" HAVE_READLINE=no build/release/mujs build/release/mujs-pp
	cp _mujs/build/release/*.exe $(OUT)/
	$(TARGET)-objdump -f $(OUT)/mujs.exe | grep 'file format pei-x86-64'

micropython:
	git -C _micropython submodule update --init --depth 1 lib/micropython-lib
	$(MAKE) -C _micropython/mpy-cross -j$(JOBS)
	$(MAKE) -C _micropython/ports/windows -j$(JOBS) CROSS_COMPILE=$(TARGET)- CC="$(CCWIN)" LD="$(CCWIN)" MICROPY_USE_READLINE=0 CFLAGS_EXTRA=-Wno-error
	cp _micropython/ports/windows/build-standard/micropython.exe $(OUT)/
	$(TARGET)-objdump -f $(OUT)/micropython.exe | grep 'file format pei-x86-64'
