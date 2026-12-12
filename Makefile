APP := build/CurrentTime.app
BIN := $(APP)/Contents/MacOS/CurrentTime

.PHONY: build run render icon test clean install

build:
	@bash tools/build.sh

run: build
	@open "$(APP)"

render: build
	@"$(BIN)" --render build/preview.png --render-about build/preview-about.png --render-glow build/preview-glow.png --render-screen-glow build/preview-screen-glow.png
	@echo "preview: build/preview.png build/preview-about.png build/preview-glow.png build/preview-screen-glow.png"

icon:
	@python3 tools/make_icon.py

test:
	@mkdir -p build
	@xcrun --sdk macosx clang -fobjc-arc -O2 -Wall -Wextra \
		-I src -x objective-c \
		tests/CTZonesTests.m src/CTZones.m \
		-framework Foundation -o build/CTZonesTests
	@./build/CTZonesTests

install: build
	@ditto "$(APP)" /Applications/CurrentTime.app
	@echo "installed: /Applications/CurrentTime.app"

clean:
	@rm -rf build src/CTBuildInfo.h .build-number
