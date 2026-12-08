# configure_proxmox

Sets up a Proxmox host built in the lab once everything is built. For now that is one thing: the
host's `nfs_datastores` are added to it as NFS storage. main.yml runs it for each host in the
`proxmox` group that has an `nfs_datastores` list, after Configure ONTAP, so the exports of a
cluster in the same lab are already there. Reruns leave storage that is already there alone.

## Inventory

```yaml
proxmox:
  hosts:
    pve01:
      ip_address: 192.168.0.61
      nfs_datastores:
        - name: "ds01"
          server: 192.168.0.115    # the NFS LIF
          path: "/ds01"            # default: /<name>
```

Each datastore:

| Setting | Default | |
|---|---|---|
| `name` | required | the storage ID on the host |
| `server` | required | the NFS server, such as an SVM's NFS LIF |
| `path` | `/<name>` | the export |
| `type` | none | `nfs` (NFS v3) or `nfs41` (NFS v4.1), as on `configure_vsphere`. Without it Proxmox picks the version |
| `options` | none | NFS mount options, such as `vers=4.2`. Used instead of `type` |
| `content` | `[images, rootdir, iso]` | what the storage holds: `images`, `rootdir`, `iso`, `vztmpl`, `backup`, `snippets`, `import` |
| `nodes` | this host | the Proxmox nodes that use the storage. Hosts joined into one Proxmox cluster share their storage list: put the datastore on one of them and list every node here |

Role defaults (`defaults/main.yml`): `configure_proxmox_wait` (1800 seconds for a host that is still
installing), `configure_proxmox_content`.

## How it reaches the host

- If the host's port 8006 answers from the machine running LabBuilder, the tasks run there.
- If not (the lab network is isolated), they run on the lab runner: the Ansible VM named by
  `lab_runner_hostname`, set up by `roles/configure_runner` just before. It has to be a host in the
  blueprint. LabBuilder reaches it at the gateway's WAN address (`tasks/lab_runner.yml`).
- If neither works, the host is skipped with a message.

The storage is added through the host's API (`community.proxmox.proxmox_storage`) as `root@pam`
with `lab_password`, the login the build sets. Proxmox tries the mount before it saves the storage,
so an export that is not there, or that the host may not mount, stops the run with Proxmox's message.

## Not done yet

- Changing storage that is already there: a datastore whose name exists is left as it is.
- Removing anything: `state=absent` skips this role (the storage goes with the host).

Author Information
------------------

Author: Sean Hatfield (github.com/madlabber)
Contributor: Allen (github.com/humbledgeeks)
