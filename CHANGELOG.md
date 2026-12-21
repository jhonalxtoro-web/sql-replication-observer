# Changelog

## [Sin publicar]

### Instalación y limpieza

- Instalador y desinstalador con archivo de configuración.
- Permisos para la cuenta Windows del job, acceso parametrizado a publicaciones y job de purga.
- Licencia MIT, guías en `docs/`, plantillas y CI.
- Se retiran los procedimientos T-SQL de recolección sin uso.
- El panel de laboratorio pasa a `lab/dashboards`.

### Agregado

- Laboratorio de replicación transaccional con validación de la fila de prueba.
- Colector PowerShell que captura resultados de los procedimientos oficiales
  de replicación y guarda las muestras en el esquema `monitor`.
- Prueba de carga concurrente con alta incremental de `PagosLab` y
  `FacturasLab`, latencia controlada y comparación por artículo y transacción.
- Instalador de un job de SQL Server Agent con proxy CmdExec. Activación y
  verificación del horario pendientes.

### Corregido

- Error 8164 durante la recolección provocado por `INSERT ... EXEC` anidado.
- Acceso al backlog mediante usuario en la base publicadora y lista de acceso
  a la publicación, comprobado sin elevar el rol del colector.
- Error 14100 al agregar artículos a una suscripción de snapshot concurrente.
- Diagnóstico de replicación con selección explícita de metadatos del
  publicador, excluyendo los campos de credenciales.
- Ruta de prueba del observador alineada con el colector PowerShell y la
  imagen actual de Grafana OSS.

### Validado en el laboratorio

- Réplica inicial, recolección manual y conexión de Grafana.
- 1.200 transacciones UPDATE observadas, 400 por artículo, cero pendientes
  y 44,0 s de latencia máxima con retención simulada de 30 s.

## Base del proyecto

- Diseño, esquema, procedimientos, mantenimiento y plantillas de entorno.
- Laboratorio inicial, monitorización del flujo y dashboards de agentes.
