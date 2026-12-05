.PHONY: check lint shellcheck actionlint

check:
	python3 scripts/check-repo.py

lint: check shellcheck actionlint

shellcheck:
	bash -n packaging/PKGBUILD
	bash -n scripts/ci/*.sh
	shellcheck -x scripts/ci/*.sh

actionlint:
	actionlint
