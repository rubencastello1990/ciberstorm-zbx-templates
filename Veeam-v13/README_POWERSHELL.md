# Veeam Backup & Replication por PowerShell · 0.3.0

Actualización para **VBR 13.2 en Windows y Zabbix 7.4**. El agente usa la clave pasiva fija `veeam.ps.metrics`. Instala el YAML en Zabbix y el script en cada servidor de Veeam. Si vienes de la versión 0.1.0, sustituye también el `UserParameter` que invocaba Windows PowerShell 5.1.

## Cambios desde 0.2.0

Si el agente ya usa 0.2.0 con PowerShell 7 y `-Vbr13`, actualiza la plantilla y sustituye el script. Se mantienen la clave y la configuración del agente. Si solo cambia el contenido del script, el siguiente sondeo ya lo carga. Los pasos de configuración y reinicio de abajo se aplican si cambia el fichero del agente.

- **Servicios críticos.** El primer sondeo que detecta `VeeamBackupSvc` ausente o fuera del estado Running genera una alerta alta. Si está detenido, pausado o ausente, el colector moderno omite la conexión y conserva las últimas lecturas de Veeam. Si falla la consulta de Windows, se informa del error y se descarta la muestra de servicios.
- **Servicios auxiliares.** Se descubren los servicios locales Broker, Transport, Mount y HvIntegration instalados con inicio automático. La alerta requiere dos lecturas seguidas fuera de servicio. Ajusta la expresión `{$VEEAM.SERVICE.MATCHES}` por host para limitarla a los roles en uso. El servicio principal se vigila por separado.
- **Backup Copy.** En 13.2 el inventario combina `Get-VBRJob` y `Get-VBRBackupCopyJob` por identificador. Las copias inmediatas y periódicas comparten descubrimiento y alertas con los trabajos normales. Si utilizas filtros personalizados de tipo, incluye `BackupCopy`. Cuando falla la consulta de copias se mantienen los resultados individuales disponibles y se omiten los totales y el descubrimiento parcial. Se informa en `veeam.ps.errors`.
- **Plataforma y capacidad.** Se usan los datos de plataforma de Veeam antes de inferirla del tipo. Una plataforma indeterminada queda como `Other`. Si el repositorio sigue presente pero no informa de capacidad válida, se conserva el último porcentaje y hay un aviso tras dos lecturas inválidas consecutivas. Un 0 % real sigue generando la alerta de espacio bajo.

### Panel del host

Abre **Monitorización → Equipos** y selecciona el panel **Veeam · Copias y servicios** del host. La primera fila muestra la conexión (1 si se estableció) y los totales con su hora de lectura. Debajo se muestran hasta 10 problemas activos de Veeam, 100 resultados por nombre, 20 servicios y los 20 repositorios con menor porcentaje libre conocido. Los totales incluyen todos los trabajos antes de aplicar los filtros de descubrimiento. Si hay errores de recogida, contrasta la hora del último dato antes de interpretar el panel.

## Antes de cambiar el primer cliente

- Exporta la plantilla activa y guarda una copia del script y la configuración del agente fuera de la carpeta de inclusiones. La exportación YAML contiene la configuración. Mantén también la copia de seguridad de la base de datos de Zabbix.
- Comprueba que el nombre sea `Veeam Backup and Replication by PowerShell` y el UUID sea `7cea4b1930f14e70b1fe8cc2af7998a5`. Si la plantilla tiene personalizaciones, compara la vista previa. La actualización afecta a todos los hosts vinculados.
- Elige un piloto con trabajos y repositorios conocidos. Anota sus últimos resultados y el espacio disponible. Para aislar la prueba del resto de clientes usa una instancia de pruebas o valida el script y la clave en el piloto antes de la importación general.
- En el servidor Windows de Veeam deben estar instalados la consola de la misma versión y PowerShell 7 x64. La guía para la build 13.2.0.193 especifica **7.6.3**. El colector comprueba esa versión como mínimo en la vía moderna.
- Veeam documenta el rol **Backup Administrator** para ejecutar sus cmdlets en Windows. Es un permiso amplio. Verifica la identidad efectiva del servicio con el responsable de Veeam antes del piloto. Evita elevar los permisos del agente de forma indiscriminada. Si su identidad no está autorizada, detén la implantación en ese host. El paquete no cambia cuentas, permisos, MFA ni confianza TLS.

Desde PowerShell, comprueba los requisitos y la cuenta de ejecución sin mostrar contraseñas.

```powershell
$pwsh = 'C:\Program Files\PowerShell\7\pwsh.exe'
& $pwsh -NoLogo -NoProfile -NonInteractive -Command '$PSVersionTable.PSVersion.ToString(); [Environment]::Is64BitProcess; Get-Module -ListAvailable Veeam.Backup.PowerShell | Select-Object Name,Version,Path'
Get-CimInstance Win32_Service | Where-Object Name -Like 'Zabbix Agent*' | Select-Object Name,StartName,State
```

## Actualizar sin desvincular los hosts

1. En Zabbix, importa [la plantilla](templates/template_veeam_backup_replication_powershell.yaml) en **Recopilación de datos → Plantillas**. Activa **Actualizar existentes** y **Crear nuevos**. Deja **Eliminar ausentes** desmarcado. Conserva los vínculos. La vista previa debe mantener los identificadores existentes y añadir los nuevos ítems, el descubrimiento de servicios y el dashboard. Incluye los dashboards en las opciones de importación. Cancela si propone duplicar la plantilla o borrar entidades.
2. En cada servidor 13.2, copia [el script](scripts/veeam-ps-metrics.ps1) a `C:\Program Files\Zabbix Agent 2\scripts\veeam-ps-metrics.ps1`. Restringe la escritura a administradores. Respeta la política de firma de scripts de la organización.
3. Sustituye la definición antigua de la clave por la de [veeam-powershell.conf](zabbix_agentd.d/veeam-powershell.conf). Usa el directorio que ya tenga configurado el agente mediante `Include`, por ejemplo `C:\Program Files\Zabbix Agent 2\zabbix_agent2.d\`. Si estaba en el fichero principal, reemplaza esa línea allí. Evita duplicar la clave o la directiva `Timeout`. Ajusta las rutas si usas Agent clásico o una instalación personalizada. Mantén los paréntesis exteriores para las rutas con espacios.

```ini
UserParameter=veeam.ps.metrics,("C:\Program Files\PowerShell\7\pwsh.exe" -NoLogo -NoProfile -NonInteractive -File "C:\Program Files\Zabbix Agent 2\scripts\veeam-ps-metrics.ps1" -Vbr13)
```

4. Comprueba `Timeout=30` en la configuración del agente y un tiempo de espera de 30 s para el ítem maestro. Reinicia el servicio correspondiente tras revisar los cambios. La clave no necesita comandos remotos, parámetros dinámicos ni `UnsafeUserParameters`.
5. En instalaciones antiguas que aún dependan de snap-ins, conserva el comando de Windows PowerShell 5.1 x64 sin `-Vbr13`. La vía moderna se selecciona con el indicador, con PowerShell 7 o al detectar VBR 13.x en el registro. Las plantillas HTTP son independientes.

## Prueba de aceptación

La prueba interactiva usa tu propia cuenta. Este resumen evita imprimir nombres de trabajos, equipos y rutas.

```powershell
$scriptVeeam = 'C:\Program Files\Zabbix Agent 2\scripts\veeam-ps-metrics.ps1'
$r = & 'C:\Program Files\PowerShell\7\pwsh.exe' -NoLogo -NoProfile -NonInteractive -File $scriptVeeam -Vbr13 | ConvertFrom-Json
$r.script_version
$r.powershell
$r.veeam.powershell
$r.summary
$r.error
```

Para probar **el servicio real**, ejecuta el ítem maestro desde Zabbix y revisa sus dependientes en **Últimos datos**. También puedes consultar desde un servidor o proxy autorizado, usando los parámetros TLS habituales del host si corresponde.

```bash
zabbix_get -s <IP_DEL_SERVIDOR_VEEAM> -k veeam.ps.metrics -t 30
```

El JSON completo incluye datos de infraestructura. Evita publicarlo. Confirma dos sondeos válidos, con intervalo normal de cinco minutos, antes de extender el cambio.

| Clave o comprobación | Resultado esperado |
|---|---|
| `veeam.ps.collector.version` y `veeam.ps.runtime.version` | 0.3.0 y PowerShell 7.6.3 o posterior en el piloto |
| `veeam.ps.get_vbr_job.available` y `veeam.ps.connection` | Ambas a 1. La segunda mide si se abrió la sesión en ese sondeo |
| `veeam.ps.errors` | Vacío |
| Trabajos y repositorios | Totales, último resultado y espacio libre contrastados con la consola. Comprueba también un ítem con histórico previo |
| Licencia y soporte | Fechas y días coherentes con la licencia real. 99999 indica fecha no disponible o cmdlet antiguo sin soporte |

En el piloto comprueba que cada Backup Copy aparece una sola vez con su ID y su estado real, que los servicios coinciden con Windows y que el panel muestra los resultados. Para probar alertas utiliza datos simulados o un laboratorio. Evita detener servicios en un cliente.

## Diagnóstico

- **Unknown metric**. Comprueba la ruta de `Include`, la clave única y el reinicio del servicio correcto.
- **Sin JSON**. Revisa las dos rutas, la política de ejecución y el tiempo de respuesta. Una ruta a `pwsh.exe` inexistente impide iniciar el colector. El ítem maestro tiene histórico desactivado.
- **runtime / module**. Comprueba PowerShell x64, la consola, su módulo y el entorno del servicio tras la actualización.
- **connect**. El proceso abre una sesión local con `Connect-VBRServer -Server localhost` usando la identidad actual y la cierra al terminar. Comprueba el servicio Veeam, la autenticación, el rol y la confianza del certificado bajo esa identidad. El proceso no acepta certificados automáticamente. Los 10 segundos de espera de sesión bloqueada no limitan la duración total del proceso.
- **jobs / backup_copy / repositories / license / job_session**. Contrasta la consulta indicada con la consola. En 0.3.0 una lectura fallida omite los campos afectados. Zabbix descarta las muestras ausentes y conserva el último valor válido. Revisa su fecha y los errores antes de interpretarlo. Un inventario vacío obtenido correctamente sí devuelve cero.
- **Timeout**. Comprueba el tiempo desde el proxy. El histórico de sesiones sigue desactivado por defecto. El indicador opcional `-CollectSessions` puede encarecer la consulta. Con pruebas lentas, déjalo desactivado.

La cobertura corresponde a `Get-VBRJob`, `Get-VBRBackupCopyJob` y a repositorios independientes de `Get-VBRBackupRepository`. No presupongas cobertura de políticas Agent, cinta o repositorios Scale-Out. Para trabajos sin resultado directo ni sesión local disponible se intenta `Get-VBRSession -Job … -Last` en los tipos compatibles. La disponibilidad de las capacidades en caché depende del repositorio.

**Reversión.** Restaura los ficheros anteriores del agente y reinicia el servicio. Si fuera necesario, reimporta la exportación guardada tras revisar los cambios compartidos. Volver a 5.1 no restablece la monitorización de VBR 13.2. No desvincules ni limpies el host.

## Referencias

- [Veeam 13.2, comprobaciones de actualización](https://helpcenter.veeam.com/docs/vbr/userguide/upgrade_vbr_byb.html)
- [Ejecución de PowerShell en Windows](https://helpcenter.veeam.com/docs/vbr/powershell/running_ps_sessions_windows.html) y [Connect-VBRServer](https://helpcenter.veeam.com/docs/vbr/powershell/connect-vbrserver.html)
- [Get-VBRJob](https://helpcenter.veeam.com/docs/vbr/powershell/get-vbrjob.html), [VBRJob](https://helpcenter.veeam.com/docs/vbr/powershell/vbrjob.html) y [Get-VBRSession](https://helpcenter.veeam.com/docs/vbr/powershell/get-vbrsession.html)
- [Get-VBRBackupRepository](https://helpcenter.veeam.com/docs/vbr/powershell/get-vbrbackuprepository.html) y [VBRInstalledLicense](https://helpcenter.veeam.com/docs/vbr/powershell/vbrinstalledlicense.html)
- [Zabbix 7.4, parámetros de usuario](https://www.zabbix.com/documentation/7.4/en/manual/config/items/userparameters)

- [Backup Copy](https://helpcenter.veeam.com/docs/vbr/powershell/get-vbrbackupcopyjob.html) y [servicios de Veeam](https://helpcenter.veeam.com/docs/vbr/userguide/services_and_components.html)
- [Paneles de plantilla en Zabbix 7.4](https://www.zabbix.com/documentation/7.4/en/manual/api/reference/templatedashboard/object)
