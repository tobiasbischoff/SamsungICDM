APP := build/SamsungICDM.app
C := $(APP)/Contents
BIN := $(C)/MacOS/SamsungICDM
.PHONY: all test
all: $(BIN)
$(BIN): module.m Info.plist DeviceMatchingInfo.plist Makefile
	mkdir -p $(C)/MacOS $(C)/Resources
	plutil -lint Info.plist DeviceMatchingInfo.plist
	cp Info.plist $(C)/
	cp DeviceMatchingInfo.plist $(C)/Resources/
	clang -arch arm64 -Wall -Werror -O2 -fobjc-arc module.m -framework Foundation -framework ICADevices -framework CoreFoundation -o $@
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
