# Supermicro X12 por SNMP

Plantilla para monitorizar el BMC de servidores Supermicro X12 mediante SNMP en Zabbix 7.4. Utiliza la `ATEN-IPMI-MIB`, bajo el OID empresarial `1.3.6.1.4.1.21317`.

## Compatibilidad comprobada

- Generación de plataforma: Supermicro X12.
- Controladora de almacenamiento: SAS 3908.
- Formato de exportación: Zabbix 7.4.

El modelo exacto de placa o servidor y la versión del firmware BMC no quedaron registrados con la captura SNMP original. Los sistemas H12 no forman parte del alcance comprobado. Valida la plantilla en un equipo no crítico antes de utilizarla en producción.

## Implementación

### 1. Preparar el BMC

1. Accede a la interfaz de administración del BMC.
2. Habilita SNMP v2c.
3. Crea una comunidad de solo lectura; no reutilices el valor de ejemplo `public` en producción.
4. Limita el acceso SNMP a la dirección del servidor o proxy de Zabbix mediante ACL o firewall.
5. Comprueba desde Zabbix o desde el proxy que el puerto UDP 161 del BMC es accesible.

### 2. Importar la plantilla

1. En Zabbix, abre **Recopilación de datos → Plantillas**.
2. Selecciona **Importar**.
3. Carga `template_supermicro_x12_aten_ipmi_snmp.yaml`.
4. Mantén seleccionadas las opciones para crear elementos nuevos y actualizar los existentes.
5. Confirma la importación. La plantilla aparecerá como **Supermicro X12 ATEN IPMI SNMP** dentro de `Templates/Server hardware`.

### 3. Configurar el host

1. Crea el host del BMC o abre uno existente.
2. Añade una interfaz **SNMP** con la IP o DNS del BMC y el puerto `161`.
3. Selecciona SNMP v2 y usa `{$SNMP_COMMUNITY}` como comunidad en la interfaz.
4. En **Macros**, define `{$SNMP_COMMUNITY}` con la comunidad real del BMC.
5. Vincula la plantilla **Supermicro X12 ATEN IPMI SNMP** y guarda el host.

### 4. Verificar la recogida

Tras varios intervalos de actualización, revisa **Monitorización → Últimos datos**:

- las versiones del BMC y BIOS deben tener valores;
- deben descubrirse sensores, DIMM, fuentes, NVMe y almacenamiento presentes;
- los elementos no deben quedar en estado *No soportado*;
- los estados de discos y volúmenes deben coincidir con la controladora;
- los problemas generados deben corresponder con el estado real del hardware.

La plantilla contiene 16 elementos estáticos y siete reglas de descubrimiento. Los descubrimientos de discos físicos y volúmenes lógicos están habilitados porque estaban disponibles en el sistema X12 capturado. Deshabilítalos en el host si el BMC o la controladora no publican esas tablas.

## Macros principales

| Macro | Valor inicial | Uso |
| --- | --- | --- |
| `{$SNMP_COMMUNITY}` | `public` | Valor de ejemplo; debe sustituirse en cada entorno. |
| `{$SUPERMICRO.HDD.TEMP.WARN}` | `50` | Temperatura de aviso de discos, en °C. |
| `{$SUPERMICRO.HDD.TEMP.HIGH}` | `60` | Temperatura alta de discos, en °C. |
| `{$SUPERMICRO.SENSOR.UPDATE}` | `5m` | Intervalo de sensores y su descubrimiento. |
| `{$SUPERMICRO.SENSOR.MATCHES}` | Definido en la plantilla | Filtro de nombres de sensores. |
| `{$SUPERMICRO.STORAGE.UPDATE}` | `5m` | Intervalo de descubrimiento de almacenamiento. |
| `{$SUPERMICRO.NODATA}` | `15m` | Tiempo sin datos antes de generar un aviso. |

## Diagnóstico rápido

- Si todos los elementos fallan, revisa la IP, UDP 161, versión SNMP y comunidad.
- Si solo falla una familia de sensores, comprueba su OID con `snmpwalk`; el firmware puede no publicar esa tabla.
- Si faltan sensores válidos, adapta `{$SUPERMICRO.SENSOR.MATCHES}` en el host sin modificar la plantilla base.
- Si las tablas de almacenamiento están vacías, deshabilita sus descubrimientos para evitar elementos no soportados.
