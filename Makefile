SHELL := /bin/bash
BIN = dist/HMH AudioSync.app
SWIFT = swiftc -module-cache-path .build/modules -target arm64-apple-macosx14.2 -import-objc-header Sources/Render.h
CXXFLAGS = -std=c++20 -Wall -Wextra -O2 -mmacosx-version-min=14.2
AUDIO = Sources/SystemOutput.swift Sources/AppAudio.swift Sources/Devices.swift Sources/Group.swift Sources/Engine.swift .build/Render.o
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
.build/routingtests: Tests/RoutingTests.swift Sources/Controller.swift Sources/Mix.swift Sources/Calibration.swift $(AUDIO)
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

.build/tapcheck: Tools/TapCheck.swift Tools/CheckRender.cpp Tools/CheckRender.h Sources/AppAudio.swift Sources/Mix.swift Sources/SystemOutput.swift Sources/Devices.swift Sources/Group.swift Sources/Render.cpp Sources/Render.h Sources/DSP.hpp | .build
	clang++ $(CXXFLAGS) -c Tools/CheckRender.cpp -o .build/CheckRender.o
	swiftc -module-cache-path .build/modules -target arm64-apple-macosx14.2 -import-objc-header Tools/CheckRender.h Sources/AppAudio.swift Sources/Mix.swift Sources/SystemOutput.swift Sources/Devices.swift Sources/Group.swift Tools/TapCheck.swift .build/CheckRender.o -lc++ -o $@

.build/systemcheck: Sources/Devices.swift Sources/SystemOutput.swift Tools/SystemCheck.swift | .build
	swiftc -module-cache-path .build/modules -target arm64-apple-macosx14.2 $^ -o $@
