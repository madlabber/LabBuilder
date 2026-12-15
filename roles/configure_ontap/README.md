# configure_ontap

Configures ONTAP clusters as shared storage once everything is built: data aggregates, SVMs, LIFs,
the NFS service, export policies, volumes, and for SMB a CIFS server and shares. main.yml runs it for each host in the
`ontap_clusters` group, after the lab runner is set up and before Configure vSphere, so the
datastores that role mounts (`nfs_datastores`) are already exported. Reruns leave what's already
there alone.

A host in `ontap_clusters` is a cluster, not a VM: a sim or ONTAP Select cluster built in the same
lab, or a physical cluster. Its `ip_address` is the cluster management address.

## Inventory

The minimum for an NFS datastore:

```yaml
ontap_clusters:
  hosts:
    cluster01:
      ip_address: 192.168.0.110          # cluster management
      aggregate_auto_provision: true     # a new sim has no data aggregate
      svms:
        - name: svm_nfs01
          lifs:
            - { name: lif_nfs01, address: 192.168.0.115 }
          volumes:
            - { name: ds01, size: 100 }  # exported at /ds01
```

Everything a cluster can set (`inventories/test/configure_ontap.yml` uses most of it):

| Setting | Default | |
|---|---|---|
| `ip_address` | required | cluster management address |
| `username`, `password` | `admin`, `lab_password` | the login the sim build sets |
| `nodes` | none | node names the cluster should have. One that is up but in no cluster yet is added to it; the rest of the role then waits for it. For a build that leaves nodes out, such as a second HA pair of sims |
| `license_keys` | none | 28-character license keys, installed before anything else is configured. See Licenses below |
| `license_files` | none | NetApp License Files (NLF) to install: a file name in the files folder, or a full path |
| `ntp_servers` | the lab network's first `dns` | the cluster's NTP servers: the domain controller unless listed here. Servers are added, never removed; `[]` leaves the cluster's time alone |
| `aggregates` | none | data aggregates laid out by hand: `name`, `node`, `disk_count` (parity disks included), and optionally `raid_type`, `raid_size`, `disk_class`. One that exists is left alone; a larger `disk_count` adds disks |
| `aggregate_auto_provision` | `false` | when the cluster has no data aggregate, create the ones ONTAP recommends from its spare disks. Off by default, so a cluster's disks are never taken unasked |
| `broadcast_domains` | none | `name`, `ports` (`node:port`), `ipspace` (`Default`): ports to put in a broadcast domain first |
| `lifs` | none | cluster LIFs, such as intercluster: `name`, `address`, and optionally `netmask`, `home_node`, `home_port`, `ipspace` (`Default`), `service_policy` (`default-intercluster`) |
| `svms` | none | see below |
| `extra_commands` | none | ONTAP command lines run over SSH after everything else, in order, as on the sim role. They run on every build, so use commands that are safe to repeat. The first one ONTAP answers with `Error:` stops the run. Nothing answers a prompt, so start a command that asks for confirmation with `set -confirmations off;` |

Each SVM:

| Setting | Default | |
|---|---|---|
| `name` | required | |
| `allowed_protocols` | `["nfs"]` | `nfs`, `cifs` (SMB), or both |
| `aggr_list` | every data aggregate | aggregates the SVM may use |
| `dns_domains`, `dns_servers` | `lab_domain_name`, the lab network's first `dns` | |
| `nfs` | `{ v3: true, v4: true, v41: true }` | the NFS service is started when `nfs` is an allowed protocol |
| `cifs` | see SMB below | the CIFS server, created when `cifs` is an allowed protocol: `name`, `domain`, `username`, `password`, `ou` |
| `lifs` | none | `name`, `address`, and optionally `netmask` (the lab network's), `home_node` (the first node), `home_port` (`e0d`), `service_policy` (`default-data-files`) |
| `export_policies` | one rule on `default` | `name` and `rules`: `rule_index`, `client_match`, `ro_rule`, `rw_rule`, `super_user_security`, `protocol`. Omitted, the `default` policy gets one rule that lets the lab network (its `cidr`) read and write |
| `volumes` | none | `name`, and optionally `size` (100), `size_unit` (`gb`), `aggregate` (the first data aggregate), `junction_path` (`/<name>`), `export_policy` (`default`), `space_guarantee` (`none`), `snapshot_policy` (`default`), `unix_permissions`, `security_style` (`ntfs` on an SVM that allows `cifs` and not `nfs`; otherwise ONTAP's choice) |
| `shares` | none | SMB shares: `name`, and optionally `path` (`/<name>`), `comment`, `continuously_available`, `unix_symlink` (`local`, `widelink` or `disable`) |

Role defaults (`defaults/main.yml`): `configure_ontap_wait` (1800 seconds for a cluster that is
still starting), `configure_ontap_home_port` (`e0d`), `configure_ontap_volume_size_gb` (100).

An ONTAP Select node has ports `e0a` to `e0c` and no `e0d`: set `configure_ontap_home_port: e0a` on
that cluster, or `home_port` on each LIF. Its one data disk becomes an aggregate with
`aggregate_auto_provision: true`.

## SMB

An SVM that allows `cifs` gets a CIFS server in the lab's Active Directory domain, and the shares it
lists. For Hyper-V over SMB:

```yaml
      extra_dns_records:
        - { name: smb01, ip: 192.168.0.118 }   # the CIFS server's name, for roles/configure_dns
      svms:
        - name: svm_smb01
          allowed_protocols: ["cifs"]
          lifs:
            - { name: lif_smb01, address: 192.168.0.118 }
          cifs: { name: SMB01 }
          volumes:
            - { name: vm01, size: 500 }                     # NTFS security style
          shares:
            - { name: vm01, continuously_available: true }  # \\smb01\vm01
```

- `cifs.name` is the server's name in the domain, at most 15 characters. Omitted, it is the SVM's
  name with `-` for `_`.
- `cifs.domain` defaults to `lab_domain_name`, and `cifs.username` and `cifs.password` to
  `Administrator` and `lab_password`: a login that may add a computer to the domain. `cifs.ou` is
  where the computer account goes (ONTAP's default is `CN=Computers`).
- The domain controller has to be up: ONTAP finds it through the SVM's DNS servers, which default
  to the lab's.
- The cluster's clock has to be within five minutes of the domain controller's. The cluster takes
  its time from the domain controller for that, unless `ntp_servers` says otherwise. The role waits
  up to ten minutes for a clock that was wrong to come right.
- A Windows Server 2025 domain controller must not be on the release build (26100.1742, the first
  eval ISO). ONTAP cannot join its domain: the CIFS server task stops with
  `Kerberos Error: Message stream modified` (NetApp CONTAP-347583). Windows updates fix it, and so
  does a domain controller built from the January 2026 eval ISO (26100.32230).
- The domain controller has to answer a reverse lookup of its own address. `roles/configure_dns`
  adds the reverse zone and the records; without them the task stops with
  `Unable to connect to any domain controllers`.
- ONTAP does not register the server's name in DNS. `extra_dns_records` on the cluster gives it to
  `roles/configure_dns`, as above.
- A share with `continuously_available: true` is for Hyper-V or SQL Server over SMB. ONTAP does not
  allow symlinks on such a share, so they are turned off unless `unix_symlink` says otherwise.
- A new share has ONTAP's default permission, Everyone / Full Control, and a new NTFS volume lets
  Everyone write. Tighter permissions are set from Windows, or with `extra_commands`.

## How it reaches the cluster

- If the cluster's port 443 answers from the machine running LabBuilder, the tasks run there.
- If not (the lab network is isolated), they run on the lab runner: the Ansible VM named by
  `lab_runner_hostname`, set up by `roles/configure_runner` just before this role. It has to be a
  host in the blueprint. LabBuilder reaches it at the gateway's WAN address (`tasks/lab_runner.yml`).
- If neither works, the cluster is skipped with a message.

The modules use ONTAP's REST API (`use_rest: always`), over HTTPS without certificate checks.

A cluster that was just built is waited for, up to `configure_ontap_wait`: first for its address to
answer, then until every node it lists has finished joining and every node the blueprint names
(`nodes`, `aggregates`, `home_node`, `broadcast_domains` ports) is one of them.

With `nodes`, each listed node is waited for until it is in the cluster or ONTAP reports it as
available to join (up, on the cluster network, in no cluster). An available node is added by its
cluster address, which ONTAP reports with it; the node is found by its name.

## Licenses

A sim gets its licenses when it is built (an `mfg_l_f` file in the files folder, or the sim role's
`license_file`), and ONTAP Select eval has them built in. `license_keys` and `license_files` are for
a cluster that needs more, or one LabBuilder did not build.

- `license_keys` are given to ONTAP on every run. A key the cluster already has changes nothing.
- `license_files` are read on the machine running LabBuilder and sent to ONTAP unchanged. ONTAP
  checks the file's signature and the cluster serial number in it.
- An ONTAP Select eval node does not take a Select capacity license: ONTAP refuses the file and
  points to ONTAP Select Deploy.
- Keep keys and license files out of the repository: set `license_keys` in a blueprint under
  `inventories/priv`, and keep license files in the files folder, which git ignores.

## Not done yet

- Protocols other than NFS and SMB: an SVM can allow them, but only those two services are set up.
- SMB: share permissions, and a CIFS server in a workgroup (the module can't create one over REST).
- Removing anything: `state=absent` skips this role (a sim is removed with its VMs).

Author Information
------------------

Author: Sean Hatfield (github.com/madlabber)
Contributor: Allen (github.com/humbledgeeks)
