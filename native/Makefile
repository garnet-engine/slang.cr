SLANG := vendor/slang-$(shell cat SLANG_VERSION)
ifeq ($(OS),Windows_NT)
# Crystal on Windows links with MSVC's link.exe and the dynamic CRT, so build
# the shim with cl.exe (from a Developer Command Prompt or vcvars). Options
# use the dash form so MSYS make does not rewrite them as paths.
all: garnet-slang.lib
$(SLANG)/include/slang.h: SLANG_VERSION fetch.sh
	sh ./fetch.sh
shim.obj: shim.cpp garnet_slang.h $(SLANG)/include/slang.h
	cl -nologo -O2 -std:c++17 -EHsc -MD -I$(SLANG)/include -c shim.cpp -Foshim.obj
garnet-slang.lib: shim.obj
	lib -nologo -OUT:$@ $^
clean:
	rm -f shim.obj garnet-slang.lib
else
CXX ?= c++
CXXFLAGS ?= -O2 -std=c++17 -fPIC
AR ?= ar
all: libgarnet-slang.a
$(SLANG)/include/slang.h: SLANG_VERSION fetch.sh
	./fetch.sh
shim.o: shim.cpp garnet_slang.h $(SLANG)/include/slang.h
	$(CXX) $(CXXFLAGS) -I$(SLANG)/include -c shim.cpp -o $@
libgarnet-slang.a: shim.o
	$(AR) rcs $@ $^
clean:
	rm -f shim.o libgarnet-slang.a
endif
.PHONY: all clean
