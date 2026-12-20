.PHONY: build app install run test clean

build:
	swift build

test:
	swift test

app:
	./scripts/build-app.sh

install: app
	pkill -x Bezel || true
	rm -rf /Applications/Bezel.app
	ditto build/Bezel.app /Applications/Bezel.app
	open /Applications/Bezel.app

run: app
	pkill -x Bezel || true
	open build/Bezel.app --args --show-now

clean:
	rm -rf .build build
