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

### Supermicro por SNMP

Plantillas para BMC Supermicro que exponen `ATEN-IPMI-MIB` bajo el árbol empresarial `1.3.6.1.4.1.21317`. Todos los ítems utilizan OID numéricos, por lo que no es necesario instalar archivos MIB en el servidor o proxy Zabbix.

| Plantilla | Zabbix | Hardware verificado | Observaciones |
| --- | --- | --- | --- |
| [Supermicro X11 ATEN IPMI SNMP](templates/template_supermicro_x11_aten_ipmi_snmp/7.4/README.md) | 7.4 | X11DDW-L / SYS-1029P-WTR, BMC 1.74.19 | El descubrimiento de discos físicos y volúmenes está deshabilitado por defecto porque el equipo capturado no exponía esas tablas. |
| [Supermicro X12 ATEN IPMI SNMP](templates/template_supermicro_x12_aten_ipmi_snmp/7.4/README.md) | 7.4 | Sistema Supermicro X12 con almacenamiento SAS 3908 | Los sistemas H12 todavía no forman parte del alcance verificado. |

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

## Instalación de las plantillas Supermicro

1. Descarga el YAML correspondiente al hardware y versión de Zabbix.
2. En Zabbix, abre **Recopilación de datos → Plantillas → Importar**.
3. Importa la plantilla y revisa los objetos propuestos.
4. Configura una interfaz SNMP en el host de destino.
5. Sobrescribe `{$SNMP_COMMUNITY}` en el host o en un nivel de macros protegido; no publiques credenciales reales.
6. Vincula la plantilla al host y confirma que los ítems y descubrimientos esperados pasan a estado soportado.

La comunidad predeterminada `public` se incluye únicamente como marcador no sensible. Debe cambiarse antes de monitorizar entornos de producción. Es recomendable utilizar SNMPv3 cuando el BMC y el despliegue lo permitan.

## Estructura de las plantillas Supermicro

Cada plantilla dispone de su propio directorio y de un subdirectorio por versión compatible:

```text
templates/
  template_name/
    7.4/
      template_name.yaml
      README.md
```

## Validación

Para ejecutar el validador local desde la raíz del repositorio:

```bash
python -m pip install --requirement requirements-dev.txt
python scripts/validate_templates.py
```

El validador comprueba la sintaxis YAML, metadatos de exportación de Zabbix, unicidad de UUID y claves, referencias de triggers y value maps, valores SNMP públicos, metadatos del proveedor, rutas de las plantillas y consistencia de los UUID de grupos. GitHub Actions ejecuta la misma comprobación en cada push y pull request.

Un segundo workflow levanta las imágenes oficiales de Zabbix 7.4 y MySQL, importa ambas plantillas dos veces mediante `configuration.import` y verifica que se conservan dos plantillas con un único grupo compartido. La doble importación comprueba tanto la creación inicial como la actualización idempotente.

Antes de crear una versión, ambas plantillas deben importarse conjuntamente en una instalación limpia de Zabbix 7.4. La validación estática no sustituye las comprobaciones semánticas del importador de Zabbix.

Consulta [RELEASE_CHECKLIST.md](RELEASE_CHECKLIST.md) para ver las comprobaciones completadas y las puertas manuales pendientes antes de publicar una versión.

## Comunidad

Queremos que estas plantillas sean útiles más allá de nuestros propios entornos. Si detectas un problema, tienes una mejora o quieres compartir tu experiencia, puedes abrir una incidencia o proponer un cambio en el repositorio.

Para incidencias relacionadas con Supermicro, incluye el modelo, firmware BMC, versión de Zabbix y la salida relevante del paseo SNMP numérico, eliminando credenciales y datos identificativos.

Puedes conocer más sobre nuestro trabajo en IT, monitorización y ciberseguridad en [www.ciberstorm.com](https://www.ciberstorm.com).

Estas plantillas Supermicro son proyectos comunitarios y no son plantillas oficiales de Supermicro, ATEN o Zabbix.

## Licencia

Contenido publicado bajo la [licencia MIT](LICENSE).
