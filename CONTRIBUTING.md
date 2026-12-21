# Cómo contribuir

Abra un issue antes de un cambio grande. En cada pull request:

- [ ] Sin contraseñas, cadenas de conexión ni datos de su entorno.
- [ ] Los scripts SQL se pueden ejecutar varias veces.
- [ ] Ningún permiso nuevo de `sysadmin` o `db_owner` para el colector.
- [ ] Sin consultas directas a las tablas `MSrepl_*`.
- [ ] Imágenes de contenedor con versión fija.
- [ ] Indique versión y edición de SQL Server donde probó.

Los archivos `.ps1` y `.sql` se mantienen en ASCII para Windows PowerShell 5.1.
