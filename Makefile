.DEFAULT_GOAL := help
.PHONY: help app install dev test coverage mutation crap dry smoke lint format icon clean

APPLICATIONS ?= /Applications
SWIFT_FILES = Package.swift Sources Tests scripts

help: ## Show this list
	@grep -E '^[a-z]+:.*##' $(MAKEFILE_LIST) | sed -E 's/:.*## /\t/' | expand -t 12

app: ## Build dist/HA assistant.app
	scripts/bundle.sh release dist

install: app ## Build the app and copy it to the Applications folder
	rm -rf "$(APPLICATIONS)/HA assistant.app"
	ditto "dist/HA assistant.app" "$(APPLICATIONS)/HA assistant.app"
	@! pgrep -qf "^$(APPLICATIONS)/HA assistant.app/" || echo "The old version is still running. Quit it and open the app again."

dev: ## Run a debug build against a mock server on this Mac
	scripts/dev.sh

test: ## Run all tests, with a network that ends at this Mac
	scripts/test.sh

coverage: ## Run all tests and show which code they cover
	scripts/coverage.sh

mutation: ## Check that the tests notice changes to the code
	scripts/mutation-test.sh

crap: coverage ## List functions that are complex and poorly tested
	scripts/quality.sh crap

dry: ## Check that no two functions look alike
	scripts/quality.sh dry

smoke: app ## Start the finished app in a throwaway setup and check that it behaves
	scripts/smoke-test.sh

lint: ## Check formatting and style
	xcrun swift-format lint --strict --parallel --recursive $(SWIFT_FILES)

format: ## Format all Swift files
	xcrun swift-format format --in-place --parallel --recursive $(SWIFT_FILES)

icon: ## Render Resources/AppIcon.icns from Assets/logo.svg
	swift scripts/render-icon.swift Assets/logo.svg Resources/AppIcon.icns

clean: ## Remove build results
	rm -rf .build dist
