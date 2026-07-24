SHELL := /usr/bin/env bash

.PHONY: test lint install uninstall

lint:
	bash -n sftpctl install.sh uninstall.sh

test: lint
	bash tests/test_validation.sh

install:
	sudo ./install.sh

uninstall:
	sudo ./uninstall.sh
