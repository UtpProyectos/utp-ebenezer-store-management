# Respaldo manual de Eben-Ezer

El script exporta el esquema `public` desde Supabase mediante TLS con las herramientas PostgreSQL 18.7 de Docker. Comprueba que el archivo tiene contenido y que PostgreSQL puede leer su índice. Guarda el archivo y su SHA-256 en `%LOCALAPPDATA%\EbenEzer\Backups`. El formato `.backup` por sí mismo carece de cifrado en reposo.

## Primera ejecución

1. Abre Docker Desktop y la carpeta `backup` en PowerShell.
2. En Supabase, abre **Connect → Session pooler** y toma el host, el usuario, el nombre de base de datos y el puerto del panel.
3. Ejecuta lo siguiente con tus datos. Escribe la contraseña de la base de datos cuando Docker la pida.

```powershell
.\Backup-EbenEzer.ps1 -DbHost 'HOST_DEL_POOLER' -DbUser 'USUARIO_DEL_POOLER'
```

Si el panel muestra otro puerto o nombre de base, añade `-Port` o `-Database` según corresponda.

Para el informe, conserva una captura de las entradas `TABLE` y `TABLE DATA` y otra de la confirmación con el nombre, tamaño, fecha y SHA-256. Oculta los datos de conexión. Guarda el respaldo fuera del repositorio y bajo acceso restringido.

## Automatización y recuperación

Para ejecución sin interacción, el script admite `-PasswordFile` con un archivo de credenciales PostgreSQL fuera del repositorio y con permisos restringidos al usuario que ejecutará la tarea. El formato es `host:puerto:base:usuario:contraseña`. Configura una tarea diaria con Docker disponible para esa cuenta y comprueba su primera ejecución. El script conserva las copias generadas. Aplica la retención y el cifrado mediante un mecanismo de almacenamiento verificado.

La lectura del índice no reemplaza una restauración. Restaura una copia en un PostgreSQL aislado, compara estructura, datos y conteos con la referencia disponible y registra el tiempo de recuperación. Revisa dependencias de `public` que puedan quedar fuera del respaldo, como otros esquemas, extensiones y roles.
