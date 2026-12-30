# Build Portgas.app from source. `make` is all you need.

APP      := build/Portgas.app
CONFIG   := release
# Command Line Tools ship the swift-testing macros outside the default plugin path.
TESTING_PLUGINS := $(shell xcode-select -p)/usr/lib/swift/host/plugins/testing
TEST_FLAGS := $(if $(wildcard $(TESTING_PLUGINS)),-Xswiftc -plugin-path -Xswiftc $(TESTING_PLUGINS),)

.PHONY: app test install run clean

app:
	swift build -c $(CONFIG) --product Portgas
	rm -rf $(APP)
	mkdir -p $(APP)/Contents/MacOS $(APP)/Contents/Resources
	cp "$$(swift build -c $(CONFIG) --show-bin-path)/Portgas" $(APP)/Contents/MacOS/Portgas
	cp Resources/Info.plist $(APP)/Contents/Info.plist
	cp Resources/AppIcon.icns $(APP)/Contents/Resources/AppIcon.icns
	# Ad-hoc signature: Xcode's "Sign to Run Locally". No notarization.
	codesign --force --sign - --timestamp=none $(APP)
	@echo "Built $(APP). Drag it into /Applications, or run: make install"

test:
	swift test $(TEST_FLAGS)

install: app
	rm -rf /Applications/Portgas.app
	cp -R $(APP) /Applications/Portgas.app
	@echo "Installed /Applications/Portgas.app"

run: app
	open $(APP)

clean:
	rm -rf .build build
