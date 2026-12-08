# Rehearsal ledger - CLO835 Project 6

Checksums are the SHA256 of the ordered dump (mysqldump --order-by-primary --skip-dump-date --skip-comments), computed by scripts/verify.sh. Downtime is read from evidence/probe.log (first FAIL to last FAIL).

| # | Date (UTC) | Rows on a | SHA256 on a | Rows on b | SHA256 on b | Downtime | Notes |
|---|------------|-----------|-------------|-----------|-------------|----------|-------|
| 1 | 2026-12-08 19:26 | 507 | 2514335ce9992d2efa14bf591d32e737d54814de7563f219adf4e2872260c10a | 507 | 2514335ce9992d2efa14bf591d32e737d54814de7563f219adf4e2872260c10a | 30 s | 7 simulated marker rows (TWIST-R1-1..7), all present on b |
