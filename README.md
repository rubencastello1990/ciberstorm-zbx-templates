# CiberStorm Zabbix Templates

Plantillas y herramientas de monitorización desarrolladas a partir de necesidades reales, compartidas para ayudar a toda la comunidad de Zabbix.

## Propósito del repositorio

Somos [CiberStorm](https://www.ciberstorm.com), un pequeño MSP especializado en tecnologías de la información y ciberseguridad. Ayudamos a nuestros clientes a mantener sus entornos disponibles, protegidos y bajo control.

Como parte de nuestro trabajo diario monitorizamos con Zabbix infraestructuras, sistemas, copias de seguridad, redes, servicios y otros componentes críticos. Para hacerlo desarrollamos y adaptamos plantillas que resuelven necesidades reales de los entornos que gestionamos.

Este repositorio nace para reunir esas plantillas y compartir con la comunidad las que nos resultan útiles. Iremos incorporando nuevos desarrollos, mejoras y documentación con el objetivo de facilitar una monitorización práctica, fiable y reutilizable.

## Qué encontrarás aquí

- Plantillas de Zabbix desarrolladas o adaptadas por CiberStorm.
- Scripts y herramientas auxiliares para recopilar o comprobar métricas.
- Documentación de instalación, configuración y diagnóstico.
- Referencias a las plantillas originales cuando partimos de trabajos existentes.

## Plantillas disponibles

### Veeam Backup & Replication

Actualmente incluimos dos implementaciones independientes para monitorizar Veeam Backup & Replication. La plantilla principal es la variante HTTP para las versiones 13.0 y 13.1, con negociación automática de la revisión REST. La variante PowerShell se conserva en paralelo para instalaciones antiguas o entornos sin la API REST disponible.

#### Plantilla principal: HTTP v13

- `templates/template_veeam_backup_replication_http_v13_sessions_disabled.yaml`: variante recomendada, con el discovery de sesiones deshabilitado para reducir carga y ruido.
- `templates/template_veeam_backup_replication_http_v13.yaml`: variante con el discovery de sesiones habilitado.
- `tools/probe-veeam-v13.ps1`: comprobación directa de los endpoints REST antes de importar o diagnosticar la plantilla.
- `upstream/template_veeam_backup_replication_http_zabbix_7.4.yaml`: plantilla oficial de Zabbix usada como referencia y conservada sin modificar.
- `README_HTTP_V13.md`: instalación, macros, pruebas y detalles de la implementación HTTP.

#### Variante alternativa: PowerShell

- `templates/template_veeam_backup_replication_powershell.yaml`: plantilla importable en Zabbix.
- `scripts/veeam-ps-metrics.ps1`: collector local para el servidor Veeam.
- `zabbix_agentd.d/veeam-powershell.conf`: ejemplo de `UserParameter` para Zabbix Agent/Agent2.
- `README_POWERSHELL.md`: instalación, arquitectura y pruebas de la variante PowerShell.

## Comunidad

Queremos que estas plantillas sean útiles más allá de nuestros propios entornos. Si detectas un problema, tienes una mejora o quieres compartir tu experiencia, puedes abrir una incidencia o proponer un cambio en el repositorio.

Puedes conocer más sobre nuestro trabajo en IT, monitorización y ciberseguridad en [www.ciberstorm.com](https://www.ciberstorm.com).
