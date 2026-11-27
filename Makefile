.PHONY: build install permissions uninstall clean status

build:        ## Build build/Wakeful.app
	@scripts/build.sh

install:      ## Build, copy to /Applications and start it
	@scripts/build.sh install

permissions:  ## One-time: allow Wakeful to change lid-closed sleep (asks for your password)
	@scripts/setup-permissions.sh

uninstall:    ## Remove the app, login item and permission rule
	@scripts/uninstall.sh

status:       ## Is lid-closed sleep blocked right now? Last log lines.
	@pmset -g | grep -i sleepdisabled
	@tail -5 $(HOME)/Library/Logs/wakeful.log 2>/dev/null || true

clean:
	@rm -rf build
