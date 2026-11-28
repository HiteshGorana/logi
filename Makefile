CC = clang
CFLAGS = -std=c11 -Wall -Wextra -Os -flto=thin -Isrc
LDFLAGS = -flto=thin -framework IOKit -framework CoreFoundation -framework CoreGraphics -framework ApplicationServices -lobjc -lpthread -Wl,-dead_strip

BUILD_DIR = build
SIGN_ID ?= Logid-C Dev
BUNDLE_ID = com.logid-c.agent
SRCS = src/main.c src/hid_transport.c src/hidpp.c src/mx_master.c src/mx_keys.c src/config.c src/inject.c src/reprog.c src/tui.c src/tile.c src/trackpad.c src/log.c src/overlay.c src/bsp.c src/menubar.c
OBJS = $(patsubst src/%.c,$(BUILD_DIR)/%.o,$(SRCS))
TARGET = $(BUILD_DIR)/logid
GUI_BIN = gui/.build/release/LogidSettings
ICON_ICNS = $(BUILD_DIR)/AppIcon.icns
APP_BUNDLE = $(BUILD_DIR)/Logid.app

.PHONY: all app clean install uninstall install-app uninstall-app

all: $(TARGET)

$(ICON_ICNS): scripts/make_icon.swift | $(BUILD_DIR)
	swift scripts/make_icon.swift $@

app: $(TARGET) $(ICON_ICNS)
	cd gui && swift build -c release
	rm -rf $(APP_BUNDLE)
	mkdir -p $(APP_BUNDLE)/Contents/MacOS $(APP_BUNDLE)/Contents/Resources
	cp $(TARGET) $(APP_BUNDLE)/Contents/MacOS/logid
	cp $(GUI_BIN) $(APP_BUNDLE)/Contents/MacOS/LogidSettings
	cp Info.plist $(APP_BUNDLE)/Contents/Info.plist
	cp config.ini.example $(APP_BUNDLE)/Contents/Resources/config.ini.example
	cp $(ICON_ICNS) $(APP_BUNDLE)/Contents/Resources/AppIcon.icns
	@if security find-identity -p codesigning | grep -q "$(SIGN_ID)"; then \
		codesign --force --sign "$(SIGN_ID)" --identifier "$(BUNDLE_ID)" $(APP_BUNDLE)/Contents/MacOS/logid; \
		codesign --force --deep --sign "$(SIGN_ID)" --identifier "$(BUNDLE_ID)" $(APP_BUNDLE); \
	else \
		codesign --force --sign - --identifier "$(BUNDLE_ID)" $(APP_BUNDLE)/Contents/MacOS/logid; \
		codesign --force --deep --sign - --identifier "$(BUNDLE_ID)" $(APP_BUNDLE); \
	fi

$(BUILD_DIR):
	mkdir -p $(BUILD_DIR)

$(TARGET): $(OBJS)
	$(CC) $(CFLAGS) -o $@ $(OBJS) $(LDFLAGS)
	strip -x $@
	@if security find-identity -p codesigning | grep -q "$(SIGN_ID)"; then \
		codesign --force --sign "$(SIGN_ID)" --identifier "$(BUNDLE_ID)" $@; \
	fi

$(BUILD_DIR)/%.o: src/%.c $(wildcard src/*.h) | $(BUILD_DIR)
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

install-app: app
	rm -rf /Applications/Logid.app
	cp -R $(APP_BUNDLE) /Applications/Logid.app
	ln -sf /Applications/Logid.app/Contents/MacOS/logid /usr/local/bin/logid
	mkdir -p $(HOME)/.config/logid-c $(HOME)/Library/LaunchAgents
	@if [ ! -f $(HOME)/.config/logid-c/config.ini ]; then cp config.ini.example $(HOME)/.config/logid-c/config.ini; fi
	sed 's|/usr/local/bin/logid|/Applications/Logid.app/Contents/MacOS/logid|' com.logid-c.agent.plist > $(HOME)/Library/LaunchAgents/com.logid-c.agent.plist
	launchctl unload $(HOME)/Library/LaunchAgents/com.logid-c.agent.plist 2>/dev/null || true
	launchctl load $(HOME)/Library/LaunchAgents/com.logid-c.agent.plist

uninstall-app:
	launchctl unload $(HOME)/Library/LaunchAgents/com.logid-c.agent.plist 2>/dev/null || true
	rm -rf /Applications/Logid.app $(HOME)/Library/LaunchAgents/com.logid-c.agent.plist /usr/local/bin/logid

clean:
	rm -rf $(BUILD_DIR)
