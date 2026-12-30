# MaveGram — сборка на OS X 10.9 (Xcode 6.x / Command Line Tools) или новее.
#
#   make                         собрать build/MaveGram.app
#   make API_ID=123 API_HASH=abc вшить ключи API (иначе спросит при первом запуске)
#   make run                     собрать и запустить
#   make dmg                     сделать build/MaveGram.dmg
#
# libtdjson.dylib берётся из vendor/out/lib (её собирает scripts/build_tdlib.sh).

APP_NAME   = MaveGram
BUILD      = build
APP        = $(BUILD)/$(APP_NAME).app
MIN_OS    ?= 10.8
ARCH      ?= x86_64
CC        ?= clang
TDJSON    ?= vendor/out/lib/libtdjson.dylib

SDK       ?= $(shell xcrun --show-sdk-path 2>/dev/null)

CFLAGS  = -arch $(ARCH) -mmacosx-version-min=$(MIN_OS) -fobjc-arc -O2 -g \
          -Wall -Wno-unused-function -Wno-deprecated-declarations -ISources
LDFLAGS = -arch $(ARCH) -mmacosx-version-min=$(MIN_OS) -fobjc-arc \
          -framework Cocoa -framework ApplicationServices -framework AVFoundation -framework CoreMedia -framework QuartzCore -Wl,-dead_strip

ifneq ($(strip $(SDK)),)
CFLAGS  += -isysroot $(SDK)
LDFLAGS += -isysroot $(SDK)
endif

ifdef API_ID
CFLAGS += -DMG_DEFAULT_API_ID=$(API_ID) -DMG_DEFAULT_API_HASH='"$(API_HASH)"'
endif

SRCS    = $(wildcard Sources/*.m)
HEADERS = $(wildcard Sources/*.h)
OBJS    = $(patsubst Sources/%.m,$(BUILD)/obj/%.o,$(SRCS))

.PHONY: all app run clean dmg

all: app

app: $(APP)/Contents/MacOS/$(APP_NAME)
	@mkdir -p $(APP)/Contents/Resources $(APP)/Contents/Frameworks
	cp Resources/Info.plist $(APP)/Contents/Info.plist
	cp Resources/AppIcon.icns $(APP)/Contents/Resources/AppIcon.icns
	cp Resources/LoginLogo.png Resources/LoginLogo@2x.png $(APP)/Contents/Resources/
	cp -R Resources/en.lproj Resources/ru.lproj $(APP)/Contents/Resources/
	printf 'APPL????' > $(APP)/Contents/PkgInfo
	@if [ -f "$(TDJSON)" ]; then \
		cp "$(TDJSON)" $(APP)/Contents/Frameworks/libtdjson.dylib; \
		chmod u+w $(APP)/Contents/Frameworks/libtdjson.dylib; \
		bash scripts/bundle_dylibs.sh $(APP); \
	else \
		echo ""; \
		echo "ВНИМАНИЕ: $(TDJSON) не найдена — приложение соберётся, но без TDLib не запустится."; \
		echo "Сначала выполните: ./scripts/build_tdlib.sh"; \
		echo ""; \
	fi
	@for lib in libwebpdecoder libopus; do \
		if [ -f vendor/out/lib/$$lib.dylib ]; then \
			cp vendor/out/lib/$$lib.dylib $(APP)/Contents/Frameworks/$$lib.dylib; \
		else \
			echo "Нет vendor/out/lib/$$lib.dylib — стикеры/голосовые без него (scripts/build_codecs.sh)."; \
		fi; \
	done
	@touch $(APP)
	@echo "Готово: $(APP)"

$(APP)/Contents/MacOS/$(APP_NAME): $(OBJS)
	@mkdir -p $(dir $@)
	$(CC) $(LDFLAGS) $(OBJS) -o $@

$(BUILD)/obj/%.o: Sources/%.m $(HEADERS)
	@mkdir -p $(dir $@)
	$(CC) $(CFLAGS) -c $< -o $@

run: app
	open $(APP)

# Окно установки с фоном Resources/dmg-background.png (см. scripts/make_dmg.sh)
dmg: app
	APP_NAME=$(APP_NAME) bash scripts/make_dmg.sh

clean:
	rm -rf $(BUILD)
