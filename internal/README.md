# Internal design

The initial release keeps its safety-critical implementation in one auditable Bash executable. The script isolates validation, rendering, transaction, and command-handler functions; no external sourced library is required at runtime.
