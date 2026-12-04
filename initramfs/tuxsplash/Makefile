# tuxsplash -- TuxRoot framebuffer boot-splash animator
CC      ?= gcc
CFLAGS  ?= -O2 -Wall -Wextra
LDFLAGS ?= -static

all: tuxsplash

tuxsplash: tuxsplash.c
	$(CC) $(CFLAGS) $(LDFLAGS) -o $@ $<

install: tuxsplash
	install -Dm755 tuxsplash $(DESTDIR)/usr/bin/tuxsplash

clean:
	rm -f tuxsplash

.PHONY: all install clean
