#!/usr/bin/env bash
# setup_wsl_dev_env.sh
# Automates the installation and configuration of a modern development environment on Windows with WSL2 + Ubuntu.

# Activar buenas prácticas de scripting
set -euo pipefail
IFS=$'\n\t'

# Variables de configuración (personalizables)
read -rp "Introduce tu correo electrónico de Git (Ejemplo: tu_email@ejemplo.com): " GIT_EMAIL
GIT_EMAIL="${GIT_EMAIL:-tu_email@ejemplo.com}"

read -rp "Introduce tu nombre de usuario de GitHub: " GIT_USER
GIT_USER="${GIT_USER:-tu_usuario_github}"

read -rp "Introduce el nombre de la clave SSH (Ejemplo: personal): " SSH_KEY_NAME
SSH_KEY_NAME="${SSH_KEY_NAME:-personal}"

read -rp "👉 Ingresa un nombre para tu Host SSH (ej: gh-personal, gitlab-work): " SSH_HOST_NAME
SSH_HOST_NAME="${SSH_HOST_NAME:-gh-personal}"


BREW_PACKAGES=(starship lazygit fnm zoxide fzf carapace)
APT_DEPENDENCIES=(curl git build-essential)

#ZSH_THEME="robbyrussell"
ZSHRC_PATH="$HOME/.zshrc"
SSH_DIR="$HOME/.ssh"
ALLOWED_SIGNERS="$HOME/.config/git/allowed_signers"
LOG_FILE="/tmp/install-wsl-ubuntu.log"

# Colores para la salida
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
BLUE='\033[1;34m'
NC='\033[0m'

# ---------------------- LOGGING ----------------------
exec > >(tee -a "$LOG_FILE") 2>&1

# Función para mostrar mensajes con colores
function print_message {
    echo -e "${2}${1}${NC}"
}

function error_exit {
    print_message "❌ Error: $1" "$RED"
    exit 1
}

function run_command {
    "$@" || error_exit "Fallo al ejecutar: $*"
}

# Comprobamos si estamos en un entorno WSL
function check_wsl {
    if grep -iq "microsoft" /proc/version || uname -r | grep -iq "microsoft"; then
        print_message "✅ Entorno WSL detectado." "$GREEN"
    else
        print_message "✅ Entorno Linux nativo detectado." "$GREEN"
    fi
}

# Verificación previa de Homebrew (macOS/WSL) y APT:
function check_prerequisites {
    command -v apt &> /dev/null || error_exit "'apt' no está disponible. Este script requiere un sistema basado en Debian/Ubuntu."
    sudo -v || error_exit "Este script necesita permisos sudo."
}

# Función para actualizar el sistema
function update_system {
    print_message "Actualizando paquetes del sistema..." $YELLOW
    sudo apt update && sudo apt upgrade -y
}

# Función para actualizar git a la versión más actual
update_git() {
    print_message "🔧 Verificando y actualizando Git..." "$BLUE"
    if ! git --version | grep -q "2.3[4-9]\|2.[4-9][0-9]"; then
        sudo add-apt-repository ppa:git-core/ppa -y
        sudo apt update && sudo apt install -y git
    else
        print_message "✔ Git ya está actualizado." "$GREEN"
    fi
}

# Función para instalar dependencias necesarias (verifica si ya están instaladas)
function install_dependencies {
    print_message "📦 Instalando dependencias APT..." "$BLUE"
    for pkg in "${APT_DEPENDENCIES[@]}"; do
        if ! dpkg -l | grep -q "$pkg"; then
            run_command sudo apt install -y "$pkg"
        else
            print_message "✔ $pkg ya está instalado." "$GREEN"
        fi
    done
}

# Función para instalar Homebrew
function install_homebrew {
    if ! command -v brew &> /dev/null; then
        print_message "🍺 Instalando Homebrew..." "$BLUE"
        NONINTERACTIVE=1 /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
        echo 'eval "$(/home/linuxbrew/.linuxbrew/bin/brew shellenv)"' >> "$ZSHRC_PATH"
        eval "$(/home/linuxbrew/.linuxbrew/bin/brew shellenv)"
    else
        print_message "✔ Homebrew ya está instalado." "$GREEN"
    fi
}

# Función para instalar herramientas desde Homebrew
function install_tools {
    print_message "🔧 Instalando herramientas con Homebrew..." "$BLUE"
    brew install "${BREW_PACKAGES[@]}"
    
    # Añadir configuraciones a .zshrc (idempotente)
    grep -q 'starship init zsh' "$ZSHRC_PATH" || echo 'eval "$(starship init zsh)"' >> "$ZSHRC_PATH"
    grep -q 'fnm env --use-on-cd --shell zsh' "$ZSHRC_PATH" || echo 'eval "$(fnm env --use-on-cd --shell zsh)"' >> "$ZSHRC_PATH"
    grep -q 'zoxide init zsh' "$ZSHRC_PATH" || echo 'eval "$(zoxide init zsh)"' >> "$ZSHRC_PATH"
    grep -q 'fzf --zsh' "$ZSHRC_PATH" || echo 'eval "$(fzf --zsh)"' >> "$ZSHRC_PATH"
}

# Función para configurar Zsh y Oh My Zsh
function configure_zsh {
    print_message "⚙️ Configurando Zsh y Oh My Zsh..." "$YELLOW"

    # Instalar zsh si no existe
    if ! command -v zsh &>/dev/null; then
        sudo apt install -y zsh
    fi

    # Cambiar shell por defecto a zsh si aún no lo es
    if [ "$SHELL" != "$(which zsh)" ]; then
        chsh -s "$(which zsh)"
    fi

    # Si no existe un .zshrc, creamos uno mínimo para evitar menú interactivo
    if [ ! -f "$HOME/.zshrc" ]; then
        print_message "📝 Creando archivo .zshrc mínimo..." "$BLUE"
        cat > "$HOME/.zshrc" <<'EOF'
# Zsh configuration file created by setup script
export ZSH="$HOME/.oh-my-zsh"
ZSH_THEME="robbyrussell"
plugins=(git)
source $ZSH/oh-my-zsh.sh
EOF
    fi

    # Instalar Oh My Zsh si no existe
    if [ ! -d "$HOME/.oh-my-zsh" ]; then
        print_message "📥 Instalando Oh My Zsh..." "$BLUE"
        RUNZSH=no KEEP_ZSHRC=yes \
        sh -c "$(curl -fsSL https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh)"
    else
        print_message "✔ Oh My Zsh ya está instalado." "$GREEN"
    fi

    # Asegurar variable ZSH_CUSTOM
    ZSH_CUSTOM="${ZSH_CUSTOM:-$HOME/.oh-my-zsh/custom}"

    # Plugins a instalar
    local plugins=(
        "zsh-users/zsh-autosuggestions"
        "zsh-users/zsh-syntax-highlighting"
        "zdharma-continuum/fast-syntax-highlighting"
        "marlonrichert/zsh-autocomplete"
    )

    for plugin in "${plugins[@]}"; do
        local plugin_name=$(basename "$plugin")
        if [ ! -d "$ZSH_CUSTOM/plugins/$plugin_name" ]; then
            print_message "📦 Instalando plugin: $plugin_name" "$BLUE"
            git clone --depth 1 "https://github.com/$plugin.git" "$ZSH_CUSTOM/plugins/$plugin_name"
        else
            print_message "✔ Plugin $plugin_name ya instalado." "$GREEN"
        fi
    done

    # Asegurar que los plugins estén en .zshrc (idempotente)
    if ! grep -q "zsh-autosuggestions" "$HOME/.zshrc"; then
        sed -i 's/^plugins=(git.*)/plugins=(git zsh-autosuggestions zsh-syntax-highlighting fast-syntax-highlighting zsh-autocomplete)/' "$HOME/.zshrc"
    fi

    print_message "✅ Zsh configurado con éxito." "$GREEN"
}

# Función para generar llaves SSH
function generate_ssh_keys() {
    if [ ! -f "$SSH_DIR/$SSH_KEY_NAME" ]; then
        print_message "🔑 Generando clave SSH..." "$BLUE"
        mkdir -p "$SSH_DIR" ~/.config/git
        chmod 700 "$SSH_DIR"
        ssh-keygen -t ed25519 -C "$GIT_EMAIL" -f "$SSH_DIR/$SSH_KEY_NAME" -N ""
        eval "$(ssh-agent -s)"
        ssh-add "$SSH_DIR/$SSH_KEY_NAME"
    else
        print_message "✔ Clave SSH ya existe: $SSH_KEY_NAME" "$GREEN"
    fi
}

# Función para configurar Git
function configure_git {
    print_message "⚙️ Configurando Git y firma SSH..." "$BLUE"
    git config --global user.email "$GIT_EMAIL"
    git config --global user.name "$GIT_USER"
    git config --global user.signingkey "$SSH_DIR/$SSH_KEY_NAME.pub"
    git config --global gpg.format ssh
    git config --global commit.gpgsign true
    git config --global tag.gpgsign true
    git config --global gpg.ssh.allowedsignersfile "$ALLOWED_SIGNERS"

    mkdir -p "$(dirname "$ALLOWED_SIGNERS")"
    touch "$ALLOWED_SIGNERS"
    chmod 600 "$ALLOWED_SIGNERS"

    PUB_CONTENT=$(cat "$SSH_DIR/$SSH_KEY_NAME.pub")
    PUB_PART=$(echo "$PUB_CONTENT" | awk '{print $2}')
    if ! grep -q "$PUB_PART" "$ALLOWED_SIGNERS"; then
        echo "$GIT_EMAIL $PUB_CONTENT" >> "$ALLOWED_SIGNERS"
    else
	    print_message "✔ Clave ya está en allowed_signers." "$GREEN"
    fi
}

function add_ssh_host {
  # Crear directorio .ssh si no existe
  mkdir -p "$SSH_DIR"
  chmod 700 "$SSH_DIR"

  # Crear config si no existe
  touch "$SSH_DIR/config"

  # Verificar si el host ya existe
  if grep -q "Host $SSH_HOST_NAME" "$SSH_DIR/config" 2>/dev/null; then
    echo "⚠️ El host '$SSH_HOST_NAME' ya existe en $SSH_DIR/config"
    return 1
  fi

  # Agregar bloque dinámico
  cat >> "$SSH_DIR/config" << EOF

Host $SSH_HOST_NAME
    HostName github.com
    User git
    IdentityFile $SSH_DIR/$SSH_KEY_NAME
    IdentitiesOnly yes
EOF

  chmod 600 "$SSH_DIR/config"
  echo "✅ Host '$SSH_HOST_NAME' agregado a $SSH_DIR/config"
}

# Función para limpiar el sistema
function cleanup_system {
    print_message "🧹 Limpiando sistema..." "$BLUE"
    sudo apt autoremove -y
    sudo apt autoclean -y
    sudo apt clean -y
    if command -v brew &> /dev/null; then
	    brew cleanup -n
	    brew autoremove
	    brew cleanup
        brew cleanup -s
    fi
}

# Función para mostrar mensaje de éxito
function final_message {
    print_message "✅ ¡Configuración completada exitosamente!" "$GREEN"
    echo -e "\nResumen:"
    echo "  Usuario Git:     $GIT_USER"
    echo "  Correo Git:      $GIT_EMAIL"
    echo "  Clave SSH:       $SSH_DIR/$SSH_KEY_NAME"
    echo "  Allowed Signers: $ALLOWED_SIGNERS"
    echo -e "\n🔗 Agrega esta clave pública en GitHub/GitLab:\n"
    cat "$SSH_DIR/$SSH_KEY_NAME.pub"
    echo -e "\n📝 Log completo: $LOG_FILE"
}

# Función principal que coordina todas las tareas
function main {
    check_wsl
    check_prerequisites
    update_system
    update_git
    install_dependencies
    install_homebrew
    install_tools
    configure_zsh
    generate_ssh_keys
    configure_git
    add_ssh_host
    cleanup_system
    final_message
}

# Ejecutar la función principal
main
