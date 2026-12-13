#!/bin/bash
# OpenSSH server inside Ubuntu (WSL) on port 2222, keys only.
#
# Run as root by scripts/steps/Ssh.ps1 (through Invoke-RbWslRoot, which sends this file
# base64-encoded, so it needs no copy inside Ubuntu). Arguments:
#   $1  check | apply
#   $2  base64 of config/ssh/sshd-wsl.conf    (goes to /etc/ssh/sshd_config.d/laptop.conf)
#   $3  base64 of config/ssh/authorized_keys  (goes to /home/<user>/.ssh/authorized_keys)
#   $4  the Linux user (rafael)
#
# check  prints four key=value lines for Ssh.ps1 to read: pkg, conf, keys, svc.
# apply  makes them right. Safe to run again; it also finishes an install left
#        half-configured by an earlier failed run.
#
# Why it is done this way (docs/runbooks/ssh.md, 2026-12-13):
# - WSL uses mirrored networking, so Ubuntu shares the laptop's ports and Windows sshd
#   already has port 22. Installing openssh-server starts sshd on 22 by itself, which fails
#   and leaves the package half-configured. So port 2222 is written first, and policy-rc.d
#   (exit 101 = "don't start services") stops the package starting sshd during install.
# - Ubuntu 24.04 starts sshd through ssh.socket (socket activation). We run ssh.service
#   directly instead, so sshd reads its port from the config like on any server.
set -euo pipefail

mode=$1
want_conf=$(echo "$2" | base64 -d)
want_keys=$(echo "$3" | base64 -d)
user=$4
conf=/etc/ssh/sshd_config.d/laptop.conf
keys=/home/$user/.ssh/authorized_keys

same() { [ -f "$1" ] && [ "$(cat "$1")" = "$2" ]; }   # file exists and holds exactly $2

if [ "$mode" = check ]; then
    echo "pkg=$(dpkg-query -W -f='${Status}' openssh-server 2>/dev/null || echo 'not installed')"
    if same "$conf" "$want_conf"; then echo conf=ok; else echo conf=differs; fi
    if same "$keys" "$want_keys"; then echo keys=ok; else echo keys=differs; fi
    echo "svc=$(systemctl is-active ssh.service 2>/dev/null || true)"
    exit 0
fi

export DEBIAN_FRONTEND=noninteractive

# 1. Port 2222 and the rest of our settings, before the package is installed.
mkdir -p /etc/ssh/sshd_config.d
printf '%s\n' "$want_conf" > "$conf"

# 2. Install (or finish installing) openssh-server without letting it start sshd.
printf '#!/bin/sh\nexit 101\n' > /usr/sbin/policy-rc.d
chmod 755 /usr/sbin/policy-rc.d
trap 'rm -f /usr/sbin/policy-rc.d' EXIT
dpkg --configure -a
if ! dpkg-query -W -f='${Status}' openssh-server 2>/dev/null | grep -q 'ok installed'; then
    apt-get update -qq
    apt-get install -y -qq openssh-server
fi
rm -f /usr/sbin/policy-rc.d

# 3. The public keys allowed in (same list as Windows).
install -d -m 700 -o "$user" -g "$user" "/home/$user/.ssh"
printf '%s\n' "$want_keys" > "$keys"
chown "$user:$user" "$keys"
chmod 600 "$keys"

# 4. Check the config, then run sshd as a normal service on 2222.
mkdir -p /run/sshd
sshd -t
systemctl disable --now ssh.socket 2>/dev/null || true
systemctl enable ssh.service
systemctl restart ssh.service
