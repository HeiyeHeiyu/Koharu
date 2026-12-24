# Shared garbled-text pattern for tools/check.sh and tools/check-text.sh.
# Flags replacement chars, unexpected scripts, and control chars.
# Latin typos and valid-Chinese wrong words still need human read-back.
GARBLE_PATTERN='[\x{FFFD}\p{Arabic}\p{Devanagari}\p{Cyrillic}\p{Hebrew}\p{Thai}\p{Hangul}\x00-\x08\x0B\x0C\x0E-\x1F\x7F]'
