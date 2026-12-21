# SQL Replication Observer

Historial y paneles en Grafana para la **replicación transaccional de SQL Server**:
comandos pendientes, latencia y estado del Distribution Agent por suscripción.

[English](README.en.md)

> Versión previa a 1.0. Revise [qué está validado](docs/estado-validacion.md) antes de usarlo en producción.

```mermaid
flowchart LR
    PUB[(Publisher)] -->|Log Reader| DIST[(distribution)] -->|Distribution Agent| SUB[(Subscriber)]
    COL[Colector PowerShell] -->|sp_replmonitor*| DIST
    COL --> MON[(ReplMonitor)]
    GRAF[Grafana] -->|solo lectura| MON
```

## Inicio rápido

En el servidor Distribuidor, tras cumplir los [requisitos](docs/instalacion.md):

```powershell
Copy-Item config.example.psd1 install.config.psd1   # y edítelo
.\install.ps1 -Check
.\install.ps1
Copy-Item .env.example .env                          # y edítelo
docker compose up -d
```

## Documentación

- [Instalación](docs/instalacion.md)
- [Permisos y seguridad](docs/permisos.md)
- [Arquitectura](docs/arquitectura.md)
- [Problemas comunes](docs/problemas-comunes.md)
- [Laboratorio de pruebas (opcional)](lab/README.md)
- [Cómo contribuir](CONTRIBUTING.md)

## Alcance

No monitorea todavía el Log Reader Agent ni envía alertas. No cubre réplica de mezcla,
peer-to-peer ni Always On.

Licencia [MIT](LICENSE).
