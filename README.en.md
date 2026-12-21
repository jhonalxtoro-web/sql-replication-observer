# SQL Replication Observer

History and Grafana dashboards for **SQL Server transactional replication**: pending
commands, latency and Distribution Agent status per subscription.

[Español](README.md)

> Pre-1.0. Detailed documentation is currently in Spanish.

## Quick start

On the Distributor server, once the [requirements](docs/instalacion.md) are met:

```powershell
Copy-Item config.example.psd1 install.config.psd1   # then edit it
.\install.ps1 -Check
.\install.ps1
Copy-Item .env.example .env                          # then edit it
docker compose up -d
```

Not covered yet: Log Reader Agent monitoring and alerting. [MIT](LICENSE) licensed.
