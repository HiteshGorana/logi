CC = clang
CFLAGS = -std=c11 -Wall -Wextra -O2 -Isrc
LDFLAGS = -framework IOKit -framework CoreFoundation -framework CoreGraphics -framework ApplicationServices -framework AppKit -framework QuartzCore -lobjc -lpthread

BUILD_DIR = build
SIGN_ID ?= Logid-C Dev
BUNDLE_ID = com.logid-c.agent
SRCS = src/main.c src/hid_transport.c src/hidpp.c src/mx_master.c src/mx_keys.c src/config.c src/inject.c src/reprog.c src/tui.c src/tile.c src/trackpad.c src/log.c src/overlay.c
OBJS = $(patsubst src/%.c,$(BUILD_DIR)/%.o,$(SRCS))
TARGET = $(BUILD_DIR)/logid

.PHONY: all clean install uninstall

all: $(TARGET)

$(BUILD_DIR):
	mkdir -p $(BUILD_DIR)

$(TARGET): $(OBJS)
	$(CC) $(CFLAGS) -o $@ $(OBJS) $(LDFLAGS)
	@if security find-identity -p codesigning | grep -q "$(SIGN_ID)"; then \
		codesign --force --sign "$(SIGN_ID)" --identifier "$(BUNDLE_ID)" $@; \
	fi

$(BUILD_DIR)/%.o: src/%.c | $(BUILD_DIR)
	$(CC) $(CFLAGS) -c -o $@ $<

install: $(TARGET)
	install -m 755 $(TARGET) /usr/local/bin/logid
	mkdir -p $(HOME)/.config/logid-c $(HOME)/Library/LaunchAgents
	@if [ ! -f $(HOME)/.config/logid-c/config.ini ]; then cp config.ini.example $(HOME)/.config/logid-c/config.ini; fi
	cp com.logid-c.agent.plist $(HOME)/Library/LaunchAgents/com.logid-c.agent.plist
	launchctl unload $(HOME)/Library/LaunchAgents/com.logid-c.agent.plist 2>/dev/null || true
	launchctl load $(HOME)/Library/LaunchAgents/com.logid-c.agent.plist

uninstall:
	launchctl unload $(HOME)/Library/LaunchAgents/com.logid-c.agent.plist 2>/dev/null || true
	rm -f $(HOME)/Library/LaunchAgents/com.logid-c.agent.plist /usr/local/bin/logid

clean:
	rm -rf $(BUILD_DIR)
