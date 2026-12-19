APP := build/SamsungICDM.app
C := $(APP)/Contents
BIN := $(C)/MacOS/SamsungICDM
.PHONY: all test
all: $(BIN)
$(BIN): module.m image.m Info.plist DeviceInfo.plist DeviceMatchingInfo.plist Makefile
	mkdir -p $(C)/MacOS $(C)/Resources
	plutil -lint Info.plist DeviceInfo.plist DeviceMatchingInfo.plist
	cp Info.plist $(C)/
	cp DeviceInfo.plist DeviceMatchingInfo.plist $(C)/Resources/
	clang -arch arm64 -Wall -Werror -O2 -fobjc-arc module.m image.m -framework ImageIO -framework CoreGraphics -framework Foundation -framework ICADevices -framework CoreFoundation -o $@
	xattr -cr $(APP)
	codesign --force -s - $(APP)
test: all
	xattr -dr com.apple.FinderInfo $(APP) 2>/dev/null || true
	codesign --verify --strict $(APP)
	$(BIN) --test build/page.pgm
	file $(BIN) build/page.pgm

.PHONY: discover
discover: build/discover
	./build/discover
build/discover: discover.m
	mkdir -p build
	clang -arch arm64 -fobjc-arc -Wall -Werror discover.m -framework Foundation -o $@

build/virtual: virtual.m
	mkdir -p build
	clang -arch arm64 -fobjc-arc -Wall -Werror $< -framework Foundation -framework ImageCaptureCore -o $@

.PHONY: test-pkg
test-pkg: test
	sh package.sh
