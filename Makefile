.DELETE_ON_ERROR:
.PHONY: build archive source-archive

swift_sources := $(sort $(wildcard Sources/LingoTip/*.swift))
swift_tests := $(sort $(wildcard Tests/LingoTipTests/*.swift))

build: .build/lingotip

archive: .build/lingotip-macos.zip

source-archive: .build/lingotip-source.zip

.build/lingotip-source.zip: Package.swift $(swift_sources) $(swift_tests) Makefile
	mkdir -p $(@D)
	zip -q - Package.swift $(swift_sources) $(swift_tests) > $@

.build/lingotip-macos.zip: .build/lingotip
	zip -q -j - $< > $@

.build/lingotip: .build/arm64/lingotip .build/x86_64/lingotip
	xcrun lipo -create $^ -output $@
	codesign --force --sign - $@

.build/%/lingotip: $(swift_sources) Makefile
	mkdir -p $(@D)
	xcrun swiftc -O -target $*-apple-macosx11.0 -module-cache-path .build/module-cache -o $@ $(swift_sources)
