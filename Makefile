# Build Portgas.app from source. `make` is all you need.

APP      := build/Portgas.app
CONFIG   := release
# One binary for Apple Silicon and Intel Macs.
ARCHS    := --arch arm64 --arch x86_64
# Command Line Tools ship the swift-testing macros outside the default plugin path.
TESTING_PLUGINS := $(shell xcode-select -p)/usr/lib/swift/host/plugins/testing
TEST_FLAGS := $(if $(wildcard $(TESTING_PLUGINS)),-Xswiftc -plugin-path -Xswiftc $(TESTING_PLUGINS),)

.PHONY: app test install run dmg release clean

app:
	swift build -c $(CONFIG) $(ARCHS) --product Portgas
	rm -rf $(APP)
	mkdir -p $(APP)/Contents/MacOS $(APP)/Contents/Resources
	cp "$$(swift build -c $(CONFIG) $(ARCHS) --show-bin-path)/Portgas" $(APP)/Contents/MacOS/Portgas
	# Symbols are only for debugging; stripping them halves the binary. Before signing, which covers it.
	strip $(APP)/Contents/MacOS/Portgas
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

# Portgas.dmg: the app, an Applications link, the flame background and a flame drive icon (see dmg/settings.py).
# dmgbuild is installed into build/ the first time, so nothing global changes.
DMG     := build/Portgas.dmg
DMGENV  := build/dmgenv

dmg: app
	test -x $(DMGENV)/bin/dmgbuild || (python3 -m venv $(DMGENV) && $(DMGENV)/bin/pip install --quiet dmgbuild)
	swift dmg/render-background.swift dmg/background-source.png dmg/arrow.png build/dmg
	tiffutil -cathidpicheck build/dmg/background.png build/dmg/background@2x.png -out build/dmg/background.tiff
	rm -rf build/dmg/DriveIcon.iconset
	swift dmg/render-drive-icon.swift dmg/background-source.png build/dmg/DriveIcon.iconset
	iconutil -c icns build/dmg/DriveIcon.iconset -o build/dmg/DriveIcon.icns
	rm -f $(DMG)
	$(DMGENV)/bin/dmgbuild -s dmg/settings.py "Portgas" $(DMG)
	@echo "Built $(DMG)"

# The two files to upload to a GitHub release: the DMG named with its version, and its checksum.
VERSION := $(shell /usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Resources/Info.plist)

release: dmg
	cp $(DMG) build/Portgas-$(VERSION).dmg
	cd build && shasum -a 256 Portgas-$(VERSION).dmg > Portgas-$(VERSION).dmg.sha256
	@echo "Built build/Portgas-$(VERSION).dmg and build/Portgas-$(VERSION).dmg.sha256"

clean:
	rm -rf .build build
