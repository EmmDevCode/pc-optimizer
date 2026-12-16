# emmdevcode PC Optimizer

## Abrir en cualquier PC

1. Abre **cmd** (tecla Windows, escribe `cmd` y Enter).
2. Copia este comando con el botón de la derecha, pégalo y presiona Enter:

```
powershell -ExecutionPolicy Bypass -c "irm https://raw.githubusercontent.com/EmmDevCode/pc-optimizer/main/run.ps1 | iex"
```

3. Cuando Windows pregunte, dale **Sí**. El optimizador se abre solo.

---

Herramienta con interfaz gráfica para dejar Windows 10 / 11 rápido en equipos con pocos recursos, y entregarle al cliente un reporte profesional con tu marca.

## Tu marca

Al inicio de `Optimizador.ps1` está el bloque **TU MARCA**:

```powershell
$Brand = @{
    Name    = 'emmdevcode'
    App     = 'PC Optimizer'
    Version = '2.1'
    Contact = ''     # tu WhatsApp / Instagram / correo
}
```

Pon tu contacto ahí. Sale en la app y en cada reporte que generes.

## Cómo usarlo con un cliente

1. Ábrelo con el comando de arriba, o copia la carpeta en una USB y abre **`INICIAR.bat`**.
2. Al abrirse por primera vez, el programa **mide el "antes"** solo: RAM, procesos, servicios, programas de inicio y espacio.
3. **Panel → Optimizar ahora**. Si hace falta, revisa además *Quitar bloatware*, *Instalar apps* y *Programas de inicio*.
4. Reinicia el equipo.
5. Abre el programa otra vez → **Reporte al cliente**. Llena nombre, precio y notas, y presiona **Generar reporte**.
6. Se abre un reporte HTML en el Escritorio. El botón **Guardar PDF / Imprimir** lo deja listo para mandar por WhatsApp.

El reporte incluye: datos del equipo, tabla **antes / después**, todo el trabajo realizado, recomendaciones de mejora (SSD, RAM), notas y total del servicio.

## Secciones

| Sección | Qué hace |
|---|---|
| **Panel** | RAM, disco y activación en tiempo real. **Optimizar ahora** hace todo lo recomendado de un jalón |
| **Optimizar** | 25 ajustes en tarjetas con iconos, marcados según el hardware (si el disco es mecánico, marca SysMain y el indexado) |
| **Quitar bloatware** | Escanea las apps preinstaladas y quita las que elijas; también OneDrive, si quieres |
| **Instalar apps** | 35 apps (Brave, Chrome, Discord, WhatsApp, VLC, Spotify, ONLYOFFICE, Steam, Visual C++...) con winget, desde su fuente oficial |
| **Programas de inicio** | Activa o desactiva lo que arranca con Windows |
| **Limpieza** | Temporales, caché de Windows Update y de navegadores, papelera y DISM |
| **Reporte al cliente** | Antes y después, más el reporte HTML/PDF con tu marca |
| **Windows y respaldo** | Activación con la licencia original del BIOS, puntos de restauración, **deshacer todo** y drivers |

## Seguridad

- Crea un punto de restauración antes de optimizar.
- Guarda cada valor original en `C:\ProgramData\OptimizadorPC\respaldo.json`. **Deshacer todos los cambios** regresa todo como estaba.
- Nunca toca Windows Update, Defender, firewall, red, audio, drivers ni el archivo de paginación.

En la misma carpeta quedan los registros (`logs\`), el historial de trabajo (`historial.txt`) y la medición inicial (`antes.json`). Para un cliente nuevo en el mismo equipo usa **Medir "antes" de nuevo**.

## Crear el .exe con tu logo

Doble clic en **`CREAR_EXE.bat`**. Genera `icono.ico` con el logo `</>` y `emmdevcode-Optimizer.exe`, que pide permisos de administrador solo y abre sin consola. La primera vez necesita internet. Algunos antivirus marcan estos .exe como falso positivo; si pasa, usa `INICIAR.bat`.

## Notas para Windows 10 Home 22H2

- Las HP de Latinoamérica suelen traer **Home Single Language** en el BIOS. Si se instala "Home" normal no se activa. El programa lo detecta.
- Windows 10 ya no recibe parches de seguridad. Mantén Defender activo y el navegador actualizado.
- Si winget no viene instalado, el programa lo descarga del GitHub oficial de Microsoft.
