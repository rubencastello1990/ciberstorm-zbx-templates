# Veeam Backup & Replication 13 para Zabbix

Plantillas comunitarias de CiberStorm para monitorizar Veeam Backup & Replication 13 desde Zabbix 7.4 o posterior.

## Qué plantilla elegir

- **Recomendada:** [HTTP v13 sin sesiones](templates/template_veeam_backup_replication_http_v13_sessions_disabled.yaml). Reduce carga y ruido evitando la consulta a `/api/v1/sessions`.
- **HTTP con sesiones:** [HTTP v13 completa](templates/template_veeam_backup_replication_http_v13.yaml). Úsala si necesitas descubrir y monitorizar sesiones recientes.
- **Alternativa legacy:** [PowerShell](templates/template_veeam_backup_replication_powershell.yaml). Pensada para instalaciones antiguas o entornos donde la API REST no está disponible.

Las dos variantes HTTP comparten nombre y UUID. Importa solamente una; importar la segunda actualiza y sustituye la configuración de la primera.

## Documentación

- [Instalación y funcionamiento de HTTP v13](README_HTTP_V13.md)
- [Instalación y funcionamiento de PowerShell](README_POWERSHELL.md)
- [Procedencia de la plantilla de referencia](upstream/README.md)

## Contenido

- [`templates/`](templates/): plantillas YAML listas para importar.
- [`tools/`](tools/): comprobación directa de los endpoints REST de Veeam.
- [`scripts/`](scripts/): colector local de la variante PowerShell.
- [`zabbix_agentd.d/`](zabbix_agentd.d/): ejemplo de `UserParameter` para Zabbix Agent y Agent2.
- [`upstream/`](upstream/): copia verificable de la plantilla oficial usada como punto de partida.

## Antes de producción

Prueba la importación en una instancia Zabbix 7.4 y vincula primero la plantilla a un host no crítico. Revisa las macros, permisos de la cuenta Veeam, certificados TLS y umbrales antes de activar alertas en producción.

Desarrollado y mantenido por [CiberStorm](https://www.ciberstorm.com) para compartir monitorización práctica y reutilizable con la comunidad.
