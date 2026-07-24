# Contributing

Thank you for improving sftpctl. Please keep changes narrowly scoped, preserve the fail-closed security model, and add or update tests for behavior changes.

Before opening a pull request, run `make test` on Debian or Ubuntu. Never test the real `init`, `add`, or `remove` commands on a production SSH host without a console or recovery path.

Do not commit credentials, user metadata, or machine-generated logs.
