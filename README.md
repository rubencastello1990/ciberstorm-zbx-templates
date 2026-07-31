# CiberStorm Zabbix Templates

Plantillas y herramientas de monitorización desarrolladas a partir de necesidades reales, compartidas para ayudar a toda la comunidad de Zabbix.

> Estado: variante HTTP `1.0.0` y variante PowerShell legacy `0.1.0`, preparadas para Zabbix 7.4 o posterior. Antes de usarlas en producción, pruébalas contra un host no crítico y revisa los umbrales.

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

### Supermicro

- [`supermicro/x11`](supermicro/x11/README.md): plantilla SNMP para BMC ATEN/IPMI de servidores Supermicro X11, con requisitos, importación, configuración del host y diagnóstico.
- [`supermicro/x12`](supermicro/x12/README.md): plantilla SNMP para BMC ATEN/IPMI de servidores Supermicro X12, con instrucciones específicas para sensores y almacenamiento.

### [Veeam Backup & Replication 13](Veeam-v13/)

Actualmente incluimos dos implementaciones independientes para monitorizar Veeam Backup & Replication. La plantilla principal es la variante HTTP para las versiones 13.0 y 13.1, con negociación automática de la revisión REST. La variante PowerShell se conserva en paralelo para instalaciones antiguas o entornos sin la API REST disponible.

Todo el contenido específico —plantillas, scripts, herramientas, configuración del agente, documentación y procedencia— está agrupado en [`Veeam-v13/`](Veeam-v13/).

#### Plantilla principal: HTTP v13

- [Variante recomendada, sin sesiones](Veeam-v13/templates/template_veeam_backup_replication_http_v13_sessions_disabled.yaml).
- [Variante con sesiones habilitadas](Veeam-v13/templates/template_veeam_backup_replication_http_v13.yaml).
- [Guía HTTP v13](Veeam-v13/README_HTTP_V13.md): instalación, macros, pruebas y detalles de implementación.

Las dos variantes HTTP comparten nombre y UUID para que una pueda actualizar a la otra. Elige una sola: importar ambas de forma consecutiva sobrescribe la configuración anterior. La variante `sessions_disabled` es la recomendada y evita también la consulta a `/api/v1/sessions`.

#### Variante alternativa: PowerShell

- [Plantilla PowerShell](Veeam-v13/templates/template_veeam_backup_replication_powershell.yaml).
- [Guía PowerShell](Veeam-v13/README_POWERSHELL.md): instalación, arquitectura y pruebas.

## Validación

El repositorio incluye validación automática de YAML, UUID, macros, expresiones, JavaScript embebido, coherencia entre variantes y sintaxis PowerShell. Localmente puede ejecutarse con:

```powershell
python -m pip install -r requirements-dev.txt
python tools/validate_templates.py
```

La validación estática no sustituye la prueba de importación y el acceptance test contra las versiones reales de Zabbix y Veeam descritos en cada guía.

## Origen y licencia

La plantilla HTTP deriva de `Veeam Backup and Replication by HTTP` de Zabbix 7.4-0. La copia exacta y sus datos de procedencia están en [`Veeam-v13/upstream/`](Veeam-v13/upstream/). El proyecto se distribuye bajo [GNU AGPL v3](LICENSE), la misma licencia de la base de Zabbix utilizada.

## Comunidad

Queremos que estas plantillas sean útiles más allá de nuestros propios entornos. Si detectas un problema, tienes una mejora o quieres compartir tu experiencia, puedes abrir una incidencia o proponer un cambio en el repositorio.

Antes de adjuntar salidas de diagnóstico, elimina nombres de servidores, trabajos, repositorios, rutas, usuarios y cualquier otro dato de tu infraestructura. Consulta `SECURITY.md` para comunicar vulnerabilidades.

Puedes conocer más sobre nuestro trabajo en IT, monitorización y ciberseguridad en [www.ciberstorm.com](https://www.ciberstorm.com).
