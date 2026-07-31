# Veeam Backup and Replication by PowerShell

Plantilla alternativa para instalaciones antiguas de Veeam Backup and Replication donde la API REST no esta disponible por version, edicion o modelo de licenciamiento.

El collector se ejecuta localmente con la identidad del servicio Zabbix Agent/Agent2. Concede a esa identidad solo los permisos necesarios para consultar Veeam.

## Ficheros

- `templates/template_veeam_backup_replication_powershell.yaml`: plantilla importable en Zabbix.
- `scripts/veeam-ps-metrics.ps1`: collector local que ejecuta PowerShell en el servidor Veeam.
- `zabbix_agentd.d/veeam-powershell.conf`: ejemplo de `UserParameter` para Zabbix Agent o Agent2 en Windows.

## Arquitectura

La plantilla no usa API. Zabbix ejecuta una unica clave pasiva de agente:

```text
veeam.ps.metrics
```

Esa clave lanza `veeam-ps-metrics.ps1`, que carga el snap-in/modulo PowerShell de Veeam y devuelve un JSON maestro. El resto de items y discoveries son dependientes de ese JSON.

## Instalacion en el servidor Veeam

1. Copiar el script a una ruta local del servidor Veeam, por ejemplo:

```powershell
C:\Program Files\Zabbix Agent 2\scripts\veeam-ps-metrics.ps1
```

2. Anadir o incluir el UserParameter:

```ini
Timeout=30
UserParameter=veeam.ps.metrics,C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe -NoProfile -ExecutionPolicy Bypass -File "C:\Program Files\Zabbix Agent 2\scripts\veeam-ps-metrics.ps1"
```

No hace falta `EnableRemoteCommands` ni `UnsafeUserParameters=1`, porque no usamos `system.run[]` ni parametros dinamicos. Lo importante es que el `zabbix_agent2.conf` incluya el fichero `.conf`, o pegar directamente el `UserParameter` en la configuracion principal del agente.

Si usas un fichero separado, confirma que el `zabbix_agent2.conf` principal tiene una linea de include parecida a esta:

```ini
Include=C:\Program Files\Zabbix Agent 2\zabbix_agent2.d\*.conf
```

Y coloca el fichero, por ejemplo, aqui:

```text
C:\Program Files\Zabbix Agent 2\zabbix_agent2.d\veeam-powershell.conf
```

Si `zabbix_get -k veeam.ps.metrics` devuelve `Unknown metric`, el problema es que el agente en ejecucion no ha cargado el `UserParameter`.

3. Reiniciar el servicio del agente.

4. Probar localmente:

```powershell
C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe -NoProfile -ExecutionPolicy Bypass -File "C:\Program Files\Zabbix Agent 2\scripts\veeam-ps-metrics.ps1"
```

Usar Windows PowerShell 5.1 de 64 bits es intencionado: muchas versiones antiguas de Veeam publicaban snap-ins, no modulos compatibles con PowerShell 7.

5. Probar desde Zabbix server/proxy:

```bash
zabbix_get -s <ip-servidor-veeam> -k veeam.ps.metrics -t 30
```

Si aparece `Timeout occurred while gathering data`, revisa dos sitios:

- En el servidor Veeam, `zabbix_agent2.conf` o el `.conf` incluido debe tener `Timeout=30`.
- En el Zabbix server o proxy que consulta al agente, el parametro `Timeout` tambien debe permitir esperar hasta 30 segundos. Si el server/proxy tiene el timeout por defecto bajo, puede cortar la consulta aunque el agente este bien.
- En el item `Get metrics`, revisa que el campo `Timeout` este a `30s`. La plantilla ya lo define asi, pero si el item existia antes puede conservar un valor anterior.

El collector no recoge sesiones recientes por defecto para evitar timeouts en Veeam antiguos. Jobs, repositorios, licencia y servicios si se recogen.

El JSON puede incluir hostname, nombres de jobs, repositorios y rutas. No publiques una salida completa sin anonimizarla.

## Comprobacion rapida de compatibilidad Veeam

En el servidor Veeam, ejecutar:

```powershell
Get-PSSnapin -Registered | Where-Object {$_.Name -like "*Veeam*"}
Get-Module -ListAvailable | Where-Object {$_.Name -like "*Veeam*"}
Get-Command Get-VBRJob,Get-VBRBackupSession,Get-VBRBackupRepository,Get-VBRInstalledLicense -ErrorAction SilentlyContinue
```

Si `Get-VBRInstalledLicense` no existe, la plantilla no lanzara falsas alertas de caducidad: `veeam.ps.license.days_remaining` devolvera `99999` y `veeam.ps.errors` indicara que el cmdlet no esta soportado.

## Items principales

- `veeam.ps.metrics`: JSON maestro.
- `veeam.ps.errors`: errores del collector.
- `veeam.ps.get_vbr_job.available`: indica si el agente puede usar los cmdlets Veeam.
- `veeam.ps.version`: version detectada por registro.
- `veeam.ps.license.days_remaining`: dias restantes de licencia, si la version lo permite.
- `veeam.ps.license.support_days_remaining`: dias restantes de soporte, util en licencias perpetuas.
- `veeam.ps.jobs.discovery`: discovery de jobs.
- `veeam.ps.repositories.discovery`: discovery de repositorios.

## Acceptance test

Despues de importar la plantilla y vincularla al host:

1. `Get metrics` debe devolver JSON valido.
2. `Get errors` debe estar vacio o mostrar errores concretos no bloqueantes.
3. `PowerShell: Get-VBRJob available` debe ser `1`.
4. `Jobs: Total` debe ser mayor que `0`.
5. Deben aparecer prototypes para los jobs existentes.
6. Si hay repositorios y la version expone capacidad, deben aparecer `free_bytes`, `total_bytes` y `free_percent`.

Si falla, comparte el valor anonimizado de `veeam.ps.errors` y únicamente el resumen necesario de `veeam.ps.metrics`.
