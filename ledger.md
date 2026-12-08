# Rehearsal ledger - CLO835 Project 6

Checksums are the SHA256 of the ordered dump (mysqldump --order-by-primary --skip-dump-date --skip-comments), computed by scripts/verify.sh. Downtime is read from evidence/probe.log (first FAIL to last FAIL).

| # | Date (UTC) | Rows on a | SHA256 on a | Rows on b | SHA256 on b | Downtime | Notes |
|---|------------|-----------|-------------|-----------|-------------|----------|-------|
| 1 | 2026-12-08 19:26 | 507 | 2514335ce9992d2efa14bf591d32e737d54814de7563f219adf4e2872260c10a | 507 | 2514335ce9992d2efa14bf591d32e737d54814de7563f219adf4e2872260c10a | 30 s | 7 simulated marker rows (TWIST-R1-1..7), all present on b |
| 2 | 2026-12-08 19:33 | 519 | d58cbc076d3c8fee73c9c8e471aea1a5ed5a00ae8a4b0b1141b5ab27554842c4 | 519 | d58cbc076d3c8fee73c9c8e471aea1a5ed5a00ae8a4b0b1141b5ab27554842c4 | 96 s | 12 simulated marker rows (TWIST-R2-1..12), all present on b; cluster b recreated empty before the run |
