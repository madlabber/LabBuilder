#!/usr/bin/env python3
"""Install one VIB file on an ESXi host over SSH, unless that name and version is already there.

Usage: esx_vib.py HOST USER VIB_FILE STAGING_DIR [PROXY_COMMAND]
       esx_vib.py --describe VIB_FILE     prints the file's "name version" and connects to nothing
The password is read from the ESX_PASSWORD environment variable. PROXY_COMMAND is an ssh command
that reaches the host's port 22 through another machine (the lab runner).

The file is copied to STAGING_DIR on the host, installed with esxcli and removed again. A VIB that
asks for maintenance mode is installed with the host put in it for the install.
The last line printed is "changed=0|1 reboot=0|1". Exits 1 with esxcli's message on a failure.
"""
import os
import re
import sys


def descriptor(path):
    """A VIB is an ar archive; its descriptor.xml member holds the name and version."""
    with open(path, "rb") as f:
        if f.read(8) != b"!<arch>\n":
            sys.exit("%s is not a VIB file (no ar header)" % path)
        while True:
            header = f.read(60)
            if len(header) < 60:
                sys.exit("%s has no descriptor.xml" % path)
            size = int(header[48:58])
            if header[:16].strip().rstrip(b"/") == b"descriptor.xml":
                return f.read(size).decode("utf-8", "replace")
            f.seek(size + size % 2, 1)


describe = sys.argv[1] == "--describe"
vib_file = sys.argv[2] if describe else sys.argv[3]
xml = descriptor(vib_file)
name = re.search(r"<name>([^<]+)</name>", xml).group(1)
version = re.search(r"<version>([^<]+)</version>", xml).group(1)
if describe:
    print(name, version)
    sys.exit(0)

import paramiko  # noqa: E402  (only needed to connect)

host, user, staging = sys.argv[1], sys.argv[2], sys.argv[4]
proxy = sys.argv[5] if len(sys.argv) > 5 else None

client = paramiko.SSHClient()
client.set_missing_host_key_policy(paramiko.AutoAddPolicy())
client.connect(host, username=user, password=os.environ["ESX_PASSWORD"],
               sock=paramiko.ProxyCommand(proxy) if proxy else None,
               look_for_keys=False, allow_agent=False, timeout=30, banner_timeout=30, auth_timeout=30)


def run(command, data=None):
    stdin, out, err = client.exec_command(command)
    if data is not None:
        stdin.channel.sendall(data)
        stdin.channel.shutdown_write()
    text = out.read().decode() + err.read().decode()
    return out.channel.recv_exit_status(), text


rc, text = run("esxcli software vib get -n '%s'" % name)
installed = re.search(r"^\s*Version:\s*(\S+)", text, re.M)
if rc == 0 and installed and installed.group(1) == version:
    print("%s %s is already installed" % (name, version))
    print("changed=0 reboot=0")
    sys.exit(0)

remote = "%s/%s" % (staging.rstrip("/"), os.path.basename(vib_file))
with open(vib_file, "rb") as f:
    rc, text = run("cat > '%s'" % remote, f.read())
if rc != 0:
    sys.exit("copying %s to %s:%s failed: %s" % (vib_file, host, remote, text))
install = "esxcli software vib install -v '%s' --no-sig-check" % remote
rc, text = run(install)
if rc != 0 and "MaintenanceModeError" in text:
    # this VIB can only go in with the host in maintenance mode: enter it, install, leave it again
    mrc, mtext = run("esxcli system maintenanceMode set --enable true --timeout 300")
    if mrc == 0:
        print("put %s in maintenance mode for the install" % host)
        rc, text = run(install)
        run("esxcli system maintenanceMode set --enable false")
    else:
        text += "The host would not enter maintenance mode (are VMs running on it?): " + mtext
run("rm -f '%s'" % remote)
client.close()
print(text.strip())
if rc != 0:
    sys.exit(1)
print("changed=1 reboot=%d" % (1 if re.search(r"Reboot Required:\s*true", text) else 0))
