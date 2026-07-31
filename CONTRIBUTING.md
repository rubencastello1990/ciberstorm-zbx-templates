# Contribuir

Gracias por ayudar a mejorar estas plantillas.

## Antes de proponer un cambio

1. Describe las versiones exactas de Zabbix y Veeam con las que has probado.
2. Reproduce el problema en un host no crítico.
3. Anonimiza nombres de servidores, jobs, repositorios, rutas, usuarios, direcciones y cualquier credencial.
4. Ejecuta las validaciones locales:

```powershell
python -m pip install -r requirements-dev.txt
python tools/validate_templates.py
```

Para cambios PowerShell, comprueba también que el script sigue funcionando con Windows PowerShell 5.1 cuando afecte a la variante legacy.

## Pull requests

- Mantén los cambios centrados y explica su motivo.
- No reutilices UUID para entidades nuevas; genera UUID v4 sin guiones.
- Conserva los mismos UUID entre las dos variantes HTTP, ya que representan la misma plantilla con distinta política de sesiones.
- Actualiza la documentación si cambian macros, requisitos o comportamiento.
- No incluyas datos de clientes, salidas de producción sin anonimizar ni software de terceros.

Al contribuir aceptas que tu aportación se publique bajo la licencia GNU AGPL v3 del repositorio.
