# configure_esx

Sets up an ESXi host that is already running, on the host itself and with no vCenter: custom VIBs,
advanced settings, local datastores and NFS datastores. main.yml runs it for each host in the `esx`
and `nestedesx` groups that lists at least one of them, after the lab runner is set up and before
Configure vSphere. Reruns leave what's already there alone.

`build_from_iso_esx` does the first three at install time, inside the kickstart, and still does.
This role does them over the network, so it also covers a host LabBuilder did not install, and a
setting added to the blueprint after the host was built. The names are the same in both roles.

## Inventory

```yaml
esx:
  hosts:
    esx01:
      ip_address: 192.168.0.51
      extra_vibs:
        - "NetAppNasPlugin.vib"            # a name in the files folder, or a full path
      advanced_settings:
        /NFS/MaxVolumes: 256               # esxcli's name, or the API's: NFS.MaxVolumes
        /Net/TcpipHeapMax: 1536
      local_datastores:
        - name: datastore1
          disk: { size_gb: 200 }           # the first blank disk of this size
        - name: datastore2
          device: "mpx.vmhba0:C0:T2:L0"    # or the disk by name
      nfs_datastores:
        - { name: "ds01", server: "192.168.0.117", path: "/ds01" }
        - { name: "ds02", server: "192.168.0.117", type: "nfs41" }   # path defaults to /<name>
```

| Variable | **Default**/Example | Comments |
|----------|---------------------|----------|
| extra_vibs | **[]** | VIB files to install: names in the files folder, or full paths |
| reboot_esxi_host | **not set**, true, false | an override. Not set: reboot the host when a VIB installed in this run requires it, and wait for it to come back. true: always reboot after a VIB install. false: never; a message says when a reboot is needed |
| advanced_settings | **{}** | advanced settings and their values |
| local_datastores | **[]** | VMFS 6 datastores: `name`, and `disk.size_gb` or `device` |
| nfs_datastores | **[]** | NFS datastores: `name`, `server`, `path` (default `/<name>`), `type` (**nfs** or nfs41) |
| esx_username | **root** | the host's login |
| esx_password | **lab_password** | set it on a host with a different password |
| configure_esx_wait | **1800** | seconds to wait for a host that is still starting |
| esx_vib_staging | **/tmp** | where a VIB is put on the host for its install |

## What each one does

- **extra_vibs**: the API says which VIBs the host has. Upgrade only: a file is installed when the
  host has no VIB of that name, or an older version of it. A file older than what the host has is
  left alone, with a message; with `state=force` it is installed over the newer one. When no file
  is to be installed, nothing else happens. Otherwise the
  install goes over SSH, because there is no
  API module for it (`files/esx_vib.py`, which needs the paramiko Python library where LabBuilder
  runs). SSH is turned on for the install and off again if it was off. The file is copied to `/tmp`
  on the host, a ramdisk, so the host needs no datastore, and installed with
  `esxcli software vib install --no-sig-check`. A VIB that asks for maintenance mode is installed
  with the host put in it for the install; that fails, with a message, when VMs are running. The
  host is rebooted when a VIB installed in this run requires it, also when VMs are running on it.
  `reboot_esxi_host` overrides that: `true` reboots after every VIB install, `false` never does and
  a message says when a reboot is needed. Until that reboot the host still reports the old version,
  so each run installs the VIB again.
- **advanced_settings**: set through the API. A wrong name stops the run.
- **local_datastores**: a datastore that exists by name is left alone. A new one goes on the disk
  named by `device`, or on the first disk of `disk.size_gb` that has no partition on it. A disk
  with a partition on it is only used when it is named, and a disk that holds a datastore is
  refused. On a host `build_from_iso_esx` builds, give `disk.size_gb`: that role reads it too.
- **nfs_datastores**: mounted through the API. The export has to be there already.

## How it reaches the host

- If the host's port 443 answers from the machine running LabBuilder, the tasks run there.
- If not (the lab network is isolated), they run on the lab runner: the Ansible VM named by
  `lab_runner_hostname`, set up by `roles/configure_runner`. LabBuilder reaches it at the gateway's
  WAN address (`tasks/lab_runner.yml`). The SSH connection for a VIB goes through it too.
- If neither works, the host is skipped with a message.

A host that was just built is waited for, up to `configure_esx_wait`.

## Not done yet

- Removing anything: `state=absent` skips this role.
- VIBs from a URL or an offline bundle (.zip); only VIB files.
- A host that is not in the `esx` or `nestedesx` group.

Author Information
------------------

Author: Sean Hatfield (github.com/madlabber)
Contributor: Allen (github.com/humbledgeeks)
