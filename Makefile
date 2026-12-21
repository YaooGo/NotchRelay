.PHONY: help dev dev-demo verify build-core test-core build-macos app dmg dmg-intel dmg-universal run-app clean

help:
	@echo "NotchRelay build targets:"
	@echo "  make dev           Fast rebuild and relaunch NotchRelay.app (2-3s UI reload)"
	@echo "  make dev-demo      Fast rebuild and launch NotchRelay.app in Demo Mode"
	@echo "  make verify        Full pre-PR check (Go tests + CLI smoke + macOS release build)"
	@echo "  make build-core    Build Go CLI binary to dist/notchrelay"
	@echo "  make test-core     Run go vet and go test -race on core/"
	@echo "  make build-macos   Build macOS SwiftUI Notch app binary"
	@echo "  make app           Build and package dist/NotchRelay.app (with embedded CLI)"
	@echo "  make dmg           Build drag-to-Applications macOS installer (.dmg)"
	@echo "  make dmg-intel     Build Intel (x86_64, macOS 12+) macOS installer (.dmg)"
	@echo "  make dmg-universal Build Universal (arm64 + x86_64, macOS 12+) installer (.dmg)"
	@echo "  make run-app       Build and open dist/NotchRelay.app"
	@echo "  make clean         Remove build artifacts"

dev:
	./scripts/dev.sh app

dev-demo:
	./scripts/dev.sh demo

verify:
	./scripts/dev.sh all

build-core:
	@mkdir -p dist
	cd core && go build -o ../dist/notchrelay ./cmd/notchrelay

test-core:
	cd core && go vet ./... && go test -race -count=1 ./...

build-macos:
	cd macos && swift build -c release

app:
	./scripts/build-app.sh

dmg:
	./scripts/build-dmg.sh

dmg-intel:
	NOTCHRELAY_ARCH=x86_64 ./scripts/build-dmg.sh

dmg-universal:
	NOTCHRELAY_ARCH=universal ./scripts/build-dmg.sh

run-app: app
	open dist/NotchRelay.app

clean:
	rm -rf dist macos/.build
