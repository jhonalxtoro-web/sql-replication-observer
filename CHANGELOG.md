# Changelog

## [Sin publicar]
### Agregado
- F1: `SECURITY.md`, `ARCHITECTURE.md`, `.gitignore`, `.dockerignore`, `.env.example`.
- F2 (sin ejecutar): `database/01-schema.sql`, `02-procedures.sql`, `04-security-logins.sql`, `deploy-all.sql`, `scripts/maintenance.sql`, `scripts/test-permissions.sql`, `scripts/preflight-resultsets.sql`.
- F4 (sin probar con Grafana real): `docker-compose.yml`, provisioning del datasource y de los dashboards, `replication-flow.json` y `agent-health.json`.
- Laboratorio (sin ejecutar): `lab/` con validación de prerrequisitos, Distribuidor local, publicación y suscripción de prueba, validación extremo a extremo, backlog artificial y teardown.
- `lab/run-lab.ps1`: ejecución guiada del laboratorio y del despliegue del observador (sin ejecutar).
