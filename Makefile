APP := build/SamsungICDM.app
C := $(APP)/Contents
BIN := $(C)/MacOS/SamsungICDM
.PHONY: all test
all: $(BIN)
$(BIN): module.m image.m m2070.c m2070.h hardware.inc Info.plist DeviceInfo.plist DeviceMatchingInfo.plist Makefile
	mkdir -p $(C)/MacOS $(C)/Resources
	plutil -lint Info.plist DeviceInfo.plist DeviceMatchingInfo.plist
	cp Info.plist $(C)/
	cp DeviceInfo.plist DeviceMatchingInfo.plist $(C)/Resources/
	clang -arch arm64 -Wall -Werror -O2 -fobjc-arc module.m image.m m2070.c -framework ImageIO -framework CoreGraphics -framework Foundation -framework ICADevices -framework CoreFoundation -o $@
	xattr -cr $(APP)
	codesign --force -s - $(APP)
test: all build/transport-test
	build/transport-test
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

build/probe: m2070.c m2070.h probe.c
	mkdir -p build
	clang -arch arm64 -Wall -Werror -O2 m2070.c probe.c -framework CoreGraphics -o $@

REAL := build/M2070Network.app
R := $(REAL)/Contents
RBIN := $(R)/MacOS/M2070Network
.PHONY: driver pkg
driver: $(RBIN)
	codesign --verify --strict $(REAL)
$(RBIN): module.m image.m m2070.c m2070.h hardware.inc Info.plist DeviceInfo.plist DeviceMatchingInfo.plist Makefile
	mkdir -p $(R)/MacOS $(R)/Resources
	sed -e 's/SamsungICDM Test/M2070 Network/g' -e 's/SamsungICDM/M2070Network/g' \
	    -e 's/local.samsungicdm.test/local.samsungicdm.m2070/g' \
	    -e 's/<string>1<\//<string>3<\//' -e 's/0.1.0/3.0.0/' Info.plist > $(R)/Info.plist
	sed 's/Virtual M2070/Samsung M2070 Series/g' DeviceInfo.plist > $(R)/Resources/DeviceInfo.plist
	sed -e 's/Virtual M2070/M2070 Series/g' -e 's/SamsungICDM Test/Samsung/g' DeviceMatchingInfo.plist > $(R)/Resources/DeviceMatchingInfo.plist
	plutil -lint $(R)/Info.plist $(R)/Resources/*.plist
	clang -arch arm64 -DPHYSICAL -Wall -Werror -O2 -fobjc-arc module.m image.m m2070.c -framework ImageIO -framework CoreGraphics -framework Foundation -framework ICADevices -o $@
	xattr -cr $(REAL)
	codesign --force -s - $(REAL)
pkg: test driver
	sh package.sh --driver

build/client: client.m
	mkdir -p build
	clang -arch arm64 -Wall -Werror -O2 -fobjc-arc client.m -framework ImageIO -framework CoreGraphics -framework Foundation -framework ImageCaptureCore -o $@

build/transport-test: transport-test.c m2070.c m2070.h
	mkdir -p build
	clang -arch arm64 -Wall -Werror -O2 transport-test.c -framework CoreGraphics -o $@
