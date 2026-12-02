#!/bin/bash
# Installs Active IQ Unified Manager inside the VM, as NetApp documents it for Linux. Run by
# configure_aiqum through the platform's guest tools (no network path into the lab needed).
# The installer zip comes in on the VM's kickstart ISO (label OEMDRV, build_from_iso_centos
# extra_files). Every step must succeed. Exits 0 straight away when Unified Manager is installed.
#   env: AIQUM_ZIP (file name), AIQUM_ZIP_EL (8 or 9), AIQUM_MYSQL (8.0 or 8.4),
#        AIQUM_STAGE (unpack dir), AIQUM_UMADMIN_HASH (crypt hash of umadmin's password)
set -euo pipefail
echo "OS: $(. /etc/os-release; echo "$PRETTY_NAME")"

if rpm -q netapp-um >/dev/null 2>&1; then
  echo "Unified Manager $(rpm -q --qf '%{VERSION}' netapp-um) is already installed"
  exit 0
fi

el=$(rpm -E %rhel)
if [ "$el" != "$AIQUM_ZIP_EL" ]; then
  echo "ERROR: $AIQUM_ZIP is an el$AIQUM_ZIP_EL build, but this VM is el$el. Use the el$el zip."
  exit 1
fi

# The zip, from the kickstart ISO
mnt=/mnt/labbuilder-oemdrv
dev=$(blkid -L OEMDRV || true)
if [ -z "$dev" ]; then echo "ERROR: no OEMDRV (kickstart) disc attached to the VM"; exit 1; fi
mkdir -p "$mnt"
mountpoint -q "$mnt" || mount -o ro "$dev" "$mnt"
zip=$(find "$mnt" -iname "$AIQUM_ZIP" | head -n 1)
if [ -z "$zip" ]; then
  umount "$mnt"
  echo "ERROR: $AIQUM_ZIP isn't on the VM's kickstart ISO. It's added when the VM is built: rebuild the VM (state: force)."
  exit 1
fi
mkdir -p "$AIQUM_STAGE"
cd "$AIQUM_STAGE"
echo "Unpacking $AIQUM_ZIP"
unzip -o -q "$zip"
umount "$mnt"

# EPEL and the MySQL Community repository for this major version (8.0 for 9.14, 8.4 for 9.16+)
rpm -q epel-release >/dev/null 2>&1 || dnf install -y --nogpgcheck "https://dl.fedoraproject.org/pub/epel/epel-release-latest-$el.noarch.rpm"
rpm --import https://repo.mysql.com/RPM-GPG-KEY-mysql-2023
mv=${AIQUM_MYSQL/./}
rpm -q "mysql$mv-community-release" >/dev/null 2>&1 || \
  dnf install -y "http://repo.mysql.com/yum/mysql-$AIQUM_MYSQL-community/el/$el/x86_64/mysql$mv-community-release-el$el-1.noarch.rpm"

# 9.18 and later need 7-Zip 23.01 (7zz); the zip ships a script that downloads it
if [ -f install7zip.sh ] && [ ! -x /usr/bin/7zz ]; then bash ./install7zip.sh; fi

# Made before the install, the installer keeps this password instead of the default
getent group maintenance >/dev/null || groupadd maintenance
id umadmin >/dev/null 2>&1 || useradd -g maintenance -p "$AIQUM_UMADMIN_HASH" umadmin

# 443/80: web UI and API. 56072/56080/56443: the AMQP broker each ONTAP cluster connects back to
# when it's added ("conn fail: 61" without them). 514: syslog for EMS messages.
firewall-cmd --permanent --add-port=443/tcp --add-port=80/tcp \
  --add-port=56072/tcp --add-port=56080/tcp --add-port=56443/tcp \
  --add-port=514/tcp --add-port=514/udp
firewall-cmd --reload

echo "NetApp's pre-install check"
if ! ./pre_install_check.sh > pre_install_check.log 2>&1; then
  grep -v '^\s*$' pre_install_check.log
  echo "ERROR: the pre-install check found issues (above)"
  exit 1
fi

# The check prints the MySQL install it wants (from the MySQL repo, AppStream disabled)
mysql_cmd=$(grep -E -- '--disablerepo=.* install mysql' pre_install_check.log | head -n 1 | sed -E 's/^\s*[0-9]+\)\s*sudo\s+//' || true)
if [ -n "$mysql_cmd" ]; then
  echo "Installing MySQL: $mysql_cmd -y"
  eval "$mysql_cmd -y"
fi

echo "Installing Unified Manager (15 to 30 minutes)"
yum install -y "$AIQUM_STAGE"/netapp-um-*.rpm > "$AIQUM_STAGE/install.log" 2>&1 || { tail -n 30 "$AIQUM_STAGE/install.log"; exit 1; }

# NetApp: needed when umadmin existed before the install
usermod -s /bin/maintenance-user-shell.sh umadmin
echo "Installed Unified Manager $(rpm -q --qf '%{VERSION}' netapp-um)"
