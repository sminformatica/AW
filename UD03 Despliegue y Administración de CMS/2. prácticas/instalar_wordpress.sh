#!/bin/bash

# =====================================================
# INSTALACION AUTOMATICA WORDPRESS
# Ubuntu Server 24.04 LTS
#
# Usuario principal: ubuntu
# Directorio: /var/www/wordpress
# Servidor web: Apache2
# Base de datos: MariaDB
# PHP: 8.3
# Samuel Mascarell (IES Joan Fuster Bellreguard)
# =====================================================

set -Eeuo pipefail

# CONFIGURACION
USUARIO="ubuntu"
DIRECTORIO="/var/www/wordpress"
DB_NAME="wordpress"
DB_USER="ubuntu"
DB_HOST="localhost"
APACHE_CONF="/etc/apache2/sites-available/wordpress.conf"
CREDENCIALES="/home/ubuntu/wordpress-credentials.txt"

# Comprobar usuario
if [[ "$(whoami)" != "$USUARIO" ]]; then
    echo "ERROR: Ejecuta este script como usuario ubuntu."
    exit 1
fi

# Comprobar sudo
if ! sudo -v; then
    echo "ERROR: Se necesitan permisos sudo."
    exit 1
fi

echo "=========================================="
echo " INSTALACION DE WORDPRESS"
echo " Ubuntu 24.04 LTS"
echo "=========================================="

# Solicitar datos
read -rp "Nombre del sitio web: " SITE_TITLE
read -rp "Dominio o IP del servidor: " SITE_HOST

if [[ -z "$SITE_TITLE" || -z "$SITE_HOST" ]]; then
    echo "ERROR: El nombre y el dominio son obligatorios."
    exit 1
fi

# Generar contraseñas seguras
DB_PASSWORD=$(openssl rand -hex 24)
WP_PASSWORD=$(openssl rand -hex 16)

# URL
SITE_URL="http://${SITE_HOST}"

# =====================================================
# 1. ACTUALIZAR SISTEMA
# =====================================================

echo "[1/9] Actualizando Ubuntu..."

sudo apt update
sudo DEBIAN_FRONTEND=noninteractive apt upgrade -y

# =====================================================
# 2. INSTALAR APACHE, MARIADB Y PHP
# =====================================================

echo "[2/9] Instalando Apache, MariaDB y PHP..."

sudo apt install -y \
    apache2 \
    mariadb-server \
    mariadb-client \
    php \
    php-cli \
    php-common \
    php-mysql \
    php-curl \
    php-gd \
    php-imagick \
    php-mbstring \
    php-xml \
    php-zip \
    php-intl \
    php-bcmath \
    libapache2-mod-php \
    curl \
    wget \
    unzip \
    openssl

# Activar servicios
sudo systemctl enable --now apache2
sudo systemctl enable --now mariadb

# =====================================================
# 3. CONFIGURAR MARIADB
# =====================================================

echo "[3/9] Configurando MariaDB..."

# Crear base de datos y usuario
sudo mariadb <<SQL
CREATE DATABASE IF NOT EXISTS \`${DB_NAME}\`
CHARACTER SET utf8mb4
COLLATE utf8mb4_unicode_ci;

CREATE USER IF NOT EXISTS '${DB_USER}'@'localhost'
IDENTIFIED BY '${DB_PASSWORD}';

ALTER USER '${DB_USER}'@'localhost'
IDENTIFIED BY '${DB_PASSWORD}';

GRANT ALL PRIVILEGES ON \`${DB_NAME}\`.*
TO '${DB_USER}'@'localhost';

FLUSH PRIVILEGES;
SQL

# =====================================================
# 4. DESCARGAR WORDPRESS
# =====================================================

echo "[4/9] Descargando WordPress..."

sudo mkdir -p "$DIRECTORIO"

sudo chown "$USUARIO:www-data" "$DIRECTORIO"

sudo -u "$USUARIO" bash -c "
cd '$DIRECTORIO'
curl -fL https://wordpress.org/latest.tar.gz -o /tmp/wordpress.tar.gz
tar -xzf /tmp/wordpress.tar.gz --strip-components=1
rm -f /tmp/wordpress.tar.gz
"

# =====================================================
# 5. INSTALAR WP-CLI
# =====================================================

echo "[5/9] Instalando WP-CLI..."

curl -fL https://raw.githubusercontent.com/wp-cli/builds/gh-pages/phar/wp-cli.phar \
    -o /tmp/wp-cli.phar

sudo install -o root -g root -m 0755 \
    /tmp/wp-cli.phar /usr/local/bin/wp

rm -f /tmp/wp-cli.phar

# =====================================================
# 6. CONFIGURAR WORDPRESS
# =====================================================

echo "[6/9] Configurando WordPress..."

sudo -u "$USUARIO" wp config create \
    --path="$DIRECTORIO" \
    --dbname="$DB_NAME" \
    --dbuser="$DB_USER" \
    --dbpass="$DB_PASSWORD" \
    --dbhost="$DB_HOST" \
    --dbcharset="utf8mb4" \
    --skip-check

sudo -u "$USUARIO" wp config set \
    FS_METHOD direct \
    --path="$DIRECTORIO"

# =====================================================
# 7. INSTALAR WORDPRESS
# =====================================================

echo "[7/9] Instalando WordPress..."

sudo -u "$USUARIO" wp core install \
    --path="$DIRECTORIO" \
    --url="$SITE_URL" \
    --title="$SITE_TITLE" \
    --admin_user="$USUARIO" \
    --admin_password="$WP_PASSWORD" \
    --admin_email="admin@${SITE_HOST}" \
    --skip-email

# =====================================================
# 8. CONFIGURAR PERMISOS
# =====================================================

echo "[8/9] Configurando permisos..."

# Propietario principal
sudo chown -R ubuntu:www-data "$DIRECTORIO"

# Directorios
sudo find "$DIRECTORIO" -type d -exec chmod 2750 {} \;

# Archivos
sudo find "$DIRECTORIO" -type f -exec chmod 0640 {} \;

# Permisos de escritura para WordPress
sudo chmod 2770 "$DIRECTORIO/wp-content"

sudo find "$DIRECTORIO/wp-content" \
    -type d -exec chmod 2770 {} \;

sudo find "$DIRECTORIO/wp-content" \
    -type f -exec chmod 0660 {} \;

# =====================================================
# 9. CONFIGURAR APACHE
# =====================================================

echo "[9/9] Configurando Apache..."

sudo tee "$APACHE_CONF" > /dev/null <<EOF
<VirtualHost *:80>

    ServerName ${SITE_HOST}

    DocumentRoot ${DIRECTORIO}

    <Directory ${DIRECTORIO}>
        Options FollowSymLinks
        AllowOverride All
        Require all granted
    </Directory>

    DirectoryIndex index.php index.html

    ErrorLog \${APACHE_LOG_DIR}/wordpress-error.log
    CustomLog \${APACHE_LOG_DIR}/wordpress-access.log combined

</VirtualHost>
EOF

# Activar módulos
sudo a2enmod rewrite

# Activar sitio
sudo a2ensite wordpress.conf

# Desactivar sitio por defecto
sudo a2dissite 000-default.conf || true

# Comprobar configuración
sudo apache2ctl configtest

# Recargar Apache
sudo systemctl reload apache2

# =====================================================
# GUARDAR CREDENCIALES
# =====================================================

cat > "$CREDENCIALES" <<EOF
========================================
DATOS DE INSTALACION WORDPRESS
========================================

URL: ${SITE_URL}

ADMINISTRADOR WORDPRESS
Usuario: ubuntu
Password: ${WP_PASSWORD}

BASE DE DATOS MARIADB
Base de datos: ${DB_NAME}
Usuario: ${DB_USER}
Password: ${DB_PASSWORD}
Host: ${DB_HOST}

DIRECTORIO WORDPRESS
${DIRECTORIO}

WP-CLI
/usr/local/bin/wp

========================================
EOF

chmod 600 "$CREDENCIALES"

# =====================================================
# FINALIZACION
# =====================================================

echo ""
echo "=========================================="
echo " INSTALACION FINALIZADA CORRECTAMENTE"
echo "=========================================="

echo ""
echo "WORDPRESS:"
echo "URL: ${SITE_URL}"
echo "ADMIN: ${SITE_URL}/wp-admin"

echo ""
echo "USUARIO ADMINISTRADOR: ubuntu"

echo ""
echo "CREDENCIALES GUARDADAS EN:"
echo "$CREDENCIALES"

echo ""
echo "SERVICIOS:"

sudo systemctl is-active apache2
sudo systemctl is-active mariadb

echo ""
echo "=========================================="
echo " WordPress esta instalado y funcionando"
echo "=========================================="