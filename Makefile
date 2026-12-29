TOOLCHAIN ?= $(abspath ../toolchain)
SDK       ?= $(TOOLCHAIN)/iPhoneOS8.4.sdk
LD64      ?= $(TOOLCHAIN)/bin/ld64-242
CC        := xcrun clang

TARGET    := -target armv7-apple-ios8.0 -isysroot $(SDK)
NAME      := ATVBrowser
BUNDLE    := build/$(NAME).frappliance

SRCS      := $(wildcard Kit/*/*.m App/*/*.m)
HDRS      := $(wildcard Kit/*/*.h App/*/*.h)
RESOURCES := $(wildcard App/Resources/*.lproj/*)
OBJS      := $(patsubst %.m,build/obj/%.o,$(SRCS))
INCLUDES  := $(addprefix -I,$(sort $(dir $(HDRS))))

CFLAGS    := $(TARGET) -fobjc-arc -Os -Wall -Wno-unused-function $(INCLUDES)

LDFLAGS   := $(TARGET) -mlinker-version=242 -fuse-ld=$(LD64) -bundle -Wl,-w \
             -framework Foundation \
             -framework UIKit \
             -framework QuartzCore \
             -framework CoreGraphics \
             -framework CoreMedia \
             -framework AVFoundation

all: $(BUNDLE)/$(NAME)

build/obj/%.o: %.m $(HDRS)
	@mkdir -p $(dir $@)
	$(CC) $(CFLAGS) -c $< -o $@

$(BUNDLE)/$(NAME): $(OBJS) App/Resources/Info.plist $(RESOURCES)
	@mkdir -p $(BUNDLE)
	$(CC) $(LDFLAGS) $(OBJS) -o $@
	ldid -S $@
	cp App/Resources/Info.plist $(BUNDLE)/Info.plist
	cp -R App/Resources/*.lproj $(BUNDLE)/
	cp App/Resources/Browser.png $(BUNDLE)/TopRowIcon.png
	cp App/Resources/Browser.png $(BUNDLE)/AppIcon.png
	cp App/Resources/Browser.png $(BUNDLE)/Preview.png

clean:
	rm -rf build

.PHONY: all clean
