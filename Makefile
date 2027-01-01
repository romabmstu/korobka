.PHONY: engine project build test lint format clean

engine: ## Build the bundled 7-Zip from source
	scripts/build-engine.sh

project: ## Generate Korobka.xcodeproj from project.yml
	xcodegen generate

build: engine project ## Build a Release app into build/
	xcodebuild -project Korobka.xcodeproj -scheme Korobka -configuration Release \
		-derivedDataPath build -destination 'generic/platform=macOS' build

test: engine ## Run unit and end-to-end tests
	swift test --package-path Packages/KorobkaKit

lint: ## Check formatting
	swift format lint --strict --recursive App Finder Packages

format: ## Fix formatting
	swift format --in-place --recursive App Finder Packages

clean:
	rm -rf build Korobka.xcodeproj Packages/KorobkaKit/.build Vendor/7zip/bin
