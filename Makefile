.DELETE_ON_ERROR:
.PHONY: build archive source-archive app-archive

swift_sources := $(sort $(wildcard Sources/LingoTip/*.swift))
swift_tests := $(sort $(wildcard Tests/LingoTipTests/*.swift))
app_bundle := .build/distribution/LingoTip.app
app_archive := .build/LingoTip.app.zip
app_icon := .build/distribution/LingoTip.icns
SWIFTC ?= xcrun swiftc
APP_SIGN_IDENTITY ?= -

build: .build/lingotip

archive: .build/lingotip-macos.zip

source-archive: .build/lingotip-source.zip

.build/lingotip-source.zip: README.md Makefile Package.swift macOS/Info.plist macOS/LingoTipIcon.png $(swift_sources) $(swift_tests)
	mkdir -p $(@D)
	zip -q - $^ > $@

.build/lingotip-macos.zip: .build/lingotip
	zip -q -j - $< > $@

.build/lingotip: .build/arm64/lingotip .build/x86_64/lingotip
	xcrun lipo -create $^ -output $@
	codesign --force --sign - $@

.build/%/lingotip: $(swift_sources) Makefile
	mkdir -p $(@D)
	xcrun swiftc -O -target $*-apple-macosx11.0 -module-cache-path .build/module-cache -o $@ $(swift_sources)

.build/distribution/%/LingoTip: $(swift_sources) Makefile
	mkdir -p $(@D)
	$(SWIFTC) -O -D LINGOTIP_DISTRIBUTION -target $*-apple-macosx15.0 $(if $(SDKROOT),-sdk "$(SDKROOT)") -module-cache-path .build/distribution/module-cache -o $@ $(swift_sources)

$(app_icon): macOS/LingoTipIcon.png Makefile
	mkdir -p .build/distribution/LingoTip.iconset
	set -e; for size in 16 32 128 256 512; do \
		retina=$$((size * 2)); \
		sips -z $$size $$size $< --out ".build/distribution/LingoTip.iconset/icon_$${size}x$${size}.png" >/dev/null; \
		sips -z $$retina $$retina $< --out ".build/distribution/LingoTip.iconset/icon_$${size}x$${size}@2x.png" >/dev/null; \
	done
	iconutil -c icns .build/distribution/LingoTip.iconset -o $@

app-archive: .build/distribution/arm64/LingoTip .build/distribution/x86_64/LingoTip $(app_icon) macOS/Info.plist Makefile
	mkdir -p "$(app_bundle)/Contents/MacOS" "$(app_bundle)/Contents/Resources"
	install -m 644 macOS/Info.plist "$(app_bundle)/Contents/Info.plist"
	install -m 644 "$(app_icon)" "$(app_bundle)/Contents/Resources/LingoTip.icns"
	xcrun lipo -create $(wordlist 1,2,$^) -output "$(app_bundle)/Contents/MacOS/LingoTip"
	codesign --force --sign "$(APP_SIGN_IDENTITY)" $(if $(filter -,$(APP_SIGN_IDENTITY)),--timestamp=none,--timestamp --options runtime) "$(app_bundle)"
	codesign --verify --strict --all-architectures "$(app_bundle)"
	ditto -c -k --sequesterRsrc --keepParent "$(app_bundle)" "$(app_archive).tmp"
	mv -f "$(app_archive).tmp" "$(app_archive)"
