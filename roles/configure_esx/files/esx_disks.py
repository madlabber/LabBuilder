#!/usr/bin/env python3
"""Print an ESXi host's datastore names and its blank disks as JSON.

Usage: esx_disks.py HOST USER
The password is read from the ESX_PASSWORD environment variable.
A blank disk is one the host offers for a new VMFS datastore and that has no partition on it.
Output: {"datastores": ["datastore1"], "blank_disks": [{"name": "mpx.vmhba0:C0:T1:L0", "size_mb": 204800}]}
"""
import json
import os
import ssl
import sys

from pyVim.connect import SmartConnect, Disconnect
from pyVmomi import vim

si = SmartConnect(host=sys.argv[1], user=sys.argv[2], pwd=os.environ["ESX_PASSWORD"],
                  sslContext=ssl._create_unverified_context())
content = si.RetrieveContent()
esx = content.viewManager.CreateContainerView(content.rootFolder, [vim.HostSystem], True).view[0]
blank = []
for disk in esx.configManager.datastoreSystem.QueryAvailableDisksForVmfs():
    info = esx.configManager.storageSystem.RetrieveDiskPartitionInfo([disk.devicePath])
    if not info or not info[0].spec.partition:
        blank.append({"name": disk.canonicalName,
                      "size_mb": disk.capacity.block * disk.capacity.blockSize // (1024 * 1024)})
print(json.dumps({"datastores": [d.name for d in esx.datastore], "blank_disks": blank}))
Disconnect(si)
