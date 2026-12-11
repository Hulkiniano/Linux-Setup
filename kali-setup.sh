#!/usr/bin/env bash
# =============================================================================
# kali-setup.sh - Configuración y mantenimiento todo-en-uno para Kali Linux
#
# Hace (según flags): comprobaciones previas, actualización del sistema,
# teclado, usuario con sudo, perfil de herramientas Kali, actualización de
# bases de datos de herramientas, limpieza e informe final.
#
# Uso:  sudo ./kali-setup.sh [opciones]   (ver --help)
# =============================================================================

set -u
set -o pipefail

# ============================================
# Dracula Theme palette
# ============================================
DRACULA_COMMENT="38;2;98;114;164"
DRACULA_CYAN="38;2;139;233;253"
DRACULA_GREEN="38;2;80;250;123"
DRACULA_ORANGE="38;2;255;184;108"
DRACULA_PURPLE="38;2;189;147;249"
DRACULA_RED="38;2;255;85;85"
DRACULA_YELLOW="38;2;241;250;140"
DRACULA_FOREGROUND="38;2;248;248;242"

printColoredMessage() {
  echo -e "\e[$1m$2\e[0m"
}

# ============================================
# Valores por defecto
# ============================================
DRY_RUN=false
ASSUME_YES=false
FORCE=false
SKIP_UPGRADE=false
SKIP_TOOLS=false
AUTO_REBOOT=false
NO_PASSWORD=false

KB_LAYOUT=""
KB_VARIANT=""
KB_MODEL="pc105"
KB_OPTIONS=""

NEW_USER=""
USER_PASS=""
EXTRA_GROUPS=""
PROFILE=""
USE_VBOX=""

NEW_HOSTNAME=""
TIMEZONE=""
NEW_LOCALE=""

LOG_DIR="/var/log/kali-setup"
LOG_FILE=""

RESULT_OK=()
RESULT_FAIL=()
RESULT_SKIP=()
DISK_BEFORE=0
UPGRADABLE_BEFORE=0

export DEBIAN_FRONTEND=noninteractive

# ============================================
# Ayuda
# ============================================
usage() {
  cat <<EOF
Uso: sudo $0 [opciones]

Teclado:
  -k, --keyboard LAYOUT    Distribución (es, us, latam, gb, fr, de, it, pt, br...)
      --kb-variant VAR     Variante (ej: dvorak, intl, nodeadkeys)
      --kb-model MODEL     Modelo (por defecto: pc105)
      --kb-options OPTS    Opciones XKB (ej: caps:escape)

Usuario:
  -u, --user NAME          Crea el usuario NAME y lo añade al grupo sudo
      --groups G1,G2       Grupos extra para el usuario (solo los que existan)
      --no-password        No pedir contraseña (cuenta bloqueada hasta usar passwd)

Identidad y región:
  -H, --hostname NAME      Cambia el hostname (y actualiza /etc/hosts)
  -t, --timezone ZONA      Zona horaria (ej: Europe/Madrid, America/Mexico_City)
  -l, --locale LOCALE      Idioma del sistema (ej: es_ES.UTF-8, en_US.UTF-8)

Sistema:
  -p, --profile NAME       Instala metapaquete: default|headless|top10|web|wireless|large
      --skip-upgrade       No actualizar el sistema
      --skip-tools         No actualizar bases de datos/herramientas de Kali
      --virtualbox         Instala las Guest Additions de VirtualBox (desde el CD)
      --no-virtualbox      No instalar las Guest Additions

General:
  -y, --yes                No hacer preguntas
  -n, --dry-run            Mostrar lo que se haría sin ejecutar nada
      --reboot             Reiniciar al terminar si hace falta
      --force              Continuar aunque no sea Kali
  -h, --help               Esta ayuda

Ejemplos:
  sudo $0 --keyboard es --user pablo
  sudo $0 -k latam --kb-options caps:escape -u pablo -p top10 -y
  sudo $0 --dry-run -k us -u test
  sudo $0 -H kali-lab -t Europe/Madrid -l es_ES.UTF-8 -k es -u pablo -y
EOF
}

# ============================================
# Argumentos
# ============================================
parse_args() {
  while [[ $# -gt 0 ]]; do
    case "$1" in
      -k|--keyboard)    KB_LAYOUT="${2:-}"; shift ;;
      --keyboard=*)     KB_LAYOUT="${1#*=}" ;;
      --kb-variant)     KB_VARIANT="${2:-}"; shift ;;
      --kb-model)       KB_MODEL="${2:-}"; shift ;;
      --kb-options)     KB_OPTIONS="${2:-}"; shift ;;
      -u|--user)        NEW_USER="${2:-}"; shift ;;
      --user=*)         NEW_USER="${1#*=}" ;;
      --groups)         EXTRA_GROUPS="${2:-}"; shift ;;
      --no-password)    NO_PASSWORD=true ;;
      -H|--hostname)    NEW_HOSTNAME="${2:-}"; shift ;;
      --hostname=*)     NEW_HOSTNAME="${1#*=}" ;;
      -t|--timezone)    TIMEZONE="${2:-}"; shift ;;
      --timezone=*)     TIMEZONE="${1#*=}" ;;
      -l|--locale)      NEW_LOCALE="${2:-}"; shift ;;
      --locale=*)       NEW_LOCALE="${1#*=}" ;;
      -p|--profile)     PROFILE="${2:-}"; shift ;;
      --skip-upgrade)   SKIP_UPGRADE=true ;;
      --skip-tools)     SKIP_TOOLS=true ;;
      -y|--yes)         ASSUME_YES=true ;;
      -n|--dry-run)     DRY_RUN=true ;;
      --reboot)         AUTO_REBOOT=true ;;
      --force)          FORCE=true ;;
      --virtualbox)     USE_VBOX=true ;;
      --no-virtualbox)  USE_VBOX=false ;;
      -h|--help)        usage; exit 0 ;;
      *) printColoredMessage "$DRACULA_RED" "Opción desconocida: $1"; usage; exit 1 ;;
    esac
    shift
  done
}

# ============================================
# Logging y ejecución de comandos
# ============================================
logMessage() {
  [ -n "$LOG_FILE" ] && echo "[$(date '+%Y-%m-%d %H:%M:%S')] $1" >> "$LOG_FILE"
}

info()    { printColoredMessage "$DRACULA_PURPLE" "\n[*] $1"; logMessage "INFO: $1"; }
warn()    { printColoredMessage "$DRACULA_YELLOW" "[!] $1"; logMessage "WARN: $1"; }
successMessage() { printColoredMessage "$DRACULA_GREEN" "[OK] $1"; logMessage "SUCCESS: $1"; }

fatal() {
  printColoredMessage "$DRACULA_RED" "\n[ERROR] $1"
  logMessage "FATAL: $1"
  [ -n "$LOG_FILE" ] && printColoredMessage "$DRACULA_CYAN" "Log: $LOG_FILE"
  exit "${2:-1}"
}

# Ejecuta un comando. No aborta el script: registra OK/FAIL y devuelve el código.
runCommand() {
  local description="$1"
  shift

  info "$description"
  logMessage "START: $description"
  logMessage "COMMAND: $*"

  if $DRY_RUN; then
    printColoredMessage "$DRACULA_COMMENT" "[DRY-RUN] $*"
    RESULT_SKIP+=("$description")
    return 0
  fi

  "$@" 2>&1 | tee -a "$LOG_FILE"
  local exitCode=${PIPESTATUS[0]}

  if [ "$exitCode" -ne 0 ]; then
    printColoredMessage "$DRACULA_RED" "[FAIL] $description (código $exitCode)"
    logMessage "FAIL($exitCode): $*"
    RESULT_FAIL+=("$description")
    return "$exitCode"
  fi

  successMessage "$description"
  RESULT_OK+=("$description")
  return 0
}

# Igual que runCommand pero aborta si falla.
runCritical() {
  runCommand "$@" || fatal "Falló un paso crítico: $1" $?
}

confirm() {
  $ASSUME_YES && return 0
  local answer
  read -r -p "$1 (y/n): " answer
  answer=$(echo "$answer" | tr '[:upper:]' '[:lower:]')
  [[ "$answer" == "y" || "$answer" == "yes" || "$answer" == "s" || "$answer" == "si" ]]
}

is_interactive() { [ -t 0 ] && ! $ASSUME_YES; }

on_interrupt() {
  printColoredMessage "$DRACULA_RED" "\n[!] Interrumpido por el usuario."
  logMessage "Interrumpido (INT/TERM)"
  exit 130
}

# ============================================
# Elevación de privilegios
# ============================================
ensure_root() {
  if [ "$EUID" -ne 0 ]; then
    command -v sudo >/dev/null 2>&1 || fatal "sudo no está instalado y no eres root."
    printColoredMessage "$DRACULA_ORANGE" "Este script requiere privilegios administrativos."
    printColoredMessage "$DRACULA_ORANGE" "Se solicitarán mediante sudo.\n"
    exec sudo -E bash "$0" "$@"
  fi
}

# ============================================
# Comprobaciones previas
# ============================================
preflight_checks() {
  info "Comprobaciones previas"

  if ! grep -qi kali /etc/os-release 2>/dev/null; then
    $FORCE || fatal "Este sistema no parece Kali Linux. Usa --force para continuar igualmente."
    warn "Sistema no Kali; continuando por --force."
  fi

  if ! ping -c1 -W3 1.1.1.1 >/dev/null 2>&1 && ! ping -c1 -W3 8.8.8.8 >/dev/null 2>&1; then
    warn "No hay conexión a internet; las actualizaciones fallarán."
    $ASSUME_YES || confirm "¿Continuar de todos modos?" || exit 0
  fi

  local free_mb
  free_mb=$(df --output=avail -m / | tail -1 | tr -d ' ')
  if [ "${free_mb:-0}" -lt 2048 ]; then
    warn "Poco espacio libre en / (${free_mb} MB). Se recomiendan al menos 2 GB."
  fi

  if command -v fuser >/dev/null 2>&1; then
    if fuser /var/lib/dpkg/lock-frontend >/dev/null 2>&1; then
      fatal "Otro proceso apt/dpkg está en ejecución. Inténtalo más tarde."
    fi
  fi

  DISK_BEFORE=$(df --output=avail -B1 / | tail -1 | tr -d ' ')
  successMessage "Comprobaciones previas superadas"
}

# ============================================
# Información del sistema
# ============================================
system_info() {
  info "Información del sistema"
  {
    echo "Kernel:        $(uname -r)"
    echo "Arquitectura:  $(uname -m)"
    if command -v lsb_release >/dev/null 2>&1; then
      echo "Distribución:  $(lsb_release -ds 2>/dev/null)"
    else
      echo "Distribución:  $(. /etc/os-release && echo "$PRETTY_NAME")"
    fi
    echo "Virtualización: $(systemd-detect-virt 2>/dev/null || echo desconocida)"
  } | tee -a "$LOG_FILE"
}

# ============================================
# Backup ligero previo
# ============================================
backup_state() {
  local dir="$LOG_DIR/backup_$(date +%d%m%Y_%H%M%S)"
  info "Guardando copia de estado en $dir"
  if $DRY_RUN; then
    printColoredMessage "$DRACULA_COMMENT" "[DRY-RUN] backup de /etc/default/keyboard y lista de paquetes"
    return 0
  fi
  mkdir -p "$dir"
  dpkg --get-selections > "$dir/paquetes.txt" 2>/dev/null
  [ -f /etc/default/keyboard ] && cp /etc/default/keyboard "$dir/keyboard.bak"
  [ -f /etc/hostname ] && cp /etc/hostname "$dir/hostname.bak"
  [ -f /etc/hosts ] && cp /etc/hosts "$dir/hosts.bak"
  [ -f /etc/default/locale ] && cp /etc/default/locale "$dir/locale.bak"
  [ -f /etc/locale.gen ] && cp /etc/locale.gen "$dir/locale.gen.bak"
  [ -f /etc/timezone ] && cp /etc/timezone "$dir/timezone.bak"
  [ -f /etc/apt/sources.list ] && cp /etc/apt/sources.list "$dir/sources.list.bak"
  successMessage "Backup guardado"
}

# ============================================
# Actualización del sistema (tu bloque original, ampliado)
# ============================================
update_system() {
  $SKIP_UPGRADE && { RESULT_SKIP+=("Actualización del sistema"); return 0; }

  printColoredMessage "$DRACULA_YELLOW" "\nWARNING!"
  printColoredMessage "$DRACULA_COMMENT" "Las operaciones APT pueden modificar el sistema."

  # Keyring de Kali primero: evita fallos de firma en instalaciones antiguas
  runCommand "Actualizando keyring de Kali" \
    apt-get install -y --only-upgrade kali-archive-keyring

  runCritical "Actualizando repositorios" apt-get update

  UPGRADABLE_BEFORE=$(apt list --upgradeable 2>/dev/null | grep -c upgradable || true)
  info "Paquetes actualizables: $UPGRADABLE_BEFORE"
  apt list --upgradeable 2>/dev/null | tee -a "$LOG_FILE"

  runCommand  "Configurando paquetes pendientes" dpkg --configure -a
  runCommand  "Reparando dependencias" apt-get -f install -y
  runCommand  "Comprobando dependencias" apt-get check
  runCritical "Actualización completa del sistema" \
    apt-get full-upgrade -y -o Dpkg::Options::=--force-confold -o Dpkg::Options::=--force-confdef
  runCommand  "Comprobación final de integridad" apt-get check
}

# ============================================
# Teclado
# ============================================
valid_layout() {
  local base=/usr/share/X11/xkb/rules/base.lst
  [ -f "$base" ] || return 0   # sin xkb-data no podemos validar
  local l
  IFS=',' read -ra layouts <<< "$1"
  for l in "${layouts[@]}"; do
    awk -v l="$l" '
      /^! layout/ {f=1; next}
      /^!/ {f=0}
      f && $1==l {found=1}
      END {exit !found}' "$base" || return 1
  done
}

valid_variant() {
  local base=/usr/share/X11/xkb/rules/base.lst
  [ -f "$base" ] || return 0
  awk -v v="$2" -v l="$1:" '
    /^! variant/ {f=1; next}
    /^!/ {f=0}
    f && $1==v && $2==l {found=1}
    END {exit !found}' "$base"
}

keyboard_menu() {
  printColoredMessage "$DRACULA_CYAN" "\nSelecciona la distribución de teclado:"
  local options=("es  - Español (España)" "latam - Español (Latinoamérica)" "us  - Inglés (EE.UU.)" \
                 "gb  - Inglés (Reino Unido)" "fr  - Francés" "de  - Alemán" "it  - Italiano" \
                 "pt  - Portugués" "br  - Portugués (Brasil)" "Otro (escribir código)" "Saltar")
  local codes=(es latam us gb fr de it pt br OTHER SKIP)
  local i
  for i in "${!options[@]}"; do
    printf "  %2d) %s\n" $((i+1)) "${options[$i]}"
  done
  local choice
  read -r -p "Opción: " choice
  if ! [[ "$choice" =~ ^[0-9]+$ ]] || [ "$choice" -lt 1 ] || [ "$choice" -gt "${#codes[@]}" ]; then
    warn "Opción no válida; se omite el teclado."
    return 0
  fi
  case "${codes[$((choice-1))]}" in
    SKIP)  return 0 ;;
    OTHER) read -r -p "Código de distribución (ej: es, us, dk): " KB_LAYOUT ;;
    *)     KB_LAYOUT="${codes[$((choice-1))]}" ;;
  esac
  read -r -p "Variante (Enter para ninguna, ej: dvorak, intl): " KB_VARIANT
  read -r -p "Opciones XKB (Enter para ninguna, ej: caps:escape): " KB_OPTIONS
}

setup_keyboard() {
  [ -z "$KB_LAYOUT" ] && { RESULT_SKIP+=("Configuración de teclado"); return 0; }

  info "Configurando teclado: layout=$KB_LAYOUT variante=${KB_VARIANT:-ninguna} opciones=${KB_OPTIONS:-ninguna}"

  valid_layout "$KB_LAYOUT" || fatal "Distribución de teclado no válida: $KB_LAYOUT (consulta: localectl list-x11-keymap-layouts)"
  if [ -n "$KB_VARIANT" ] && [[ "$KB_LAYOUT" != *,* ]]; then
    valid_variant "$KB_LAYOUT" "$KB_VARIANT" || fatal "Variante no válida '$KB_VARIANT' para '$KB_LAYOUT' (consulta: localectl list-x11-keymap-variants $KB_LAYOUT)"
  fi

  if $DRY_RUN; then
    printColoredMessage "$DRACULA_COMMENT" "[DRY-RUN] escribir /etc/default/keyboard y aplicar"
    RESULT_SKIP+=("Configuración de teclado")
    return 0
  fi

  [ -f /etc/default/keyboard ] && cp /etc/default/keyboard "/etc/default/keyboard.bak.$(date +%s)"

  cat > /etc/default/keyboard <<EOF
# Generado por kali-setup.sh
XKBMODEL="$KB_MODEL"
XKBLAYOUT="$KB_LAYOUT"
XKBVARIANT="$KB_VARIANT"
XKBOPTIONS="$KB_OPTIONS"
BACKSPACE="guess"
EOF
  successMessage "/etc/default/keyboard actualizado"
  RESULT_OK+=("Teclado /etc/default/keyboard")

  # Consola (TTY)
  if command -v setupcon >/dev/null 2>&1; then
    runCommand "Aplicando teclado en consola" setupcon --save --force
  fi

  # X11 / Wayland vía systemd
  if command -v localectl >/dev/null 2>&1; then
    runCommand "Aplicando teclado X11 (localectl)" \
      localectl set-x11-keymap "$KB_LAYOUT" "$KB_MODEL" "$KB_VARIANT" "$KB_OPTIONS"
  fi

  runCommand "Recargando reglas de dispositivos de entrada" \
    udevadm trigger --subsystem-match=input --action=change

  # Sesión gráfica actual del usuario que lanzó sudo (mejor esfuerzo)
  if [ -n "${SUDO_USER:-}" ] && command -v setxkbmap >/dev/null 2>&1; then
    local uhome
    uhome=$(getent passwd "$SUDO_USER" | cut -d: -f6)
    sudo -u "$SUDO_USER" env DISPLAY="${DISPLAY:-:0}" XAUTHORITY="$uhome/.Xauthority" \
      setxkbmap -model "$KB_MODEL" -layout "$KB_LAYOUT" \
      ${KB_VARIANT:+-variant "$KB_VARIANT"} ${KB_OPTIONS:+-option "$KB_OPTIONS"} 2>/dev/null \
      && successMessage "Teclado aplicado a la sesión gráfica actual" \
      || warn "No se pudo aplicar en la sesión actual; cierra sesión y vuelve a entrar."
  fi
}

# ============================================
# Usuario con sudo
# ============================================
valid_username() {
  [[ "$1" =~ ^[a-z_][a-z0-9_-]{0,31}$ ]]
}

filter_existing_groups() {
  local g out=()
  IFS=',' read -ra gs <<< "$1"
  for g in "${gs[@]}"; do
    [ -z "$g" ] && continue
    if getent group "$g" >/dev/null; then out+=("$g"); else warn "El grupo '$g' no existe; se omite."; fi
  done
  (IFS=','; echo "${out[*]:-}")
}

# Pide la contraseña (al inicio, antes de empezar el trabajo largo) y la guarda en USER_PASS
ask_password() {
  local user="$1" p1 p2
  if $NO_PASSWORD || ! is_interactive; then
    USER_PASS=""
    return 0
  fi
  while true; do
    read -r -s -p "Contraseña para $user (Enter vacío = cuenta bloqueada): " p1; echo
    if [ -z "$p1" ]; then USER_PASS=""; return 0; fi
    read -r -s -p "Repite la contraseña: " p2; echo
    if [ "$p1" != "$p2" ]; then warn "No coinciden, inténtalo de nuevo."; continue; fi
    USER_PASS="$p1"
    break
  done
  unset p1 p2
}

set_user_password() {
  local user="$1"
  if [ -z "$USER_PASS" ]; then
    warn "'$user' sin contraseña: la cuenta queda bloqueada. Usa 'sudo passwd $user' después."
    return 0
  fi
  # chpasswd lee de stdin: la contraseña no aparece en la lista de procesos ni en el log
  if echo "$user:$USER_PASS" | chpasswd; then
    successMessage "Contraseña establecida para $user"
    RESULT_OK+=("Contraseña de $user")
  else
    printColoredMessage "$DRACULA_RED" "[FAIL] No se pudo establecer la contraseña"
    RESULT_FAIL+=("Contraseña de $user")
  fi
  USER_PASS=""
}

setup_user() {
  [ -z "$NEW_USER" ] && { RESULT_SKIP+=("Creación de usuario"); return 0; }

  local groups="sudo"
  if [ -n "$EXTRA_GROUPS" ]; then
    local extra
    extra=$(filter_existing_groups "$EXTRA_GROUPS")
    [ -n "$extra" ] && groups="$groups,$extra"
  fi

  local shell=/bin/bash
  [ -x /usr/bin/zsh ] && shell=/usr/bin/zsh   # shell por defecto de Kali

  if id "$NEW_USER" >/dev/null 2>&1; then
    warn "El usuario '$NEW_USER' ya existe; solo se añadirá a los grupos: $groups"
    runCommand "Añadiendo $NEW_USER a los grupos $groups" usermod -aG "$groups" "$NEW_USER"
  else
    runCommand "Creando usuario $NEW_USER" useradd -m -s "$shell" -G "$groups" "$NEW_USER" || return 1
    $DRY_RUN || set_user_password "$NEW_USER"
  fi
}

# ============================================
# Hostname, zona horaria y locale
# ============================================
valid_hostname() {
  [[ "$1" =~ ^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$ ]]
}

valid_timezone() {
  [[ "$1" != *..* ]] || return 1
  [ -d /usr/share/zoneinfo ] || return 0   # sin tzdata no podemos validar
  [ -f "/usr/share/zoneinfo/$1" ]
}

valid_locale() {
  [[ "$1" =~ ^[a-z]{2,3}_[A-Z]{2}\.[A-Za-z0-9-]+$ ]] || return 1
  local f=/usr/share/i18n/SUPPORTED
  [ -f "$f" ] || return 0                  # sin paquete locales no podemos validar
  grep -qE "^${1//./\\.} " "$f"
}

hostname_prompt() {
  local value
  while true; do
    read -r -p "Nuevo hostname (Enter para mantener '$(hostname)'): " value
    value=$(echo "$value" | tr '[:upper:]' '[:lower:]')
    [ -z "$value" ] && return 0
    if valid_hostname "$value"; then NEW_HOSTNAME="$value"; return 0; fi
    warn "Hostname no válido (letras, números y guiones; sin guion al inicio/fin; máx. 63)."
  done
}

timezone_menu() {
  printColoredMessage "$DRACULA_CYAN" "\nSelecciona la zona horaria (actual: $(cat /etc/timezone 2>/dev/null || echo desconocida)):"
  local zones=(Europe/Madrid Atlantic/Canary America/Mexico_City America/Bogota America/Argentina/Buenos_Aires \
               America/Santiago America/New_York Europe/London UTC)
  local i
  for i in "${!zones[@]}"; do printf "  %2d) %s\n" $((i+1)) "${zones[$i]}"; done
  printf "  %2d) Otra (escribir)\n" $(( ${#zones[@]} + 1 ))
  printf "  %2d) Saltar\n" $(( ${#zones[@]} + 2 ))
  local choice
  read -r -p "Opción: " choice
  if ! [[ "$choice" =~ ^[0-9]+$ ]]; then warn "Opción no válida; se omite la zona horaria."; return 0; fi
  if [ "$choice" -ge 1 ] && [ "$choice" -le "${#zones[@]}" ]; then
    TIMEZONE="${zones[$((choice-1))]}"
  elif [ "$choice" -eq $(( ${#zones[@]} + 1 )) ]; then
    local value
    while true; do
      read -r -p "Zona horaria (ej: Europe/Paris, Enter para cancelar): " value
      [ -z "$value" ] && return 0
      if valid_timezone "$value"; then TIMEZONE="$value"; return 0; fi
      warn "Zona horaria no válida (lista: timedatectl list-timezones)."
    done
  fi
}

locale_menu() {
  printColoredMessage "$DRACULA_CYAN" "\nSelecciona el idioma del sistema (locale; actual: ${LANG:-desconocido}):"
  local locs=(es_ES.UTF-8 es_MX.UTF-8 es_AR.UTF-8 es_CO.UTF-8 en_US.UTF-8 en_GB.UTF-8 fr_FR.UTF-8 de_DE.UTF-8 pt_BR.UTF-8)
  local i
  for i in "${!locs[@]}"; do printf "  %2d) %s\n" $((i+1)) "${locs[$i]}"; done
  printf "  %2d) Otro (escribir)\n" $(( ${#locs[@]} + 1 ))
  printf "  %2d) Saltar\n" $(( ${#locs[@]} + 2 ))
  local choice
  read -r -p "Opción: " choice
  if ! [[ "$choice" =~ ^[0-9]+$ ]]; then warn "Opción no válida; se omite el locale."; return 0; fi
  if [ "$choice" -ge 1 ] && [ "$choice" -le "${#locs[@]}" ]; then
    NEW_LOCALE="${locs[$((choice-1))]}"
  elif [ "$choice" -eq $(( ${#locs[@]} + 1 )) ]; then
    local value
    while true; do
      read -r -p "Locale (ej: it_IT.UTF-8, Enter para cancelar): " value
      [ -z "$value" ] && return 0
      [[ "$value" != *.* ]] && value="$value.UTF-8"
      if valid_locale "$value"; then NEW_LOCALE="$value"; return 0; fi
      warn "Locale no válido (formato: es_ES.UTF-8; lista en /usr/share/i18n/SUPPORTED)."
    done
  fi
}

apply_hostname() {
  if command -v hostnamectl >/dev/null 2>&1 && hostnamectl set-hostname "$1" 2>/dev/null; then
    return 0
  fi
  echo "$1" > /etc/hostname && hostname "$1"
}

apply_timezone() {
  if command -v timedatectl >/dev/null 2>&1 && timedatectl set-timezone "$1" 2>/dev/null; then
    return 0
  fi
  ln -sf "/usr/share/zoneinfo/$1" /etc/localtime && echo "$1" > /etc/timezone
}

setup_hostname() {
  [ -z "$NEW_HOSTNAME" ] && { RESULT_SKIP+=("Hostname"); return 0; }

  local old
  old=$(hostname)
  if [ "$old" = "$NEW_HOSTNAME" ]; then
    warn "El hostname ya es '$NEW_HOSTNAME'; no se cambia nada."
    RESULT_SKIP+=("Hostname (ya establecido)")
    return 0
  fi

  runCommand "Estableciendo hostname '$NEW_HOSTNAME' (antes: $old)" apply_hostname "$NEW_HOSTNAME" || return 1

  # /etc/hosts: si no se actualiza, sudo da avisos de "unable to resolve host"
  if $DRY_RUN; then
    printColoredMessage "$DRACULA_COMMENT" "[DRY-RUN] actualizar 127.0.1.1 en /etc/hosts"
    return 0
  fi
  cp /etc/hosts "/etc/hosts.bak.$(date +%s)"
  if grep -qE '^127\.0\.1\.1[[:space:]]' /etc/hosts; then
    sed -i -E "s/^127\.0\.1\.1[[:space:]].*/127.0.1.1\t$NEW_HOSTNAME/" /etc/hosts
  else
    printf '127.0.1.1\t%s\n' "$NEW_HOSTNAME" >> /etc/hosts
  fi
  successMessage "/etc/hosts actualizado"
  RESULT_OK+=("/etc/hosts para $NEW_HOSTNAME")
}

setup_timezone() {
  [ -z "$TIMEZONE" ] && { RESULT_SKIP+=("Zona horaria"); return 0; }

  runCommand "Estableciendo zona horaria $TIMEZONE" apply_timezone "$TIMEZONE"
  command -v timedatectl >/dev/null 2>&1 && \
    runCommand "Activando sincronización horaria (NTP)" timedatectl set-ntp true
}

setup_locale() {
  [ -z "$NEW_LOCALE" ] && { RESULT_SKIP+=("Locale"); return 0; }

  runCommand "Instalando paquete locales" apt-get install -y locales || return 1

  if $DRY_RUN; then
    printColoredMessage "$DRACULA_COMMENT" "[DRY-RUN] habilitar $NEW_LOCALE en /etc/locale.gen"
  else
    local entry="$NEW_LOCALE ${NEW_LOCALE#*.}"
    local esc
    esc=$(printf '%s' "$entry" | sed 's/[.[\*^$/]/\\&/g')
    cp /etc/locale.gen "/etc/locale.gen.bak.$(date +%s)" 2>/dev/null
    if grep -qxF "$entry" /etc/locale.gen 2>/dev/null; then
      :  # ya habilitado
    elif grep -qxF "# $entry" /etc/locale.gen 2>/dev/null; then
      sed -i "s/^# *${esc}\$/${entry}/" /etc/locale.gen
    else
      echo "$entry" >> /etc/locale.gen
    fi
  fi

  runCommand "Generando locales" locale-gen
  runCommand "Estableciendo locale por defecto $NEW_LOCALE" update-locale "LANG=$NEW_LOCALE"
  warn "El nuevo idioma se aplica al volver a iniciar sesión."
}

# ============================================
# Perfil de herramientas Kali
# ============================================
install_profile() {
  [ -z "$PROFILE" ] && { RESULT_SKIP+=("Perfil de herramientas"); return 0; }

  local meta
  case "$PROFILE" in
    default)  meta="kali-linux-default" ;;
    headless) meta="kali-linux-headless" ;;
    top10)    meta="kali-tools-top10" ;;
    web)      meta="kali-tools-web" ;;
    wireless) meta="kali-tools-wireless" ;;
    large)    meta="kali-linux-large" ;;
    *) fatal "Perfil desconocido: $PROFILE (usa default|headless|top10|web|wireless|large)" ;;
  esac

  runCommand "Instalando metapaquete $meta" apt-get install -y "$meta"
}

# ============================================
# VirtualBox Guest Additions (desde el CD)
# ============================================
find_vbox_additions() {
  find /media /run/media /mnt -maxdepth 3 -type f -name 'VBoxLinuxAdditions.run' 2>/dev/null | head -n1
}

install_vbox_additions() {
  info "Buscando VBoxLinuxAdditions.run (CD de Guest Additions)"
  local installer mounted_here=""
  installer=$(find_vbox_additions)

  # CD insertado pero sin montar: intentar montarlo en solo lectura
  if [ -z "$installer" ] && [ -b /dev/sr0 ] && ! $DRY_RUN; then
    mkdir -p /mnt/vbox-ga
    if mount -o ro /dev/sr0 /mnt/vbox-ga 2>/dev/null; then
      mounted_here=/mnt/vbox-ga
      [ -f /mnt/vbox-ga/VBoxLinuxAdditions.run ] && installer=/mnt/vbox-ga/VBoxLinuxAdditions.run
    fi
  fi

  if [ -z "$installer" ]; then
    warn "No se encontró VBoxLinuxAdditions.run (inserta el CD: Dispositivos > Insertar imagen de CD de Guest Additions)."
    [ -n "$mounted_here" ] && { umount "$mounted_here" 2>/dev/null; rmdir "$mounted_here" 2>/dev/null; }
    return 1
  fi

  successMessage "Encontrado: $installer"

  runCommand "Instalando dependencias de compilación" \
    apt-get install -y build-essential dkms "linux-headers-$(uname -r)" \
  || runCommand "Instalando headers genéricos del kernel" \
    apt-get install -y build-essential dkms linux-headers-amd64

  # Se ejecuta con sh por si el CD está montado con noexec; ya somos root, no hace falta sudo
  local rc=0
  runCommand "Instalando VirtualBox Guest Additions" sh "$installer" || rc=$?

  if [ -n "$mounted_here" ]; then
    umount "$mounted_here" 2>/dev/null
    rmdir "$mounted_here" 2>/dev/null
  fi

  FORCE_REBOOT_HINT=true   # los módulos nuevos necesitan reinicio
  return "$rc"
}

install_utilities() {
  runCommand "Instalando utilidades básicas" \
    apt-get install -y git curl wget jq tmux htop neovim bat unzip net-tools seclists wordlists

  # Descomprimir rockyou si sigue comprimido
  if [ -f /usr/share/wordlists/rockyou.txt.gz ] && [ ! -f /usr/share/wordlists/rockyou.txt ]; then
    runCommand "Descomprimiendo rockyou.txt" gunzip -k /usr/share/wordlists/rockyou.txt.gz
  fi

  # Herramientas de virtualización
  local virt
  virt=$(systemd-detect-virt 2>/dev/null || true)
  case "$virt" in
    vmware)     runCommand "Instalando open-vm-tools" apt-get install -y open-vm-tools-desktop ;;
    kvm|qemu)   runCommand "Instalando spice-vdagent" apt-get install -y spice-vdagent ;;
  esac

  # VirtualBox: solo si el usuario lo ha indicado (o se detecta en modo -y)
  if [ "$USE_VBOX" = true ]; then
    [ "$virt" != "oracle" ] && warn "No se detecta VirtualBox, pero indicaste que lo usas; se intentará igualmente."
    install_vbox_additions || runCommand "Instalando guest additions de VirtualBox (paquete apt)" apt-get install -y virtualbox-guest-x11
  fi
}

# ============================================
# Bases de datos y herramientas de Kali
# ============================================
update_tools() {
  $SKIP_TOOLS && { RESULT_SKIP+=("Actualización de herramientas"); return 0; }

  command -v searchsploit >/dev/null 2>&1 && runCommand "Actualizando Exploit-DB" searchsploit -u
  command -v nmap >/dev/null 2>&1 && runCommand "Actualizando scripts de nmap" nmap --script-updatedb
  command -v freshclam >/dev/null 2>&1 && runCommand "Actualizando firmas ClamAV" freshclam
  if command -v msfdb >/dev/null 2>&1; then
    runCommand "Inicializando base de datos de Metasploit" msfdb init
  fi
  command -v updatedb >/dev/null 2>&1 && runCommand "Actualizando base de datos de locate" updatedb
}

# ============================================
# Limpieza
# ============================================
cleanup_system() {
  runCommand "Eliminando paquetes sin usar" apt-get autoremove --purge -y
  runCommand "Limpiando caché de paquetes" apt-get autoclean
  command -v journalctl >/dev/null 2>&1 && \
    runCommand "Recortando journal a 7 días" journalctl --vacuum-time=7d

  # Rotación de logs propios (30 días)
  if ! $DRY_RUN; then
    find "$LOG_DIR" -type f -name '*.log' -mtime +30 -delete 2>/dev/null
    find "$LOG_DIR" -maxdepth 1 -type d -name 'backup_*' -mtime +30 -exec rm -rf {} + 2>/dev/null
  fi
}

needs_reboot() {
  [ "${FORCE_REBOOT_HINT:-false}" = true ] && return 0
  [ -f /var/run/reboot-required ] && return 0
  local latest
  latest=$(ls -1 /lib/modules 2>/dev/null | sort -V | tail -1)
  [ -n "$latest" ] && [ "$latest" != "$(uname -r)" ]
}

# ============================================
# Informe final
# ============================================
final_report() {
  local disk_after freed_mb
  disk_after=$(df --output=avail -B1 / | tail -1 | tr -d ' ')
  freed_mb=$(( (disk_after - DISK_BEFORE) / 1024 / 1024 ))

  printColoredMessage "$DRACULA_GREEN" "\n================================================="
  printColoredMessage "$DRACULA_GREEN" " Kali setup finalizado"
  printColoredMessage "$DRACULA_GREEN" "================================================="

  printColoredMessage "$DRACULA_CYAN" "\nResumen:"
  printColoredMessage "$DRACULA_FOREGROUND" "  Correctos: ${#RESULT_OK[@]}   Fallidos: ${#RESULT_FAIL[@]}   Omitidos: ${#RESULT_SKIP[@]}"
  printColoredMessage "$DRACULA_FOREGROUND" "  Paquetes actualizables antes: $UPGRADABLE_BEFORE"
  printColoredMessage "$DRACULA_FOREGROUND" "  Variación de espacio libre en /: ${freed_mb} MB"
  [ -n "$KB_LAYOUT" ] && printColoredMessage "$DRACULA_FOREGROUND" "  Teclado: $KB_LAYOUT ${KB_VARIANT:+($KB_VARIANT)}"
  [ -n "$NEW_HOSTNAME" ] && printColoredMessage "$DRACULA_FOREGROUND" "  Hostname: $NEW_HOSTNAME"
  [ -n "$TIMEZONE" ]  && printColoredMessage "$DRACULA_FOREGROUND" "  Zona horaria: $TIMEZONE"
  [ -n "$NEW_LOCALE" ] && printColoredMessage "$DRACULA_FOREGROUND" "  Locale: $NEW_LOCALE"
  [ -n "$NEW_USER" ]  && printColoredMessage "$DRACULA_FOREGROUND" "  Usuario sudo: $NEW_USER"

  if [ "${#RESULT_FAIL[@]}" -gt 0 ]; then
    printColoredMessage "$DRACULA_RED" "\nPasos fallidos:"
    local f
    for f in "${RESULT_FAIL[@]}"; do printColoredMessage "$DRACULA_RED" "  - $f"; done
  fi

  printColoredMessage "$DRACULA_CYAN" "\nLog de ejecución:"
  printColoredMessage "$DRACULA_FOREGROUND" "$LOG_FILE"
  logMessage "Finalizado. OK=${#RESULT_OK[@]} FAIL=${#RESULT_FAIL[@]} SKIP=${#RESULT_SKIP[@]}"

  if needs_reboot && ! $DRY_RUN; then
    printColoredMessage "$DRACULA_YELLOW" "\nSe recomienda reiniciar (nuevo kernel o cambios pendientes)."
    if $AUTO_REBOOT || { is_interactive && confirm "¿Reiniciar ahora?"; }; then
      logMessage "Reiniciando"
      reboot
    fi
  fi
}

# ============================================
# Preguntas iniciales (todo se pregunta ANTES de empezar el trabajo largo)
# ============================================
profile_menu() {
  printColoredMessage "$DRACULA_CYAN" "\nPerfil de herramientas Kali:"
  local names=(default headless top10 web wireless large)
  local descs=("Instalación estándar de Kali" "Sin entorno gráfico" "Las 10 herramientas principales" \
               "Pentesting web" "Auditoría wireless" "Conjunto grande de herramientas")
  local i
  for i in "${!names[@]}"; do
    printf "  %d) %-9s - %s\n" $((i+1)) "${names[$i]}" "${descs[$i]}"
  done
  printf "  %d) Ninguno\n" $(( ${#names[@]} + 1 ))
  local choice
  read -r -p "Opción: " choice
  if [[ "$choice" =~ ^[0-9]+$ ]] && [ "$choice" -ge 1 ] && [ "$choice" -le "${#names[@]}" ]; then
    PROFILE="${names[$((choice-1))]}"
  fi
}

gather_inputs() {
  if is_interactive; then
    printColoredMessage "$DRACULA_CYAN" "\n=== Configuración inicial (después el script trabaja solo) ==="
  fi

  # --- Teclado ---
  if [ -z "$KB_LAYOUT" ] && is_interactive && confirm "¿Quieres configurar el teclado?"; then
    keyboard_menu
  fi
  if [ -n "$KB_LAYOUT" ]; then
    valid_layout "$KB_LAYOUT" || fatal "Distribución de teclado no válida: $KB_LAYOUT (consulta: localectl list-x11-keymap-layouts)"
    if [ -n "$KB_VARIANT" ] && [[ "$KB_LAYOUT" != *,* ]]; then
      valid_variant "$KB_LAYOUT" "$KB_VARIANT" || fatal "Variante no válida '$KB_VARIANT' para '$KB_LAYOUT'"
    fi
  fi

  # --- Hostname ---
  if [ -z "$NEW_HOSTNAME" ] && is_interactive && confirm "¿Quieres cambiar el hostname? (actual: $(hostname))"; then
    hostname_prompt
  fi
  if [ -n "$NEW_HOSTNAME" ]; then
    NEW_HOSTNAME=$(echo "$NEW_HOSTNAME" | tr '[:upper:]' '[:lower:]')
    valid_hostname "$NEW_HOSTNAME" || fatal "Hostname no válido: '$NEW_HOSTNAME' (letras, números y guiones; sin guion al inicio/fin; máx. 63)."
  fi

  # --- Zona horaria ---
  if [ -z "$TIMEZONE" ] && is_interactive && confirm "¿Quieres configurar la zona horaria?"; then
    timezone_menu
  fi
  if [ -n "$TIMEZONE" ]; then
    valid_timezone "$TIMEZONE" || fatal "Zona horaria no válida: '$TIMEZONE' (consulta: timedatectl list-timezones)"
  fi

  # --- Locale ---
  if [ -z "$NEW_LOCALE" ] && is_interactive && confirm "¿Quieres configurar el idioma del sistema (locale)?"; then
    locale_menu
  fi
  if [ -n "$NEW_LOCALE" ]; then
    [[ "$NEW_LOCALE" != *.* ]] && NEW_LOCALE="$NEW_LOCALE.UTF-8"
    valid_locale "$NEW_LOCALE" || fatal "Locale no válido: '$NEW_LOCALE' (formato: es_ES.UTF-8)"
  fi

  # --- Usuario ---
  if [ -z "$NEW_USER" ] && is_interactive && confirm "¿Quieres crear un usuario con sudo?"; then
    read -r -p "Nombre de usuario: " NEW_USER
  fi
  if [ -n "$NEW_USER" ]; then
    valid_username "$NEW_USER" || fatal "Nombre de usuario no válido: '$NEW_USER' (minúsculas, números, _ y -; máx. 32)."
    if id "$NEW_USER" >/dev/null 2>&1; then
      warn "El usuario '$NEW_USER' ya existe: solo se añadirá a los grupos (no se cambia su contraseña)."
    else
      ask_password "$NEW_USER"
    fi
  fi

  # --- VirtualBox ---
  if [ -z "$USE_VBOX" ]; then
    local detected=""
    [ "$(systemd-detect-virt 2>/dev/null)" = "oracle" ] && detected=" (detectado: VirtualBox)"
    if is_interactive; then
      if confirm "¿Usas VirtualBox? Se instalarán las Guest Additions desde el CD${detected}"; then
        USE_VBOX=true
      else
        USE_VBOX=false
      fi
    else
      [ -n "$detected" ] && USE_VBOX=true || USE_VBOX=false
    fi
  fi

  # --- Perfil de herramientas ---
  if [ -z "$PROFILE" ] && is_interactive && confirm "¿Quieres instalar un perfil de herramientas Kali?"; then
    profile_menu
  fi
  case "$PROFILE" in
    ""|default|headless|top10|web|wireless|large) ;;
    *) fatal "Perfil desconocido: $PROFILE (usa default|headless|top10|web|wireless|large)" ;;
  esac
}

show_plan() {
  printColoredMessage "$DRACULA_CYAN" "\n=== Resumen de lo que se va a hacer ==="
  local upg="sí" tools="sí"
  $SKIP_UPGRADE && upg="no"
  $SKIP_TOOLS && tools="no"
  printColoredMessage "$DRACULA_FOREGROUND" "  Actualizar sistema:    $upg"
  printColoredMessage "$DRACULA_FOREGROUND" "  Teclado:               ${KB_LAYOUT:-sin cambios}${KB_VARIANT:+ ($KB_VARIANT)}${KB_OPTIONS:+ [$KB_OPTIONS]}"
  printColoredMessage "$DRACULA_FOREGROUND" "  Hostname:              ${NEW_HOSTNAME:-sin cambios}"
  printColoredMessage "$DRACULA_FOREGROUND" "  Zona horaria:          ${TIMEZONE:-sin cambios}"
  printColoredMessage "$DRACULA_FOREGROUND" "  Locale:                ${NEW_LOCALE:-sin cambios}"
  printColoredMessage "$DRACULA_FOREGROUND" "  Guest Additions VBox:  $([ "$USE_VBOX" = true ] && echo sí || echo no)"
  if [ -n "$NEW_USER" ]; then
    local pw="con contraseña"
    [ -z "$USER_PASS" ] && pw="sin contraseña (bloqueada)"
    id "$NEW_USER" >/dev/null 2>&1 && pw="ya existe"
    printColoredMessage "$DRACULA_FOREGROUND" "  Usuario sudo:          $NEW_USER ($pw)"
  else
    printColoredMessage "$DRACULA_FOREGROUND" "  Usuario sudo:          ninguno"
  fi
  printColoredMessage "$DRACULA_FOREGROUND" "  Perfil de herramientas: ${PROFILE:-ninguno}"
  printColoredMessage "$DRACULA_FOREGROUND" "  Actualizar herramientas: $tools"
  $DRY_RUN && printColoredMessage "$DRACULA_YELLOW" "  Modo: DRY-RUN (no se cambia nada)"
  echo
}

# ============================================
# Banner de inicio
# ============================================
BANNER_W=58   # ancho interior de la caja

bannerBorder() {
  local line
  line=$(printf '═%.0s' $(seq 1 "$BANNER_W"))
  case "$1" in
    top)    printColoredMessage "$DRACULA_COMMENT" "╔${line}╗" ;;
    middle) printColoredMessage "$DRACULA_COMMENT" "╠${line}╣" ;;
    bottom) printColoredMessage "$DRACULA_COMMENT" "╚${line}╝" ;;
  esac
}

# Fila de la caja: borde en gris-azulado, contenido en el color indicado
bannerRow() {
  printf '\e[%sm║\e[0m\e[%sm%s\e[0m\e[%sm║\e[0m\n' \
    "$DRACULA_COMMENT" "$1" "$2" "$DRACULA_COMMENT"
}

# Fila de ficha: etiqueta en cyan, valor en foreground, relleno automático
bannerField() {
  local pad=$(( BANNER_W - 2 - 10 - 1 - ${#2} ))
  printf '\e[%sm║\e[0m  \e[%sm%-10s\e[0m \e[%sm%s\e[0m%*s\e[%sm║\e[0m\n' \
    "$DRACULA_COMMENT" "$DRACULA_CYAN" "$1" "$DRACULA_FOREGROUND" "$2" "$pad" "" "$DRACULA_COMMENT"
}

# Línea [INFO]: etiqueta verde, nombre cyan, valor foreground (y se guarda en el log)
bannerInfo() {
  printf '\e[%sm[INFO]\e[0m \e[%sm%s:\e[0m \e[%sm%s\e[0m\n' \
    "$DRACULA_GREEN" "$DRACULA_CYAN" "$1" "$DRACULA_FOREGROUND" "$2"
  logMessage "INFO: $1: $2"
}

show_banner() {
  local blank who
  blank=$(printf ' %.0s' $(seq 1 "$BANNER_W"))
  who=$(whoami)
  [ -n "${SUDO_USER:-}" ] && who="$who (launched by $SUDO_USER)"

  echo
  bannerBorder top
  bannerRow "$DRACULA_PURPLE" "$blank"
  bannerRow "$DRACULA_PURPLE" "  ██╗  ██╗ █████╗ ██╗     ██╗                             "
  bannerRow "$DRACULA_PURPLE" "  ██║ ██╔╝██╔══██╗██║     ██║                             "
  bannerRow "$DRACULA_PURPLE" "  █████╔╝ ███████║██║     ██║                             "
  bannerRow "$DRACULA_PURPLE" "  ██╔═██╗ ██╔══██║██║     ██║                             "
  bannerRow "$DRACULA_PURPLE" "  ██║  ██╗██║  ██║███████╗███████╗                        "
  bannerRow "$DRACULA_PURPLE" "  ╚═╝  ╚═╝╚═╝  ╚═╝╚══════╝╚══════╝                        "
  bannerRow "$DRACULA_PURPLE" "$blank"
  bannerRow "$DRACULA_CYAN"       "              KALI BOOTSTRAP TOOLKIT                      "
  bannerRow "$DRACULA_PURPLE" "$blank"
  bannerRow "$DRACULA_FOREGROUND" "          SYSTEM CONFIGURATION & OPTIMIZATION             "
  bannerRow "$DRACULA_PURPLE" "$blank"
  bannerBorder middle
  bannerField "Version:"  "1.0.0"
  bannerField "Author:"   "Hulkiniano"
  bannerField "Platform:" "Kali Linux"
  bannerField "Script:"   "kali-setup.sh"
  bannerBorder bottom

  printColoredMessage "$DRACULA_PURPLE" "\n[*] Initializing system configuration...\n"
  bannerInfo "Hostname" "$(hostname)"
  bannerInfo "User"     "$who"
  bannerInfo "Kernel"   "$(uname -r)"
  bannerInfo "Date"     "$(date '+%d/%m/%Y %H:%M:%S')"
}

# ============================================
# Main
# ============================================
main() {
  parse_args "$@"
  ensure_root "$@"

  mkdir -p "$LOG_DIR"
  chmod 750 "$LOG_DIR"
  LOG_FILE="$LOG_DIR/kali-setup_$(date +%d%m%Y_%H%M%S).log"
  touch "$LOG_FILE"
  chmod 640 "$LOG_FILE"
  trap on_interrupt INT TERM
  show_banner
  $DRY_RUN && printColoredMessage "$DRACULA_YELLOW" "*** MODO DRY-RUN: no se ejecutará ningún cambio ***"

  gather_inputs
  show_plan

  if ! confirm "¿Empezar con esta configuración?"; then
    printColoredMessage "$DRACULA_RED" "\nOperación cancelada."
    exit 0
  fi

  preflight_checks
  system_info
  backup_state
  update_system
  setup_hostname
  setup_timezone
  setup_locale
  setup_keyboard
  setup_user
  install_profile
  install_utilities
  update_tools
  cleanup_system
  final_report
}

main "$@"
