# 🐉 Kali Bootstrap Toolkit

Script en Bash para configurar, actualizar y dejar lista una instalación de Kali Linux con un solo comando.

## ¿Para qué sirve?

Evita repetir a mano la puesta a punto de cada Kali: actualizar el sistema, ajustar idioma y teclado, crear tu usuario e instalar herramientas.

## ¿Cuándo usarlo?

- **Instalación nueva** de Kali, en máquina física o virtual.
- **Laboratorios** de prácticas o CTF que se montan a menudo.
- **Aulas o varios equipos** que necesitan la misma configuración.
- **Mantenimiento** de un Kali que lleva tiempo sin actualizarse.

## ¿Cómo funciona?

1. Pregunta qué quieres configurar (o lo recibe por opciones).
2. Muestra un resumen y pide confirmación.
3. Comprueba el sistema y guarda una copia de la configuración.
4. Actualiza el sistema y aplica tus ajustes: hostname, zona horaria, idioma, teclado y usuario con `sudo`.
5. Instala el perfil de herramientas elegido y las utilidades básicas (`git`, `tmux`, `neovim`, `seclists`, `wordlists`, entre otras).
6. Actualiza las bases de datos de las herramientas, limpia el sistema (paquetes sin usar y registros antiguos) y muestra un informe.

Los registros y las copias se guardan en `/var/log/kali-bootstrap-toolkit/`.

## Uso

```bash
git clone https://github.com/Hulkiniano/kali-bootstrap-toolkit.git
cd kali-bootstrap-toolkit
chmod +x kali-bootstrap-toolkit.sh
sudo ./kali-bootstrap-toolkit.sh
```

Ejemplos:

```bash
# Ver lo que haría, sin aplicar la configuración
sudo ./kali-bootstrap-toolkit.sh --dry-run

# Teclado español, usuario nuevo y las 10 herramientas principales
sudo ./kali-bootstrap-toolkit.sh -k es -u pablo -p top10
```

## Opciones principales

| Opción | Función |
|---|---|
| `-k es` | Distribución de teclado |
| `-u nombre` | Crea un usuario con `sudo` |
| `-H nombre` | Cambia el hostname |
| `-t Europe/Madrid` | Zona horaria |
| `-l es_ES.UTF-8` | Idioma del sistema |
| `-p perfil` | `default`, `headless`, `top10`, `web`, `wireless` o `large` |
| `--skip-upgrade` | No actualiza el sistema |
| `-y` | No hace preguntas (el usuario nuevo queda sin contraseña) |
| `-h` | Muestra todas las opciones |

## Requisitos

Kali Linux, permisos de administrador y conexión a internet.

> Usa las herramientas instaladas solo en sistemas propios o con autorización.
