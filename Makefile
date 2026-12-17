.PHONY: help build-core test-core build-macos app dmg run-app clean

help:
	@echo "NotchRelay build targets:"
	@echo "  make build-core   Build Go CLI binary to dist/notchrelay"
	@echo "  make test-core    Run go vet and go test -race on core/"
	@echo "  make build-macos  Build macOS SwiftUI Notch app binary"
	@echo "  make app          Build and package dist/NotchRelay.app (with embedded CLI)"
	@echo "  make dmg          Build drag-to-Applications macOS installer (.dmg)"
	@echo "  make run-app      Build and open dist/NotchRelay.app"
	@echo "  make clean        Remove build artifacts"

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

run-app: app
	open dist/NotchRelay.app

clean:
	rm -rf dist macos/.build
