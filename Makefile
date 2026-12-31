SHELL := /bin/bash
BIN = dist/HMH AudioSync.app
SWIFT = swiftc -module-cache-path .build/modules -target arm64-apple-macosx14.2 -import-objc-header Sources/Render.h
CXXFLAGS = -std=c++20 -Wall -Wextra -O2 -mmacosx-version-min=14.2
AUDIO = Sources/SystemOutput.swift Sources/AppAudio.swift Sources/Devices.swift Sources/PhoneServer.swift Sources/Group.swift Sources/Engine.swift .build/Render.o
SOURCES = $(wildcard Sources/*.swift)
.PHONY: app check
app: .build/AudioSync .build/AudioSync.icns Resources/Info.plist Resources/Guide-BN.html
	mkdir -p "$(BIN)/Contents/MacOS" "$(BIN)/Contents/Resources"
	cp .build/AudioSync "$(BIN)/Contents/MacOS/"
	cp Resources/Info.plist "$(BIN)/Contents/"
	cp .build/AudioSync.icns Resources/Guide-BN.html "$(BIN)/Contents/Resources/"
	codesign --force --sign - --identifier site.howlader.AudioSync "$(BIN)"
	codesign --verify --strict "$(BIN)"
.build:
	mkdir -p .build
.build/Render.o: Sources/Render.cpp Sources/Render.h Sources/DSP.hpp | .build
	clang++ $(CXXFLAGS) -c $< -o $@
.build/probe: $(AUDIO) Tools/Probe.swift
	$(SWIFT) $^ -lc++ -o $@
.build/routecheck: $(AUDIO) Tools/RouteCheck.swift
	$(SWIFT) $^ -lc++ -o $@
.build/AudioSync: $(SOURCES) .build/Render.o
	$(SWIFT) -O $^ -lc++ -o $@
.build/rendertests: Tests/RenderTests.cpp Sources/Render.cpp Sources/Render.h Sources/DSP.hpp | .build
	clang++ $(CXXFLAGS) $< -framework CoreAudio -o $@
.build/signaltests: Tests/SignalTests.swift Sources/Mix.swift Sources/Calibration.swift $(AUDIO)
	$(SWIFT) -O $^ -lc++ -o $@
.build/routingtests: Tests/RoutingTests.swift Sources/MacVolume.swift Sources/Controller.swift Sources/Mix.swift Sources/Calibration.swift $(AUDIO)
	$(SWIFT) -O $^ -lc++ -o $@
.build/dsptests: Tests/DSPTests.cpp Sources/Render.cpp Sources/Render.h Sources/DSP.hpp | .build
	clang++ $(CXXFLAGS) $< -framework CoreAudio -o $@
.build/destinations: Tests/DestinationTests.cpp Sources/Render.cpp Sources/Render.h Sources/DSP.hpp | .build
	clang++ $(CXXFLAGS) $< -framework CoreAudio -o $@
check: .build/rendertests .build/signaltests .build/routingtests .build/dsptests .build/destinations
	.build/destinations
	.build/dsptests
	.build/rendertests
	.build/signaltests
	.build/routingtests
.build/AudioSync.icns: Tools/Icon.swift | .build
	swift -module-cache-path .build/modules $<
	iconutil -c icns .build/AudioSync.iconset -o $@

.build/tapcheck: Tools/TapCheck.swift Tools/CheckRender.cpp Tools/CheckRender.h Sources/AppAudio.swift Sources/Mix.swift Sources/SystemOutput.swift Sources/Devices.swift Sources/PhoneServer.swift Sources/Group.swift Sources/Render.cpp Sources/Render.h Sources/DSP.hpp | .build
	clang++ $(CXXFLAGS) -c Tools/CheckRender.cpp -o .build/CheckRender.o
	swiftc -module-cache-path .build/modules -target arm64-apple-macosx14.2 -import-objc-header Tools/CheckRender.h Sources/AppAudio.swift Sources/Mix.swift Sources/SystemOutput.swift Sources/Devices.swift Sources/PhoneServer.swift Sources/Group.swift Tools/TapCheck.swift .build/CheckRender.o -lc++ -o $@

.build/systemcheck: Sources/Devices.swift Sources/PhoneServer.swift Sources/SystemOutput.swift Tools/SystemCheck.swift | .build
	swiftc -module-cache-path .build/modules -target arm64-apple-macosx14.2 $^ -o $@

DRIVER = .build/HMHAudioSync.driver
.PHONY: driver
driver: $(DRIVER)/Contents/MacOS/HMHAudioSync
	codesign --verify --strict "$(DRIVER)"
$(DRIVER)/Contents/MacOS/HMHAudioSync: Driver/AudioSync.cpp Driver/Info.plist | .build
	mkdir -p "$(DRIVER)/Contents/MacOS"
	plutil -lint Driver/Info.plist
	cp Driver/Info.plist "$(DRIVER)/Contents/"
	clang++ $(CXXFLAGS) -fvisibility=hidden -bundle $< -framework CoreFoundation -framework CoreAudio -o "$@"
	codesign --force --sign - "$(DRIVER)"

.build/DriverHost.o: Tests/DriverHost.cpp Tests/DriverHost.h Sources/Render.h | .build
	clang++ $(CXXFLAGS) -c $< -o $@
.build/nativetests: Tests/NativeTests.swift Sources/MacVolume.swift Sources/Controller.swift Sources/Mix.swift Sources/Calibration.swift $(AUDIO) .build/DriverHost.o
	swiftc -module-cache-path .build/modules -target arm64-apple-macosx14.2 -import-objc-header Tests/DriverHost.h $^ -lc++ -o $@
.PHONY: nativecheck
nativecheck: driver .build/nativetests
	.build/nativetests "$(DRIVER)"
check: nativecheck

.PHONY: driverpkg
driverpkg: nativecheck Driver/Components.plist
	mkdir -p .build/driver-root
	ditto "$(DRIVER)" .build/driver-root/HMHAudioSync.driver
	pkgbuild --root .build/driver-root --component-plist Driver/Components.plist --install-location /Library/Audio/Plug-Ins/HAL --identifier site.howlader.AudioSync.Driver.pkg --version 1.0 --ownership recommended .build/HMH-AudioSync-Driver.pkg

.PHONY: phonecheck
phonecheck: .build/phonetests
	mkdir -p .build/phoneclasses
	javac --release 11 -d .build/phoneclasses Android/src/site/howlader/receive/Wire.java Android/tests/PairTest.java
	.build/phonetests
.build/phonetests: Tests/PhoneTests.swift Sources/Mix.swift $(AUDIO)
	$(SWIFT) $^ -lc++ -o $@

.PHONY: discoverycheck
discoverycheck: .build/discoverytests
	.build/discoverytests
.build/discoverytests: Tests/DiscoveryTests.swift Sources/Devices.swift Sources/SystemOutput.swift Sources/PhoneServer.swift | .build
	swiftc -module-cache-path .build/modules -target arm64-apple-macosx14.2 $^ -o $@

.PHONY: receivercheck
receivercheck: | .build
	mkdir -p .build/phoneclasses
	javac --release 11 -d .build/phoneclasses Android/src/site/howlader/receive/PcmPump.java Android/tests/PcmPumpTest.java
	java -cp .build/phoneclasses site.howlader.receive.PcmPumpTest
